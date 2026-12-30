import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/utils/turkish_text.dart';
import 'package:intl/intl.dart';

import '../providers/spare_part_provider.dart';
import '../models/spare_part_model.dart';
import '../models/sale_record_model.dart';
import '../providers/auth_provider.dart';
import '../providers/cart_provider.dart';
import '../repositories/spare_part_repository.dart';
import '../repositories/erp_admin_repository.dart';
import '../../../core/utils/erp_discount.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/unregistered_barcode_sheet.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/customer_model.dart';
import '../providers/customer_provider.dart';
import '../../../core/services/hardware_feedback.dart';
import '../../../core/utils/plate_utils.dart';
import '../../toros/models/cross_shop_models.dart';
import '../../toros/providers/toros_provider.dart';
import '../../toros/views/work_order_detail_page.dart';
import 'widgets/pos_plate_panel.dart';

// DİKKAT: Yerel CartItem sınıfını sildik, artık cart_provider.dart'tan geliyor.

class NewSalePage extends ConsumerStatefulWidget {
  final SaleRecord? editRecord;
  final String? initialBarcode;

  const NewSalePage({super.key, this.editRecord, this.initialBarcode});

  @override
  ConsumerState<NewSalePage> createState() => _NewSalePageState();
}

class _NewSalePageState extends ConsumerState<NewSalePage> {
  final _buyerNameCtrl = TextEditingController();
  final _companyNameCtrl = TextEditingController();
  final _vehiclePlateCtrl = TextEditingController();
  final _vehicleBrandModelCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  
  TextEditingController? _searchFieldController;
  
  String _selectedPaymentMethod = 'Nakit';
  bool _isLoading = false;

  // Plaka bazlı OnPar -> Toros iç transfer
  ActiveByPlateResult? _activeTorosOrder;
  bool _internalTransfer = false;
  bool get _isInternalTransferMode =>
      _internalTransfer && _activeTorosOrder?.primaryOrder != null && widget.editRecord == null;
  int? _selectedCustomerId;
  VoidCallback? _unregisterBarcodeHandler;

  // Esnek fiyatlandırma: 3 modlu genel indirim + karma / kısmi ödeme
  DiscountMode _cartDiscountMode = DiscountMode.percent;
  final _cartDiscountCtrl = TextEditingController();
  bool _mixedPayment = false;
  bool _partialPayment = false;
  String _secondPaymentMethod = 'Kredi Kartı';
  final _pay1Ctrl = TextEditingController();
  final _pay2Ctrl = TextEditingController();
  bool _allowBelowCost = false;

  // Dinamik Fiyat Hesaplayıcıları (Global sepetten okur; satır fiyat/indirimleri dahil)
  double get _totalPrice => ref.read(cartProvider.notifier).totalPrice;
  double get _totalCost => ref.read(cartProvider).fold(0, (sum, item) => sum + (item.part.buyPrice * item.quantity));
  double get _netProfit => _payableTotal - _totalCost;

  double? _parseMoney(String raw) => double.tryParse(raw.replaceAll(',', '.').trim());
  double? get _cartDiscountValue => _parseMoney(_cartDiscountCtrl.text);
  String? get _cartDiscountError {
    try {
      computeDiscount(_totalPrice, _cartDiscountValue == null ? null : _cartDiscountMode, _cartDiscountValue);
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Invalid argument(s): ', '');
    }
  }

  double get _cartDiscount {
    final v = _cartDiscountValue;
    if (v == null) return 0;
    try {
      return computeDiscount(_totalPrice, _cartDiscountMode, v);
    } catch (_) {
      return 0;
    }
  }

  /// Ödenecek son tutar (satır fiyatları + genel indirim/ek ücret sonrası).
  double get _payableTotal => round2(_totalPrice - _cartDiscount);

  bool get _hasFlexiblePricing =>
      ref.read(cartProvider).any((i) => i.hasCustomPricing) ||
      (_cartDiscountValue != null && _cartDiscount != 0) ||
      _mixedPayment ||
      _partialPayment;

  void _resetFlexibleState() {
    _cartDiscountCtrl.clear();
    _cartDiscountMode = DiscountMode.percent;
    _mixedPayment = false;
    _partialPayment = false;
    _pay1Ctrl.clear();
    _pay2Ctrl.clear();
    _allowBelowCost = false;
  }

