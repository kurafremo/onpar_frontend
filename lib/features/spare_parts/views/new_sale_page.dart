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

  // Dinamik Fiyat Hesaplayıcıları (Global sepetten okur)
  double get _totalPrice => ref.read(cartProvider).fold(0, (sum, item) => sum + (item.part.sellPrice * item.quantity));
  double get _totalCost => ref.read(cartProvider).fold(0, (sum, item) => sum + (item.part.buyPrice * item.quantity));
  double get _netProfit => _totalPrice - _totalCost;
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
                            '₺${_totalPrice.toStringAsFixed(2)}', 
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
          unitPrice: item.part.sellPrice,
          totalPrice: item.part.sellPrice * item.quantity,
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
            );
      } else {
        await ref.read(sparePartsProvider.notifier).recordBulkSale(records);
      }

      if (mounted) {
        // Satış başarılıysa Global Sepeti Boşalt
        ref.read(cartProvider.notifier).clearCart();
        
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
    final isAdmin = userRole == 'admin' || userRole == 'patron';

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
                                    Text(
                                      'Birim: ₺${item.part.sellPrice.toStringAsFixed(2)}  •  Ara Toplam: ₺${(item.part.sellPrice * item.quantity).toStringAsFixed(2)}',
                                      style: ErpTheme.tabular(
                                        color: AppColors.textSecondary(context),
                                        fontSize: 12,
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
                                _currencyFormat.format(_totalPrice),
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