  /// Satır fiyatı / satır indirimi düzenleme (yalnız bu satış; katalog değişmez).
  void _showLinePriceDialog(CartItem item) {
    final priceCtrl = TextEditingController(text: item.unitPrice.toStringAsFixed(2));
    final discCtrl = TextEditingController(
      text: item.lineDiscountValue == null ? '' : item.lineDiscountValue!.toStringAsFixed(2),
    );
    var mode = item.lineDiscountMode ?? DiscountMode.percent;
    final isManager = ref.read(authStateProvider)?.isManagerOrOwner ?? false;
    showDialog<void>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setD) {
          final u = _parseMoney(priceCtrl.text) ?? 0;
          final dv = _parseMoney(discCtrl.text);
          LineTotal? lt;
          String? err;
          try {
            lt = computeLineTotal(u, item.quantity, dv == null ? null : mode, dv);
          } catch (e) {
            err = e.toString().replaceFirst('Invalid argument(s): ', '');
          }
          final cost = item.part.buyPrice * item.quantity;
          final below = lt != null && isBelowCost(lt.net, cost);
          final pct = lt == null ? 0.0 : discountPercent(item.part.sellPrice * item.quantity, lt.net);
          return AlertDialog(
            title: Text('Satır Fiyatı • ${item.part.name}', overflow: TextOverflow.ellipsis),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Katalog: ${_currencyFormat.format(item.part.sellPrice)} × ${item.quantity}'
                      '${isManager ? '  •  Alış: ${_currencyFormat.format(item.part.buyPrice)}' : ''}'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: priceCtrl,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Bu Satış İçin Birim Fiyat (₺)', isDense: true),
                    onChanged: (_) => setD(() {}),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    SegmentedButton<DiscountMode>(
                      segments: const [
                        ButtonSegment(value: DiscountMode.percent, label: Text('%')),
                        ButtonSegment(value: DiscountMode.amount, label: Text('₺')),
                      ],
                      selected: {mode},
                      onSelectionChanged: (s) => setD(() => mode = s.first),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: discCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Satır İndirimi', isDense: true),
                        onChanged: (_) => setD(() {}),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  if (err != null)
                    Text(err, style: const TextStyle(color: AppColors.dangerRed))
                  else if (lt != null)
                    Text(
                      'Net: ${_currencyFormat.format(lt.net)}${pct > 0 ? '  (toplam indirim %${pct.toStringAsFixed(2)})' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  if (below)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Zararına Satış Uyarısı: net tutar alış maliyetinin altında!',
                        style: TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w800),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  ref.read(cartProvider.notifier).setLinePricing(item.part.id!);
                  Navigator.pop(dCtx);
                },
                child: const Text('Katalog Fiyatına Dön'),
              ),
              FilledButton(
                onPressed: err != null || u < 0
                    ? null
                    : () {
                        ref.read(cartProvider.notifier).setLinePricing(
                              item.part.id!,
                              unitPriceOverride: toCents(u) == toCents(item.part.sellPrice) ? null : u,
                              lineDiscountMode: dv != null && dv > 0 ? mode : null,
                              lineDiscountValue: dv != null && dv > 0 ? dv : null,
                            );
                        Navigator.pop(dCtx);
                      },
                child: const Text('Uygula'),
              ),
            ],
          );
        },
      ),
    );
  }
  static final NumberFormat _currencyFormat =
      NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

  @override
  void initState() {
    super.initState();
    if (widget.editRecord != null) {
      _loadEditData();
    }

    if (widget.initialBarcode != null && widget.initialBarcode!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _processScannedBarcode(widget.initialBarcode!);
      });
    }

    // Sayfa push edilerek açıldığında: "Hızlı Kasa Modu" açıksa barkodu modal açmadan doğrudan sepete ekle;
    // kapalıysa (varsayılan) false dönerek Evrensel Barkod Modalının açılmasına izin ver.
    _unregisterBarcodeHandler = HardwareBarcodeService().registerScopedHandler(
      debugLabel: 'Hızlı Satış / POS',
      contextGetter: () => context,
      isVisible: () => mounted && Navigator.canPop(context),
      onBarcode: (scannedBarcode) async {
        if (!ref.read(barcodeScannerSettingsProvider).posFastCheckoutMode) {
          return false;
        }
        await _processScannedBarcode(scannedBarcode);
        return true;
      },
    );

    // Evrensel Barkod Modalından "Satış Yap" ile gelinen kayıtsız kodu arama kutusuna yaz
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _consumePendingPosBarcode();
    });
  }

  void _consumePendingPosBarcode() {
    final pending = ref.read(posPendingSearchBarcodeProvider);
    if (pending == null || pending.isEmpty) return;
    final ctrl = _searchFieldController;
    if (ctrl == null) return;
    ctrl.value = TextEditingValue(
      text: pending,
      selection: TextSelection.collapsed(offset: pending.length),
    );
    ref.read(posPendingSearchBarcodeProvider.notifier).consume();
  }

  void _loadEditData() {
    _buyerNameCtrl.text = widget.editRecord!.buyerName ?? '';
    _companyNameCtrl.text = widget.editRecord!.companyName ?? '';
    _vehiclePlateCtrl.text = PlateUtils.display(widget.editRecord!.vehiclePlate);
    _vehicleBrandModelCtrl.text = widget.editRecord!.vehicleBrandModel ?? '';
    _notesCtrl.text = widget.editRecord!.notes ?? '';
    
    if (['Nakit', 'Kredi Kartı', 'Havale'].contains(widget.editRecord!.paymentMethod)) {
      _selectedPaymentMethod = widget.editRecord!.paymentMethod;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final parts = ref.read(sparePartsProvider).value ?? [];
      ref.read(cartProvider.notifier).clearCart(); // Eski sepeti temizle
      
      try {
        final realPart = parts.firstWhere(
          (p) => p.id.toString() == widget.editRecord!.partId.toString(),
        );
        ref.read(cartProvider.notifier).addToCart(realPart, quantity: widget.editRecord!.quantity);
      } catch (e) {
        final dummyPart = SparePart(
          id: widget.editRecord!.partId.toString(),
          name: widget.editRecord!.partName ?? 'Katalogdan Silinmiş Parça',
          buyPrice: 0.0,
          sellPrice: widget.editRecord!.unitPrice,
          stockQuantity: 9999,
        );
        ref.read(cartProvider.notifier).addToCart(dummyPart, quantity: widget.editRecord!.quantity);
      }
    });
  }

  @override
  void dispose() {
    _unregisterBarcodeHandler?.call();
    _buyerNameCtrl.dispose();
    _companyNameCtrl.dispose();
    _vehiclePlateCtrl.dispose();
    _vehicleBrandModelCtrl.dispose();
    _notesCtrl.dispose();
    _cartDiscountCtrl.dispose();
    _pay1Ctrl.dispose();
    _pay2Ctrl.dispose();
    super.dispose();
  }

  Future<void> _scanBarcodeWithCamera() async {
    final barcode = await HardwareBarcodeService().scanWithCamera(context);
    if (!mounted) return;
    if (barcode != null && barcode.isNotEmpty) {
      await _processScannedBarcode(barcode);
    }
  }

  Future<void> _processScannedBarcode(String barcode) async {
    final cleanCode = barcode.trim();
    if (cleanCode.isEmpty) return;
    final lower = cleanCode.toLowerCase();

    final parts = ref.read(sparePartsProvider).value ?? [];
    SparePart? match;
    for (final p in parts) {
      if (p.barcode?.trim().toLowerCase() == lower ||
          p.oemCode?.trim().toLowerCase() == lower) {
        match = p;
        break;
      }
    }

    bool lookupFailed = false;
    if (match == null) {
      // GET /api/spare-parts/{barcode}: 404 => null (Kayıtsız Ürün), hata fırlatmaz.
      try {
        match = await ref
            .read(sparePartRepositoryProvider)
            .getPartByBarcode(cleanCode)
            .timeout(SparePartRepositoryTimeouts.barcode);
      } catch (e) {
        debugPrint('[POS] Barkod sorgusu doğrulanamadı: $e');
        lookupFailed = true;
      }
    }

    if (!mounted) return;
    if (match != null) {
      _addToCart(match);
      _clearSearchField();
      AppSnackBar.showSuccess(
        context,
        '${match.name} sepete eklendi.',
      );
      return;
    }

    // Kayıtsız ürün: hata yerine 1-3 kısayollu Yeni Barkod Aksiyon Modalı
    // (Ayarlar'da "doğrudan Yeni Ürün Ekle" açıksa sormadan AddPartPage).
    final directAdd = !lookupFailed &&
        ref.read(barcodeScannerSettingsProvider).unregisteredOpensAddPartDirectly;
    if (directAdd) {
      await UnregisteredBarcodeSheet.runAction(
        UnregisteredBarcodeAction.addNewPart,
        cleanCode,
      );
      return;
    }
    await UnregisteredBarcodeSheet.show(
      context,
      barcode: cleanCode,
      lookupFailed: lookupFailed,
    );
  }

  void _clearSearchField() {
    _searchFieldController?.clear();
    FocusScope.of(context).unfocus();
  }

  void _addToCart(SparePart part) {
    final cart = ref.read(cartProvider);
    final existingItem = cart.where((item) => item.part.id == part.id).firstOrNull;
    final currentQty = existingItem?.quantity ?? 0;

    if (part.stockQuantity <= 0) {
      AppSnackBar.showError(context, 'Bu ürünün stoğu TÜKENDİ!');
    } else if (currentQty < part.stockQuantity) {
      ref.read(cartProvider.notifier).addToCart(part);
      _clearSearchField();
    } else {
      AppSnackBar.showWarning(context, 'Stokta daha fazla ürün yok!');
    }
  }

  void _updateCartItem(String partId, int currentQty, int delta, int maxStock) {
    final newQty = currentQty + delta;
    if (newQty > maxStock) {
      AppSnackBar.showWarning(context, 'Stokta daha fazla ürün yok!');
      return;
    }
    ref.read(cartProvider.notifier).updateQuantity(partId, newQty);
  }

  void _showCheckoutDialog() {
    FocusScope.of(context).unfocus(); 
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final customersAsync = ref.watch(customerProvider);

            if (_selectedCustomerId == null && _selectedPaymentMethod == 'Açık Hesap') {
              _selectedPaymentMethod = 'Nakit';
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              title: const Text(
                'Satışı Tamamla',
                style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.corporateNavy),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    customersAsync.when(
                      data: (customers) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<int>(
                                isExpanded: true,
                                initialValue: _selectedCustomerId,
                                decoration: InputDecoration(
                                  labelText: 'Kayıtlı Müşteri (Cari)',
                                  labelStyle: const TextStyle(color: AppColors.textDark),
                                  prefixIcon: const Icon(Icons.people_alt_rounded, color: AppColors.corporateNavy),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(color: Colors.grey.shade300),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(color: AppColors.corporateNavy),
                                  ),
                                  isDense: true,
                                ),
                                items: [
                                  const DropdownMenuItem<int>(
                                    value: null,
                                    child: Text('Peşin Müşteri', style: TextStyle(color: Colors.grey)),
                                  ),
                                  ...customers.map((c) => DropdownMenuItem<int>(
                                        value: c.id,
                                        child: Text(
                                          '${c.name} ${c.companyName != null && c.companyName!.isNotEmpty ? "(${c.companyName})" : ""}',
                                        ),
                                      ))
                                ],
                                onChanged: (val) {
                                  setDialogState(() {
                                    _selectedCustomerId = val;
                                    if (val != null) {
                                      _selectedPaymentMethod = 'Açık Hesap';
                                    } else {
                                      _selectedPaymentMethod = 'Nakit';
                                    }
                                  });
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              decoration: BoxDecoration(
                                color: AppColors.corporateNavy,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: IconButton(
                                icon: const Icon(Icons.person_add_rounded, color: Colors.white),
                                onPressed: () {
                                  _showQuickAddCustomerDialog(setDialogState);
                                },
                              ),
                            ),
                          ],
                        );
                      },
                      loading: () => const LinearProgressIndicator(color: AppColors.corporateNavy),
                      error: (err, stack) => const Text('Müşteriler Yüklenemedi'),
                    ),
                    const SizedBox(height: 12),
                    _buildDialogTextField(_buyerNameCtrl, 'Şoför / Teslim Alan', Icons.person_outline_rounded),
                    const SizedBox(height: 12),
                    _buildDialogTextField(_notesCtrl, 'Satış Notu', Icons.note_alt_outlined),
                    const SizedBox(height: 16),
                    
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedPaymentMethod,
                      decoration: InputDecoration(
                        labelText: 'Ödeme Yöntemi',
                        labelStyle: const TextStyle(color: AppColors.textDark),
                        prefixIcon: const Icon(Icons.payment_rounded, color: AppColors.corporateNavy),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppColors.corporateNavy),
                        ),
                        isDense: true,
                      ),
                      items: [
                        'Nakit', 
                        'Kredi Kartı', 
                        'Havale', 
                        if (_selectedCustomerId != null) 'Açık Hesap'
                      ].map((String method) {
                        return DropdownMenuItem(
                          value: method,
                          child: Text(
                            method,
                            style: TextStyle(
                              color: method == 'Açık Hesap' ? AppColors.dangerRed : AppColors.textDark,
                              fontWeight: method == 'Açık Hesap' ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => _selectedPaymentMethod = val);
                      },
                    ),

                    if (widget.editRecord == null) ...[
                      const SizedBox(height: 16),
                      _buildFlexiblePricingPanel(setDialogState),
                    ],
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _selectedPaymentMethod == 'Açık Hesap'
                            ? AppColors.dangerRed.withValues(alpha: 0.08)
                            : AppColors.successGreen.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _selectedPaymentMethod == 'Açık Hesap'
                              ? AppColors.dangerRed.withValues(alpha: 0.3)
                              : AppColors.successGreen.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              _selectedPaymentMethod == 'Açık Hesap' ? 'VERESİYE YAZILACAK:' : 'TAHSİLAT:', 
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: _selectedPaymentMethod == 'Açık Hesap'
                                    ? AppColors.dangerRed
                                    : AppColors.successGreen,
                              ),
                            ),
                          ),
                          Text(
                            '₺${_payableTotal.toStringAsFixed(2)}', 
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                              color: _selectedPaymentMethod == 'Açık Hesap'
                                  ? AppColors.dangerRed
                                  : AppColors.successGreen,
                            ),
                          ),
                        ],
                      ),
                    )
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('İPTAL', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton(
                  onPressed: () {
                    final err = _validateFlexibleCheckout();
                    if (err != null) {
                      AppSnackBar.showWarning(context, err);
                      return;
                    }
                    Navigator.pop(context);
                    _processSale();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _selectedPaymentMethod == 'Açık Hesap'
                        ? AppColors.dangerRed
                        : AppColors.successGreen,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(
                    _selectedPaymentMethod == 'Açık Hesap' ? 'HESABA YAZ' : 'ONAYLA',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            );
          }
        );
      },
    );
  }

  /// Karma/kısmi ödeme satırları (Açık Hesap satırı gönderilmez; kalan cariye yazılır).
  List<PaymentPart> _paymentParts() {
    final total = _payableTotal;
    final a1 = _parseMoney(_pay1Ctrl.text);
    final a2 = _mixedPayment ? (_parseMoney(_pay2Ctrl.text) ?? 0) : 0.0;
    final first = _selectedPaymentMethod == 'Açık Hesap' ? 'Nakit' : _selectedPaymentMethod;
    // Kısmi değilse ve 1. tutar boşsa: kalan tamamı 1. yönteme
    final firstAmount = a1 ?? (_partialPayment ? 0.0 : round2(total - a2));
    return [
      if (firstAmount > 0) PaymentPart(first, firstAmount),
      if (a2 > 0) PaymentPart(_secondPaymentMethod, a2),
    ];
  }

  String? _validateFlexibleCheckout() {
    if (widget.editRecord != null) return null;
    final dErr = _cartDiscountError;
    if (dErr != null) return dErr;
    if (_payableTotal < 0) return 'Son tutar negatif olamaz.';
    if (_mixedPayment || _partialPayment) {
      final PaymentSplitResult res;
      try {
        res = splitPayment(_payableTotal, _paymentParts());
      } catch (e) {
        return 'Ödeme toplamı satış tutarını aşıyor.';
      }
      if (res.remainder > 0.004 && _selectedCustomerId == null) {
        return 'Kalan ${_currencyFormat.format(res.remainder)} cariye yazılacak: önce kayıtlı müşteri seçin.';
      }
      if (res.remainder > 0.004 && !_partialPayment) {
        return 'Ödemeler toplamı (${_currencyFormat.format(res.paid)}) satış tutarına eşit değil. Kalan için "Kısmi Tahsilat" seçin.';
      }
    }
    final below = isBelowCost(_payableTotal, _totalCost);
    final isManager = ref.read(authStateProvider)?.isManagerOrOwner ?? false;
    if (below && !isManager) {
      return 'Zararına Satış: son tutar maliyetin altında. Yalnız Patron onaylayabilir.';
    }
    if (below && !_allowBelowCost) {
      return 'Zararına Satış Uyarısı: devam etmek için "Zararına satışı onaylıyorum" kutusunu işaretleyin.';
    }
    final limit = ref.read(discountPolicyProvider).value?.staffMaxDiscountPercent;
    if (!isManager && limit != null) {
      final gross = ref.read(cartProvider).fold<double>(0, (s, i) => s + i.part.sellPrice * i.quantity);
      final pct = discountPercent(gross, _payableTotal);
      if (pct > limit + 0.001) {
        return 'Personel indirim limiti aşıldı: %${pct.toStringAsFixed(2)} (izin verilen %${limit.toStringAsFixed(2)}).';
      }
    }
    return null;
  }

  /// Ödeme diyaloğu: 3 modlu genel indirim (A %, B ₺, C son tutar) + karma / kısmi ödeme.
  Widget _buildFlexiblePricingPanel(StateSetter setDialogState) {
    final err = _cartDiscountError;
    final disc = _cartDiscount;
    final below = isBelowCost(_payableTotal, _totalCost);
    final isManager = ref.read(authStateProvider)?.isManagerOrOwner ?? false;
    PaymentSplitResult? split;
    if (_mixedPayment || _partialPayment) {
      try {
        split = splitPayment(_payableTotal, _paymentParts());
      } catch (_) {}
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.accentBlue.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.accentBlue.withValues(alpha: 0.25)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Genel İndirim / Anlaşılan Tutar  •  Ara Toplam ${_currencyFormat.format(_totalPrice)}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            SegmentedButton<DiscountMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: DiscountMode.percent, label: Text('A) %')),
                ButtonSegment(value: DiscountMode.amount, label: Text('B) ₺')),
                ButtonSegment(value: DiscountMode.finalTotal, label: Text('C) Son Tutar')),
              ],
              selected: {_cartDiscountMode},
              onSelectionChanged: (s) => setDialogState(() => _cartDiscountMode = s.first),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _cartDiscountCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                isDense: true,
                labelText: _cartDiscountMode == DiscountMode.percent
                    ? 'İndirim Oranı (%)'
                    : _cartDiscountMode == DiscountMode.amount
                        ? 'İndirim Tutarı (₺)'
                        : 'Anlaşılan Son Tutar (₺)',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onChanged: (_) => setDialogState(() {}),
            ),
            if (err != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(err, style: const TextStyle(color: AppColors.dangerRed, fontSize: 12)),
              )
            else if (disc != 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  disc > 0
                      ? 'İskonto: -${_currencyFormat.format(disc)}'
                      : 'Ek Ücret / Yuvarlama: +${_currencyFormat.format(-disc)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: disc > 0 ? AppColors.dangerRed : AppColors.successGreen,
                  ),
                ),
              ),
            const Divider(height: 18),
            if (_selectedPaymentMethod != 'Açık Hesap') ...[
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _mixedPayment,
                title: const Text('Karma Ödeme (Nakit + Kart / Havale)', style: TextStyle(fontSize: 12.5)),
                onChanged: (v) => setDialogState(() => _mixedPayment = v),
              ),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _partialPayment,
                title: const Text('Kısmi Tahsilat (kalan müşteri carisine)', style: TextStyle(fontSize: 12.5)),
                onChanged: (v) => setDialogState(() => _partialPayment = v),
              ),
              if (_mixedPayment || _partialPayment) ...[
                TextField(
                  controller: _pay1Ctrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: '$_selectedPaymentMethod Tutarı (₺)',
                    hintText: _partialPayment ? '0,00' : 'Boş = kalan tutar',
                  ),
                  onChanged: (_) => setDialogState(() {}),
                ),
                if (_mixedPayment) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _secondPaymentMethod,
                          isDense: true,
                          decoration: const InputDecoration(labelText: '2. Yöntem', isDense: true),
                          items: const ['Nakit', 'Kredi Kartı', 'Havale']
                              .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                              .toList(),
                          onChanged: (v) => setDialogState(() => _secondPaymentMethod = v ?? _secondPaymentMethod),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _pay2Ctrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(isDense: true, labelText: '2. Tutar (₺)'),
                          onChanged: (_) => setDialogState(() {}),
                        ),
                      ),
                    ],
                  ),
                ],
                if (split != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Peşin: ${_currencyFormat.format(split.paid)}  •  Cariye: ${_currencyFormat.format(split.remainder)}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                    ),
                  ),
              ],
            ],
            if (below) ...[
              const SizedBox(height: 6),
              Text(
                'Zararına Satış Uyarısı: son tutar (${_currencyFormat.format(_payableTotal)}) maliyetin (${_currencyFormat.format(_totalCost)}) altında.',
                style: const TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w800, fontSize: 12.5),
              ),
              if (isManager)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _allowBelowCost,
                  activeColor: AppColors.dangerRed,
                  title: const Text('Zararına satışı onaylıyorum (Patron)', style: TextStyle(fontSize: 12.5)),
                  onChanged: (v) => setDialogState(() => _allowBelowCost = v ?? false),
                ),
            ],
          ],
        ),
      ),
    );
  }

  void _showQuickAddCustomerDialog(StateSetter setDialogState) {
    final nameCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        title: const Text(
          'Hızlı Cari Ekle',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.corporateNavy),
        ),
        content: TextField(
          controller: nameCtrl,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: 'Firma / Usta Adı',
            labelStyle: const TextStyle(color: AppColors.textDark),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.corporateNavy),
            ),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('İptal', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.corporateNavy,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              final cleanName = nameCtrl.text.trim();
              if (cleanName.isEmpty) return;
              Navigator.pop(ctx);
              final newCust = Customer(name: cleanName);
              await ref.read(customerProvider.notifier).addCustomer(newCust);
              if (!mounted) return;

              final updatedCustomers = ref.read(customerProvider).value ?? [];
              final created = updatedCustomers.firstWhere(
                (c) => c.name.toLowerCase() == cleanName.toLowerCase(),
                orElse: () => newCust,
              );

              setDialogState(() {
                if (created.id != null) {
                  _selectedCustomerId = created.id;
                  _selectedPaymentMethod = 'Açık Hesap';
                }
              });
              AppSnackBar.showSuccess(context, 'Müşteri eklendi ve seçildi.');
            },
            child: const Text('Ekle'),
          )
        ],
      ),
    );
  }

  Widget _buildDialogTextField(TextEditingController controller, String label, IconData icon) {
    return TextField(
      controller: controller,
      textCapitalization: TextCapitalization.characters,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: AppColors.textDark),
        prefixIcon: Icon(icon, size: 20, color: AppColors.corporateNavy),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.corporateNavy),
        ),
        isDense: true,
      ),
    );
  }

  /// "Toros İş Emrine de İşle (İç Transfer)": perakende satış OLUŞTURMAZ; sepet
  /// `transfer-parts` ile iş emrine tek transaction'da eklenir (stok bir kez düşer,
  /// para iş emri tahsil edilince girer). Çift stok düşümünü önlemek için satışla birbirini dışlar.
  Future<void> _processInternalTransfer() async {
    final order = _activeTorosOrder?.primaryOrder;
    final cart = ref.read(cartProvider);
    if (order == null || cart.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Toros İş Emrine İç Transfer'),
        content: Text(
          '${cart.length} kalem (₺${_totalPrice.toStringAsFixed(2)}) '
          '${PlateUtils.display(order.vehiclePlate ?? order.plateNumber)} plakalı aracın '
          '#${order.orderNumber} iş emrine eklenecek.\n\n'
          'OnPar perakende satışı ve kasa hareketi oluşmaz; stok bir kez düşer. '
          'Ödeme Toros iş emri kapanışında alınır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(dCtx, true),
            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: const Text('İş Emrine Aktar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _isLoading = true);
    try {
      final lines = cart.map((item) {
        final brandPrefix = (item.part.brand?.isNotEmpty ?? false) ? '${item.part.brand} - ' : '';
        return PartTransferLine(
          sparePartId: int.parse(item.part.id!),
          quantity: item.quantity,
          unitPrice: item.part.sellPrice,
          description: '$brandPrefix${item.part.name}',
        );
      }).toList();

      final res = await ref.read(torosRepositoryProvider).transferPartsToWorkOrder(
            order.id,
            lines,
            note: _notesCtrl.text.trim(),
          );

      ref.invalidate(sparePartsProvider);
      ref.invalidate(workOrdersProvider);
      ref.invalidate(workOrderDetailProvider(order.id));
      HardwareFeedback.success();
      if (!mounted) return;
      ref.read(cartProvider.notifier).clearCart();
      setState(() {
        _vehiclePlateCtrl.clear();
        _notesCtrl.clear();
        _internalTransfer = false;
        _activeTorosOrder = null;
        _clearSearchField();
      });
      AppSnackBar.showSuccess(
        context,
        '${res.transferredCount} kalem #${res.orderNumber} iş emrine aktarıldı '
        '(₺${res.transferredPartsTotal.toStringAsFixed(2)}).',
        actionLabel: 'İş Emrine Git',
        onAction: () {
          rootNavigatorKey.currentState?.push(
            MaterialPageRoute(
              builder: (_) => WorkOrderDetailPage(workOrderId: res.workOrderId),
            ),
          );
        },
      );
    } catch (e) {
      HardwareFeedback.error();
      if (mounted) {
        AppSnackBar.showError(
          context,
          'İç transfer yapılamadı: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _processSale() async {
    setState(() => _isLoading = true);
    final cart = ref.read(cartProvider);

    try {
      final List<SaleRecord> records = cart.map((item) {
        final brandPrefix = (item.part.brand != null && item.part.brand!.isNotEmpty)
            ? "${item.part.brand} - " : "";
        return SaleRecord(
          partId: item.part.id!,
          partName: '$brandPrefix${item.part.name}',
          quantity: item.quantity,
          unitPrice: item.unitPrice,
          totalPrice: item.netTotal,
          lineDiscountMode: item.lineDiscountMode?.apiValue,
          lineDiscountValue: item.lineDiscountValue,
          allowBelowCost: _allowBelowCost,
          buyerName: _buyerNameCtrl.text.trim(),
          companyName: _companyNameCtrl.text.trim(),
          vehiclePlate: PlateUtils.normalize(_vehiclePlateCtrl.text),
          vehicleBrandModel: TurkishText.vehicleTitle(_vehicleBrandModelCtrl.text),
          notes: _notesCtrl.text.trim(),
          paymentMethod: _selectedPaymentMethod,
          customerId: _selectedCustomerId,
        );
      }).toList();

      if (widget.editRecord?.id != null && records.length == 1) {
        final single = records.first;
        await ref.read(sparePartsProvider.notifier).updateExistingSale(
              widget.editRecord!.id!,
              SaleRecord(
                id: widget.editRecord!.id,
                partId: single.partId,
                partName: single.partName,
                quantity: single.quantity,
                unitPrice: single.unitPrice,
                totalPrice: single.totalPrice,
                buyerName: single.buyerName,
                companyName: single.companyName,
                vehiclePlate: single.vehiclePlate,
                vehicleBrandModel: single.vehicleBrandModel,
                notes: single.notes,
                paymentMethod: single.paymentMethod,
                customerId: _selectedCustomerId ?? widget.editRecord!.customerId,
                createdAt: widget.editRecord!.createdAt,
              ),
              reason: 'Satış ekranından düzenlendi',
            );
      } else if (_hasFlexiblePricing) {
        // Esnek fiyat / genel indirim / karma-kısmi ödeme: sunucu tek transaction'da işler
        final useSplit = _mixedPayment || _partialPayment;
        await ref.read(erpAdminRepositoryProvider).recordFlexibleBulkSale(
              records,
              discountMode: _cartDiscountValue != null && _cartDiscount != 0 ? _cartDiscountMode : null,
              discountValue: _cartDiscountValue != null && _cartDiscount != 0 ? _cartDiscountValue : null,
              payments: useSplit ? _paymentParts() : null,
              customerId: _selectedCustomerId,
              allowBelowCost: _allowBelowCost,
            );
        ref.invalidate(sparePartsProvider);
        ref.invalidate(salesDataVersionProvider);
        ref.invalidate(customerProvider);
      } else {
        await ref.read(sparePartsProvider.notifier).recordBulkSale(records);
      }

      if (mounted) {
        // Satış başarılıysa Global Sepeti Boşalt
        ref.read(cartProvider.notifier).clearCart();
        _resetFlexibleState();
        
        setState(() {
          _buyerNameCtrl.clear();
          _companyNameCtrl.clear();
          _vehiclePlateCtrl.clear();
          _vehicleBrandModelCtrl.clear();
          _notesCtrl.clear();
          _selectedPaymentMethod = 'Nakit';
          _selectedCustomerId = null;
          _clearSearchField(); 
        });

        if (Navigator.canPop(context)) Navigator.pop(context);
        AppSnackBar.showSuccess(context, 'Satış başarıyla tamamlandı!');
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Satış tamamlanamadı: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final partsAsync = ref.watch(sparePartsProvider);
    final cart = ref.watch(cartProvider); // GLOBAL SEPETİ DİNLİYORUZ
    ref.listen<String?>(posPendingSearchBarcodeProvider, (prev, next) {
      if (next != null && next.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _consumePendingPosBarcode();
        });
      }
    });
    final userRole = ref.watch(userRoleProvider).value;
    final isAdmin = isManagerOrOwner(userRole);

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Hızlı Satış / POS (Sepet)'),
        actions: [
          if (!HardwareBarcodeService.isDesktopPlatform)
            IconButton(
              icon: const Icon(
                Icons.qr_code_scanner_rounded,
                size: 22,
              ),
              onPressed: _scanBarcodeWithCamera,
              tooltip: 'Kamera ile Okut',
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              border: Border(
                bottom: BorderSide(color: AppColors.border(context)),
              ),
            ),
            child: partsAsync.when(
              data: (parts) {
                return Autocomplete<SparePart>(
                  optionsBuilder: (TextEditingValue textEditingValue) {
                    if (textEditingValue.text.isEmpty) {
                      return const Iterable<SparePart>.empty();
                    }
                    return parts.where((SparePart part) {
                      final query = textEditingValue.text.trim().toLowerCase();
                      return part.name.toLowerCase().contains(query) ||
                          (part.barcode?.toLowerCase().contains(query) ?? false) ||
                          (part.oemCode?.toLowerCase().contains(query) ?? false) ||
                          (part.brand?.toLowerCase().contains(query) ?? false);
                    });
                  },
                  displayStringForOption: (SparePart option) => option.name,
                  onSelected: (SparePart selection) {
                    _addToCart(selection);
                  },
                  fieldViewBuilder: (context, textEditingController, focusNode, onFieldSubmitted) {
                    _searchFieldController = textEditingController;

                    return TextField(
                      controller: textEditingController,
                      focusNode: focusNode,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (val) {
                        final cleaned =
                            HardwareBarcodeService.normalizeScannedBarcode(val);
                        final effective =
                            cleaned.isNotEmpty ? cleaned : val.trim();
                        if (effective.isNotEmpty) {
                          _processScannedBarcode(effective);
                        }
                      },
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                        fontFeatures: ErpTheme.tabularFigures,
                      ),
                      decoration: const InputDecoration(
                        hintText:
                            'Parça adı, Marka, OEM yazın veya doğrudan barkod okutun...',
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                      ),
                    );
                  },
                  optionsViewBuilder: (context, onSelected, options) {
                    return Align(
                      alignment: Alignment.topLeft,
                      child: Material(
                        color: AppColors.surface(context),
                        elevation: 2,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                          side: BorderSide(color: AppColors.borderStrong(context)),
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: 260,
                            maxWidth: MediaQuery.of(context).size.width - 32,
                          ),
                          child: ListView.separated(
                            padding: EdgeInsets.zero,
                            itemCount: options.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              color: AppColors.border(context),
                            ),
                            itemBuilder: (BuildContext context, int index) {
                              final option = options.elementAt(index);
                              final isOutOfStock = option.stockQuantity <= 0;
                              return ListTile(
                                dense: true,
                                leading: Icon(
                                  Icons.inventory_2_outlined,
                                  size: 18,
                                  color: AppColors.textSecondary(context),
                                ),
                                title: Text(
                                  option.name,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                    color: isOutOfStock
                                        ? AppColors.textTertiary(context)
                                        : AppColors.textPrimary(context),
                                  ),
                                ),
                                subtitle: Text(
                                  'OEM: ${option.oemCode ?? "-"} • ₺${option.sellPrice.toStringAsFixed(2)} • Stok: ${option.stockQuantity}',
                                  style: ErpTheme.tabular(
                                    fontSize: 11.5,
                                    color: AppColors.textSecondary(context),
                                  ),
                                ),
                                trailing: isOutOfStock
                                    ? const Text(
                                        'TÜKENDİ',
                                        style: TextStyle(
                                          color: AppColors.dangerRed,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.add_shopping_cart_rounded,
                                        size: 18,
                                        color: AppColors.energeticOrange,
                                      ),
                                onTap: isOutOfStock ? null : () => onSelected(option),
                              );
                            },
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => const LinearProgressIndicator(minHeight: 2),
              error: (err, _) => Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.energeticOrange.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                  border: Border.all(
                    color: AppColors.energeticOrange.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.cloud_off_rounded,
                      color: AppColors.energeticOrange,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Katalog senkronize edilemedi: ${DioErrorHandler.getErrorMessage(err)}',
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => ref.invalidate(sparePartsProvider),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Yenile'),
                    ),
                  ],
                ),
              ),
            ),
          ),

          Expanded(
            child: cart.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.shopping_cart_outlined,
                          size: 48,
                          color: AppColors.textTertiary(context),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Sepetiniz Boş\nYukarıdan arayın veya barkod okutun',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: cart.length,
                    itemBuilder: (context, index) {
                      final item = cart[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.part.name,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        color: AppColors.textPrimary(context),
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 3),
                                    InkWell(
                                      onTap: widget.editRecord == null
                                          ? () => _showLinePriceDialog(item)
                                          : null,
                                      child: Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              item.hasCustomPricing
                                                  ? 'Birim: ₺${item.unitPrice.toStringAsFixed(2)} (Liste ₺${item.part.sellPrice.toStringAsFixed(2)})'
                                                      '${item.line.discount != 0 ? '  •  İnd. -₺${item.line.discount.toStringAsFixed(2)}' : ''}'
                                                      '  •  Net: ₺${item.netTotal.toStringAsFixed(2)}'
                                                  : 'Birim: ₺${item.part.sellPrice.toStringAsFixed(2)}  •  Ara Toplam: ₺${(item.part.sellPrice * item.quantity).toStringAsFixed(2)}',
                                              style: ErpTheme.tabular(
                                                color: item.hasCustomPricing
                                                    ? AppColors.accentBlue
                                                    : AppColors.textSecondary(context),
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                          if (widget.editRecord == null) ...[
                                            const SizedBox(width: 4),
                                            Icon(
                                              Icons.edit_outlined,
                                              size: 13,
                                              color: AppColors.textTertiary(context),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (isBelowCost(item.netTotal, item.part.buyPrice * item.quantity))
                                      const Text(
                                        'Zararına Satış Uyarısı',
                                        style: TextStyle(
                                          color: AppColors.dangerRed,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  color: AppColors.bg(context),
                                  borderRadius: BorderRadius.circular(
                                    ErpTheme.buttonRadius,
                                  ),
                                  border: Border.all(
                                    color: AppColors.borderStrong(context),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.remove_rounded,
                                        size: 17,
                                        color: AppColors.dangerRed,
                                      ),
                                      onPressed: () => _updateCartItem(
                                        item.part.id!,
                                        item.quantity,
                                        -1,
                                        item.part.stockQuantity,
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      child: Text(
                                        '${item.quantity}',
                                        style: ErpTheme.tabular(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textPrimary(context),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        Icons.add_rounded,
                                        size: 17,
                                        color: AppColors.textPrimary(context),
                                      ),
                                      onPressed: () => _updateCartItem(
                                        item.part.id!,
                                        item.quantity,
                                        1,
                                        item.part.stockQuantity,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              border: Border(
                top: BorderSide(color: AppColors.border(context), width: 1),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Üst kısım (kâr + plaka + Toros banner'ı) sınırlı yükseklikte kaydırılır;
                  // GENEL TOPLAM + ÖDEME AL satırı her ekran boyutunda görünür kalır.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: (MediaQuery.sizeOf(context).height * 0.32)
                          .clamp(96.0, 260.0),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                  if (isAdmin && cart.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Tahmini Net Kâr',
                            style: TextStyle(
                              color: AppColors.textTertiary(context),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '₺${_netProfit.toStringAsFixed(2)}',
                            style: ErpTheme.tabular(
                              color: AppColors.textPrimary(context),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PosPlatePanel(
                      controller: _vehiclePlateCtrl,
                      internalTransfer: _internalTransfer,
                      allowInternalTransfer: widget.editRecord == null,
                      onInternalTransferChanged: (v) =>
                          setState(() => _internalTransfer = v),
                      onActiveOrderChanged: (r) =>
                          setState(() => _activeTorosOrder = r),
                    ),
                  ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'GENEL TOPLAM',
                              style: TextStyle(
                                color: AppColors.textTertiary(context),
                                fontWeight: FontWeight.w700,
                                fontSize: 10.5,
                                letterSpacing: 0.5,
                              ),
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _currencyFormat.format(_payableTotal),
                                maxLines: 1,
                                style: ErpTheme.tabular(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.successGreen,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        height: 44,
                        child: ElevatedButton.icon(
                          onPressed: (cart.isEmpty || _isLoading)
                              ? null
                              : (_isInternalTransferMode
                                  ? _processInternalTransfer
                                  : _showCheckoutDialog),
                          icon: _isLoading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  _isInternalTransferMode
                                      ? Icons.swap_horiz_rounded
                                      : Icons.payments_outlined,
                                  size: 18,
                                ),
                          label: Text(
                            _isInternalTransferMode ? 'İŞ EMRİNE AKTAR' : 'ÖDEME AL',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _isInternalTransferMode
                                ? AppColors.energeticOrange
                                : AppColors.successGreen,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 22),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}