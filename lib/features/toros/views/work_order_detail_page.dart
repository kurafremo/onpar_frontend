import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/erp_pdf_helper.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/erp_discount.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/barcode_quick_action_dialog.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../executive/providers/executive_provider.dart';
import '../../spare_parts/models/spare_part_model.dart';
import '../../spare_parts/providers/customer_provider.dart';
import '../../spare_parts/providers/spare_part_provider.dart';
import '../../spare_parts/views/sales_ledger_page.dart';
import '../models/work_order_model.dart';
import '../providers/toros_provider.dart';
import 'toros_customer_detail_page.dart';
import 'toros_vehicle_detail_page.dart';
import 'work_order_edit_actions.dart';
import '../../spare_parts/providers/auth_provider.dart';

/// Faz 5: Toros İş Emri Yönetim Ekranı (WorkOrderDetailPage)
/// - GÖREV 1: Durum Stepper & Dropdown (PUT /api/toros/work-orders/{id}/status), Parça & İşçilik Ekleme, ListView ve Formatlı (₺) total_cost
/// - GÖREV 2: AppBar Sağ Üst 'Yazdır' İkonu -> ErpPdfHelper.previewTorosWorkOrderPdf(workOrderId)
/// - GÖREV 3: AWAITING_PAYMENT Durumunda 'Tahsilat Yap' Checkout Modal -> Ayrıştırılmış Toros & OnPar Borçları ve Çapraz Tahsilat (Virman)
class WorkOrderDetailPage extends ConsumerStatefulWidget {
  final int workOrderId;

  const WorkOrderDetailPage({super.key, required this.workOrderId});

  @override
  ConsumerState<WorkOrderDetailPage> createState() =>
      _WorkOrderDetailPageState();
}

class _WorkOrderDetailPageState extends ConsumerState<WorkOrderDetailPage> {
  bool _isGeneratingPdf = false;
  bool _isUpdatingStatus = false;

  /// Durum açılır listesini sunucudaki gerçek duruma sıfırlamak için (onay iptal edilirse eski değer görünsün).
  int _statusFieldEpoch = 0;

  /// Kalem ekleme/silme sırasında çift tıklama ile ÇİFT kalem / çift stok düşümü olmasın.
  bool _itemMutationBusy = false;
  VoidCallback? _unregisterBarcodeHandler;

  final NumberFormat _currencyFormat = NumberFormat.currency(
    locale: 'tr_TR',
    symbol: '₺',
    decimalDigits: 2,
  );

  @override
  void initState() {
    super.initState();
    _unregisterBarcodeHandler = HardwareBarcodeService().registerScopedHandler(
      debugLabel: 'İş Emri Parça Ekleme',
      contextGetter: () => context,
      onBarcode: (scannedBarcode) {
        // Bu iş emrini Evrensel Barkod Modalının "İş Emrine Ekle" aksiyonuna ön-seçili hedef yap
        // ve kararı 2/3 seçenekli modal'a bırak.
        BarcodeQuickActionDialog.activeWorkOrderIdHint = widget.workOrderId;
        return false;
      },
    );
  }

  @override
  void dispose() {
    _unregisterBarcodeHandler?.call();
    super.dispose();
  }

  static const List<Map<String, String>> _lifecycleSteps = [
    {'key': 'CREATED', 'short': 'Kabul', 'label': 'Araç Kabul'},
    {
      'key': 'DIAGNOSTICS',
      'short': 'Ekspertiz',
      'label': 'Ekspertiz / Teşhis',
    },
    {
      'key': 'IN_PROGRESS',
      'short': 'Tamirde',
      'label': 'Tamirde / İşlemde',
    },
    {
      'key': 'AWAITING_PAYMENT',
      'short': 'Ödeme',
      'label': 'Ödeme Bekliyor',
    },
    {
      'key': 'CLOSED',
      'short': 'Kapandı',
      'label': 'Teslim Edildi / Kapandı',
    },
  ];

  String _statusLabelTr(String key) {
    final step = _lifecycleSteps.where((s) => s['key'] == key).firstOrNull;
    if (step != null) return step['label']!;
    if (key == 'CANCELLED') return 'İptal Edildi';
    return key;
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'CREATED':
      case 'DIAGNOSTICS':
        return AppColors.accentBlue;
      case 'IN_PROGRESS':
        return AppColors.energeticOrange;
      case 'AWAITING_PAYMENT':
        return AppColors.warningAmber;
      case 'CLOSED':
        return AppColors.successGreen;
      case 'CANCELLED':
        return AppColors.dangerRed;
      default:
        return AppColors.corporateNavy;
    }
  }

  int _getStepIndex(String status) {
    final idx = _lifecycleSteps.indexWhere((s) => s['key'] == status);
    return idx >= 0 ? idx : 0;
  }

  // ===========================================================================
  // GÖREV 1: DURUM DEĞİŞTİRME (PUT İSTEĞİ)
  // ===========================================================================
  Future<void> _handleChangeStatus(
    WorkOrder order,
    String newStatus, {
    String? diagnosis,
  }) async {
    if (newStatus == order.status && diagnosis == null) return;
    // Çift tıklama / eşzamanlı durum değişikliği koruması
    if (_isUpdatingStatus) return;

    // Yanlışlıkla "Teslim Edildi" yapılan kaydı geri alma: kullanıcıya kasa/stok güvencesini açıkla.
    if (order.status == 'CLOSED' && newStatus != 'CLOSED') {
      final confirmReopen = await showDialog<bool>(
        context: context,
        builder: (dCtx) => AlertDialog(
          icon: const Icon(
            Icons.undo_rounded,
            color: AppColors.warningAmber,
            size: 30,
          ),
          title: const Text('Teslim Durumunu Geri Al'),
          content: Text(
            'İş emri "${_statusLabelTr(newStatus)}" durumuna geri alınacak.\n\n'
            'Alınmış tahsilatlar, kasa hareketleri, OnPar stok düşümleri ve satış defteri kayıtları '
            'KORUNUR; tekrar "Teslim Edildi" yapıldığında hiçbiri ikinci kez yazılmaz.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.warningAmber,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Geri Al'),
            ),
          ],
        ),
      );
      if (confirmReopen != true || !mounted) return;
    }

    if (newStatus == 'CLOSED' || newStatus == 'CANCELLED') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (dCtx) => AlertDialog(
          title: Text(
            newStatus == 'CLOSED' ? 'İş Emrini Kapat' : 'İş Emrini İptal Et',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          content: Text(
            newStatus == 'CLOSED'
                ? 'İş emri "Teslim Edildi / Kapandı" durumuna alınacak. Devam edilsin mi?'
                : 'İş emri iptal edilecek ve kullanılan yedek parçalar OnPar stoğuna iade edilecektir. Onaylıyor musunuz?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Vazgeç'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: newStatus == 'CANCELLED'
                    ? AppColors.dangerRed
                    : AppColors.corporateNavy,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Onayla'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }

    setState(() => _isUpdatingStatus = true);
    try {
      await ref.read(torosRepositoryProvider).updateWorkOrderStatus(
            order.id,
            status: newStatus,
            diagnosis: diagnosis ?? order.diagnosis,
          );
      ref.invalidate(workOrderDetailProvider(order.id));
      ref.read(workOrdersProvider.notifier).refresh();
      ref.invalidate(executiveDashboardProvider);
      ref.invalidate(executiveAlertsProvider);
      if (mounted) {
        AppSnackBar.showSuccess(
          context,
          'İş emri durumu "${_statusLabelTr(newStatus)}" olarak güncellendi.',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Durum güncellenemedi: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdatingStatus = false);
    }
  }

  // ===========================================================================
  // GÖREV 2: SERVİS FORMU PDF YAZDIRMA (ErpPdfHelper.previewTorosWorkOrderPdf)
  // ===========================================================================
  Future<void> _handlePrintPdf(int workOrderId) async {
    setState(() => _isGeneratingPdf = true);
    try {
      await ErpPdfHelper.previewTorosWorkOrderPdf(
        workOrderId,
        context: context,
      );
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Servis formu PDF oluşturulamadı: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  // --- WHATSAPP İLE FATURA / ÖZET PAYLAŞ ---
  Future<void> _handleShareWhatsApp(WorkOrder order) async {
    final phone = order.customerPhone?.replaceAll(RegExp(r'\D'), '') ?? '';
    final text = """
*TOROS TAMİRHANE SERVİS FORMU*
İş Emri No: #${order.orderNumber}
Plaka: ${order.vehiclePlate ?? order.plateNumber ?? ''} (${order.vehicleInfo ?? ''})
Sayın: ${order.customerName ?? 'Müşterimiz'}

*Servis Kalemleri:*
${order.items.map((i) => "• ${i.itemType == 'PART' ? '[PARÇA]' : '[İŞÇİLİK]'} ${i.description} x${i.quantity} = ${_currencyFormat.format(i.totalPrice)}").join('\n')}

*Genel Toplam: ${_currencyFormat.format(order.totalCost)}*
""";

    final appUri = Uri.parse(
      "whatsapp://send?${phone.isNotEmpty ? 'phone=$phone&' : ''}text=${Uri.encodeComponent(text)}",
    );
    final webUri = Uri.parse(
      "https://wa.me/${phone.isNotEmpty ? phone : ''}?text=${Uri.encodeComponent(text)}",
    );
    if (await canLaunchUrl(appUri)) {
      await launchUrl(appUri);
    } else if (await canLaunchUrl(webUri)) {
      await launchUrl(webUri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      AppSnackBar.showError(context, 'WhatsApp açılamadı.');
    }
  }

  // ===========================================================================
  // GÖREV 1: YEDEK PARÇA EKLE MODALI (ON-PAR STOKTAN ATOMİK DÜŞÜM)
  // ===========================================================================
  void _showAddPartModal(WorkOrder order, {SparePart? initialPart}) {
    SparePart? selectedPart = initialPart;
    final qtyController = TextEditingController(text: '1');
    final priceController = TextEditingController(
      text: initialPart != null ? initialPart.sellPrice.toStringAsFixed(2) : '',
    );
    final searchCtrl = TextEditingController(
      text: initialPart != null ? initialPart.name : '',
    );
    String query = initialPart != null
        ? (initialPart.oemCode ?? initialPart.barcode ?? initialPart.name)
        : '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
              top: 20,
              left: 20,
              right: 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Yedek Parça Ekle (On-Par Stoktan Düşer)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: AppColors.corporateNavy,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const Divider(),
                TextField(
                  controller: searchCtrl,
                  decoration: const InputDecoration(
                    labelText:
                        'On-Par Stoklarında Ara (Parça Adı / OEM / Barkod)',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (val) {
                    setModalState(() => query = val.trim());
                  },
                ),
                const SizedBox(height: 10),
                FutureBuilder<List<SparePart>>(
                  future: ref
                      .read(sparePartRepositoryProvider)
                      .getSpareParts(query: query),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }
                    final parts = snapshot.data ?? [];
                    if (parts.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'Eşleşen yedek parça bulunamadı.',
                          style: TextStyle(color: Colors.grey),
                        ),
                      );
                    }
                    return Container(
                      height: 160,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: ListView.builder(
                        itemCount: parts.length > 12 ? 12 : parts.length,
                        itemBuilder: (context, idx) {
                          final p = parts[idx];
                          final isSel = selectedPart?.id == p.id;
                          return ListTile(
                            dense: true,
                            selected: isSel,
                            selectedTileColor:
                                AppColors.energeticOrange.withValues(alpha: 0.12),
                            title: Text(
                              p.name,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              'Stok: ${p.stockQuantity} | Satış: ${_currencyFormat.format(p.sellPrice)} | OEM: ${p.oemCode ?? "-"}',
                            ),
                            onTap: () {
                              setModalState(() {
                                selectedPart = p;
                                priceController.text =
                                    p.sellPrice.toStringAsFixed(2);
                              });
                            },
                          );
                        },
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
                if (selectedPart != null) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: qtyController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Adet',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: priceController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Birim Fiyat (₺)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.corporateNavy,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        final parsedQty = int.tryParse(qtyController.text.trim());
                        if (parsedQty == null || parsedQty < 1) {
                          AppSnackBar.showError(
                            this.context,
                            'Yedek parça adedi en az 1 tam sayı olmalıdır.',
                          );
                          return;
                        }
                        if (parsedQty > selectedPart!.stockQuantity) {
                          AppSnackBar.showError(
                            this.context,
                            'Yetersiz OnPar stoğu! Mevcut stok: ${selectedPart!.stockQuantity} adet.',
                          );
                          return;
                        }
                        final price = double.tryParse(
                          priceController.text.replaceAll(',', '.'),
                        );
                        if (price == null || price < 0) {
                          AppSnackBar.showError(
                            this.context,
                            'Geçerli bir birim fiyat giriniz.',
                          );
                          return;
                        }

                        if (_itemMutationBusy) return;
                        _itemMutationBusy = true;
                        Navigator.pop(ctx);
                        try {
                          await ref
                              .read(torosRepositoryProvider)
                              .addWorkOrderItem(
                                order.id,
                                itemType: 'PART',
                                productId: int.tryParse(selectedPart!.id ?? ''),
                                description: selectedPart!.name,
                                quantity: parsedQty.toDouble(),
                                unitPrice: price,
                              );
                          ref.invalidate(workOrderDetailProvider(order.id));
                          ref.read(workOrdersProvider.notifier).refresh();
                          if (mounted) {
                            AppSnackBar.showSuccess(
                              this.context,
                              'Yedek parça eklendi ve On-Par stoğundan atomik olarak düşüldü.',
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            AppSnackBar.showError(
                              this.context,
                              'Parça eklenemedi: ${DioErrorHandler.getErrorMessage(e)}',
                            );
                          }
                        } finally {
                          _itemMutationBusy = false;
                        }
                      },
                      icon: const Icon(
                        Icons.add_shopping_cart,
                        color: AppColors.energeticOrange,
                      ),
                      label: const Text(
                        'İş Emrine Ekle (Stoğu Düş)',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }

  // ===========================================================================
  // GÖREV 1: İŞÇİLİK EKLE MODALI
  // ===========================================================================
  void _showAddLaborModal(WorkOrder order) {
    final descController = TextEditingController();
    final hoursController = TextEditingController(text: '1.0');
    final priceController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        title: const Text(
          'İşçilik Kalemi Ekle',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: descController,
              decoration: const InputDecoration(
                labelText: 'İşçilik Açıklaması (Örn: Ön Takım & Fren Bakımı)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: hoursController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Saat / Miktar',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: priceController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Birim Ücret (₺)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.corporateNavy,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              if (descController.text.trim().isEmpty) {
                AppSnackBar.showError(
                  context,
                  'İşçilik açıklaması boş bırakılamaz.',
                );
                return;
              }
              final qty = double.tryParse(
                hoursController.text.replaceAll(',', '.'),
              );
              final price = double.tryParse(
                priceController.text.replaceAll(',', '.'),
              );
              if (qty == null || qty <= 0) {
                AppSnackBar.showError(
                  context,
                  'Saat / miktar 0\'dan büyük olmalıdır.',
                );
                return;
              }
              if (price == null || price < 0) {
                AppSnackBar.showError(
                  context,
                  'Geçerli bir birim ücret giriniz.',
                );
                return;
              }

              if (_itemMutationBusy) return;
              _itemMutationBusy = true;
              Navigator.pop(ctx);
              try {
                await ref.read(torosRepositoryProvider).addWorkOrderItem(
                      order.id,
                      itemType: 'LABOR',
                      description: descController.text.trim(),
                      quantity: qty,
                      unitPrice: price,
                    );
                ref.invalidate(workOrderDetailProvider(order.id));
                ref.read(workOrdersProvider.notifier).refresh();
                if (mounted) {
                  AppSnackBar.showSuccess(context, 'İşçilik kalemi eklendi.');
                }
              } catch (e) {
                if (mounted) {
                  AppSnackBar.showError(
                    context,
                    'İşçilik eklenemedi: ${DioErrorHandler.getErrorMessage(e)}',
                  );
                }
              } finally {
                _itemMutationBusy = false;
              }
            },
            child: const Text('Ekle'),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // FAZ 5.5: BAĞIMSIZ TOROS SERVİS TAHSİLATI + OPSİYONEL ÇAPRAZ KASA VİRMAN MODALI
  // ===========================================================================
  void _showCheckoutVirmanModal(WorkOrder order) {
    final torosPayController = TextEditingController(
      text: (order.remainingAmount > 0 ? order.remainingAmount : order.totalCost)
          .toStringAsFixed(2),
    );
    final onparAmountController = TextEditingController(
      text: order.customerOnparBalance > 0
          ? order.customerOnparBalance.toStringAsFixed(2)
          : '',
    );
    String selectedPaymentMethod = 'Nakit';
    String selectedTargetRegister = 'TOROS_KASA';
    // Karma ödeme (ör. Nakit + Kart) ve kısmi tahsilat (kalan Toros carisine)
    bool mixedPayment = false;
    String secondPaymentMethod = 'Kredi Kartı';
    final secondPayController = TextEditingController();
    bool remainderToAccount = false;
    bool closeAfterPayment = true;
    bool isProcessingVirman = false;
    bool isClosingOrder = false;

    final canUseOnAccount =
        !order.isGuestCustomer && order.serviceCustomerId != null;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 600),
      backgroundColor: AppColors.surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(ErpTheme.modalRadius),
        ),
        side: BorderSide(color: AppColors.border(context)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final torosTotalDebt = order.remainingAmount + order.customerTorosBalance;
          final onparDebt = order.customerOnparBalance;
          final isOnAccount = selectedPaymentMethod == 'Açık Hesap';
          final isOnparKasa = selectedTargetRegister == 'ONPAR_KASA';

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              top: 20,
              left: 20,
              right: 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.energeticOrange
                                    .withValues(alpha: 0.12),
                                borderRadius:
                                    BorderRadius.circular(ErpTheme.buttonRadius),
                                border: Border.all(
                                  color: AppColors.energeticOrange
                                      .withValues(alpha: 0.30),
                                ),
                              ),
                              child: const Icon(
                                Icons.point_of_sale_rounded,
                                color: AppColors.energeticOrange,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Toros Servis Tahsilat Merkezi',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                  Text(
                                    'Müşteri: ${order.customerName ?? "Misafir"} ${order.isGuestCustomer ? "(Misafir)" : ""}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  Divider(height: 24, color: AppColors.border(context)),

                  // 1. BORÇ ÖZET KARTLARI
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle(context),
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            border: Border.all(color: AppColors.border(context)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.car_repair_rounded,
                                    size: 16,
                                    color: AppColors.energeticOrange,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      'Toros Servis Tutarı',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textSecondary(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _currencyFormat.format(order.remainingAmount),
                                style: ErpTheme.tabular(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.textPrimary(context),
                                ),
                              ),
                              Text(
                                'Toplam: ${_currencyFormat.format(order.totalCost)} | Eski Cari: ${_currencyFormat.format(order.customerTorosBalance)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.textTertiary(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (order.hasOnparBridge) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.energeticOrange.withValues(alpha: 0.08),
                              borderRadius:
                                  BorderRadius.circular(ErpTheme.cardRadius),
                              border: Border.all(
                                color: AppColors.energeticOrange.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.inventory_2_outlined,
                                      size: 16,
                                      color: AppColors.energeticOrange,
                                    ),
                                    SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        'OnPar Parça Borcu',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.energeticOrange,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _currencyFormat.format(onparDebt),
                                  style: ErpTheme.tabular(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.energeticOrange,
                                  ),
                                ),
                                Text(
                                  'Toplam Servis+Cari: ${_currencyFormat.format(torosTotalDebt)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: AppColors.textTertiary(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 2. ÖDEME YÖNTEMİ SEÇİCİ
                  DropdownButtonFormField<String>(
                    initialValue: selectedPaymentMethod,
                    decoration: const InputDecoration(
                      labelText: 'Tahsilat Yöntemi',
                      prefixIcon: Icon(Icons.payments_outlined),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(value: 'Nakit', child: Text('Nakit')),
                      const DropdownMenuItem(
                        value: 'Kredi Kartı',
                        child: Text('Kredi Kartı / POS'),
                      ),
                      const DropdownMenuItem(
                        value: 'Havale/EFT',
                        child: Text('Havale / EFT'),
                      ),
                      if (canUseOnAccount)
                        const DropdownMenuItem(
                          value: 'Açık Hesap',
                          child: Text('Açık Hesap (Toros Servis Carisine Yaz)'),
                        ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => selectedPaymentMethod = val);
                      }
                    },
                  ),

                  // 2B. HEDEF KASA SEÇİCİ (TOROS KASASI / ONPAR KASASI) — GÖREV 2
                  if (!isOnAccount) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Tahsilatın Gireceği Hedef Kasa',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            onTap: () => setModalState(
                              () => selectedTargetRegister = 'TOROS_KASA',
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: !isOnparKasa
                                    ? AppColors.energeticOrange
                                        .withValues(alpha: 0.12)
                                    : AppColors.surfaceSubtle(context),
                                borderRadius:
                                    BorderRadius.circular(ErpTheme.cardRadius),
                                border: Border.all(
                                  color: !isOnparKasa
                                      ? AppColors.energeticOrange
                                      : AppColors.border(context),
                                  width: !isOnparKasa ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.car_repair_rounded,
                                    size: 18,
                                    color: !isOnparKasa
                                        ? AppColors.energeticOrange
                                        : AppColors.textTertiary(context),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Toros Kasası',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13,
                                            color: !isOnparKasa
                                                ? AppColors.energeticOrange
                                                : AppColors.textPrimary(context),
                                          ),
                                        ),
                                        Text(
                                          'Tamirhane kasası',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color:
                                                AppColors.textTertiary(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            onTap: () => setModalState(
                              () => selectedTargetRegister = 'ONPAR_KASA',
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isOnparKasa
                                    ? AppColors.accentBlue
                                        .withValues(alpha: 0.12)
                                    : AppColors.surfaceSubtle(context),
                                borderRadius:
                                    BorderRadius.circular(ErpTheme.cardRadius),
                                border: Border.all(
                                  color: isOnparKasa
                                      ? AppColors.accentBlue
                                      : AppColors.border(context),
                                  width: isOnparKasa ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.inventory_2_outlined,
                                    size: 18,
                                    color: isOnparKasa
                                        ? AppColors.accentBlue
                                        : AppColors.textTertiary(context),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'OnPar Kasası',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13,
                                            color: isOnparKasa
                                                ? AppColors.accentBlue
                                                : AppColors.textPrimary(context),
                                          ),
                                        ),
                                        Text(
                                          'Yedek parça kasası',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color:
                                                AppColors.textTertiary(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: (isOnparKasa
                                ? AppColors.accentBlue
                                : AppColors.energeticOrange)
                            .withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: (isOnparKasa
                                  ? AppColors.accentBlue
                                  : AppColors.energeticOrange)
                              .withValues(alpha: 0.28),
                        ),
                      ),
                      child: Text(
                        isOnparKasa
                            ? 'OnPar Kasasına ödeme: Parça tutarı anında OnPar Satış Defterine işlenir, kalan işçilik/Toros payı için OnPar → Toros ters virman oluşturulur.'
                            : 'Toros Kasasına ödeme: Tutar Toros kasasına girer; kullanılan OnPar parçaları için Toros → OnPar bekleyen virman oluşturulur.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),
                  TextField(
                    controller: torosPayController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: ErpTheme.tabular(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                    decoration: InputDecoration(
                      labelText: mixedPayment
                          ? '1. Ödeme Tutarı ($selectedPaymentMethod, ₺)'
                          : 'Tahsil / İşlem Tutarı (₺)',
                      prefixIcon: const Icon(Icons.currency_lira),
                      isDense: true,
                    ),
                    onChanged: (_) => setModalState(() {}),
                  ),
                  if (!isOnAccount) ...[
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: mixedPayment,
                      title: const Text(
                        'Karma Ödeme (ör. Nakit + Kart / Havale)',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      onChanged: (v) => setModalState(() => mixedPayment = v),
                    ),
                    if (mixedPayment)
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: secondPaymentMethod,
                              decoration: const InputDecoration(
                                labelText: '2. Ödeme Yöntemi',
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(value: 'Nakit', child: Text('Nakit')),
                                DropdownMenuItem(value: 'Kredi Kartı', child: Text('Kredi Kartı')),
                                DropdownMenuItem(value: 'Havale/EFT', child: Text('Havale / EFT')),
                              ],
                              onChanged: (v) => setModalState(
                                () => secondPaymentMethod = v ?? secondPaymentMethod,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: secondPayController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                labelText: '2. Tutar (₺)',
                                isDense: true,
                              ),
                              onChanged: (_) => setModalState(() {}),
                            ),
                          ),
                        ],
                      ),
                    if (canUseOnAccount)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: remainderToAccount,
                        activeColor: AppColors.energeticOrange,
                        title: Builder(
                          builder: (_) {
                            final a1 = double.tryParse(torosPayController.text.replaceAll(',', '.')) ?? 0;
                            final a2 = mixedPayment
                                ? (double.tryParse(secondPayController.text.replaceAll(',', '.')) ?? 0)
                                : 0;
                            final rest = round2(order.remainingAmount - a1 - a2);
                            return Text(
                              'Kısmi tahsilat: kalan ${_currencyFormat.format(rest > 0 ? rest : 0)} Toros carisine (Açık Hesap) yazılsın',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            );
                          },
                        ),
                        onChanged: (v) => setModalState(() => remainderToAccount = v ?? false),
                      ),
                  ],
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: closeAfterPayment,
                    activeColor: AppColors.energeticOrange,
                    title: Text(
                      'Tahsilat sonrası iş emrini kapat',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    onChanged: (v) =>
                        setModalState(() => closeAfterPayment = v ?? true),
                  ),
                  const SizedBox(height: 8),

                  // 3. TOROS İŞ EMRİ TAHSİLATINI TAMAMLA
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isOnAccount
                            ? AppColors.energeticOrange
                            : (isOnparKasa
                                ? AppColors.accentBlue
                                : AppColors.successGreen),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(ErpTheme.buttonRadius),
                        ),
                      ),
                      onPressed: isClosingOrder
                          ? null
                          : () async {
                              final amount = double.tryParse(
                                torosPayController.text.replaceAll(',', '.'),
                              );
                              final amount2 = mixedPayment
                                  ? double.tryParse(
                                      secondPayController.text.replaceAll(',', '.'),
                                    )
                                  : null;
                              final useSplit = !isOnAccount &&
                                  (mixedPayment || remainderToAccount);
                              if (useSplit) {
                                final parts = <PaymentPart>[
                                  if (amount != null && amount > 0)
                                    PaymentPart(selectedPaymentMethod, amount),
                                  if (amount2 != null && amount2 > 0)
                                    PaymentPart(secondPaymentMethod, amount2),
                                ];
                                try {
                                  splitPayment(order.remainingAmount, parts);
                                } catch (e) {
                                  AppSnackBar.showError(
                                    this.context,
                                    'Ödeme toplamı kalan tutarı (${_currencyFormat.format(order.remainingAmount)}) aşıyor.',
                                  );
                                  return;
                                }
                                if (parts.isEmpty && !remainderToAccount) {
                                  AppSnackBar.showError(this.context, 'Ödeme tutarı giriniz.');
                                  return;
                                }
                                setModalState(() => isClosingOrder = true);
                                try {
                                  await ref
                                      .read(torosRepositoryProvider)
                                      .recordWorkOrderPayment(
                                        order.id,
                                        paymentMethod: selectedPaymentMethod,
                                        targetRegister: selectedTargetRegister,
                                        closeOrder: closeAfterPayment,
                                        payments: parts
                                            .map((p) => {
                                                  ...p.toJson(),
                                                  'target_register': selectedTargetRegister,
                                                })
                                            .toList(),
                                        remainderToAccount: remainderToAccount,
                                      );
                                  ref.invalidate(workOrderDetailProvider(order.id));
                                  ref.invalidate(serviceCustomersProvider);
                                  ref.invalidate(torosMetricsProvider);
                                  ref.invalidate(dailyLedgerSalesProvider);
                                  ref.invalidate(executiveDashboardProvider);
                                  ref.read(workOrdersProvider.notifier).refresh();
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  if (mounted) {
                                    AppSnackBar.showSuccess(
                                      this.context,
                                      remainderToAccount
                                          ? 'Tahsilat işlendi; kalan tutar Toros carisine yazıldı.'
                                          : 'Karma tahsilat işlendi.',
                                    );
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    AppSnackBar.showError(
                                      this.context,
                                      'Tahsilat işlenemedi: ${DioErrorHandler.getErrorMessage(e)}',
                                    );
                                  }
                                } finally {
                                  if (ctx.mounted) {
                                    setModalState(() => isClosingOrder = false);
                                  }
                                }
                                return;
                              }
                              if ((amount == null || amount <= 0) &&
                                  (!closeAfterPayment ||
                                      order.remainingAmount > 0)) {
                                AppSnackBar.showError(
                                  this.context,
                                  'Lütfen 0\'dan büyük geçerli bir tahsilat tutarı giriniz.',
                                );
                                return;
                              }
                              setModalState(() => isClosingOrder = true);
                              try {
                                if (amount != null && amount > 0) {
                                  await ref
                                      .read(torosRepositoryProvider)
                                      .recordWorkOrderPayment(
                                        order.id,
                                        amount: amount,
                                        paymentMethod: selectedPaymentMethod,
                                        targetRegister: selectedTargetRegister,
                                        closeOrder: closeAfterPayment,
                                      );
                                } else if (closeAfterPayment) {
                                  await ref
                                      .read(torosRepositoryProvider)
                                      .updateWorkOrderStatus(
                                        order.id,
                                        status: 'CLOSED',
                                      );
                                }
                                ref.invalidate(
                                  workOrderDetailProvider(order.id),
                                );
                                ref.invalidate(serviceCustomersProvider);
                                ref.invalidate(torosMetricsProvider);
                                ref.invalidate(dailyLedgerSalesProvider);
                                ref.invalidate(executiveDashboardProvider);
                                ref.invalidate(executiveAlertsProvider);
                                ref.read(workOrdersProvider.notifier).refresh();
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  AppSnackBar.showSuccess(
                                    this.context,
                                    isOnAccount
                                        ? 'Tutar Toros Servis carisine işlendi ve kaydedildi.'
                                        : (isOnparKasa
                                            ? 'Tahsilat OnPar Kasasına işlendi; satış defteri ve ters virman güncellendi.'
                                            : 'Toros servis tahsilatı Toros Kasasına işlendi.'),
                                  );
                                }
                              } catch (e) {
                                if (mounted) {
                                  AppSnackBar.showError(
                                    this.context,
                                    'Tahsilat işlenemedi: ${DioErrorHandler.getErrorMessage(e)}',
                                  );
                                }
                              } finally {
                                if (ctx.mounted) {
                                  setModalState(() => isClosingOrder = false);
                                }
                              }
                            },
                      icon: isClosingOrder
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_circle_outline_rounded),
                      label: Text(
                        isOnAccount
                            ? 'Açık Hesaba İşle & Kapat'
                            : (isOnparKasa
                                ? 'OnPar Kasasına Tahsilatı Kaydet'
                                : 'Toros Kasasına Tahsilatı Kaydet'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),

                  // 4. OPSİYONEL ÇAPRAZ TAHSİLAT (VİRMAN) — SADECE ONPAR KÖPRÜSÜ VARSA GÖSTERİLİR
                  if (order.hasOnparBridge) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.warningAmber.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                        border: Border.all(
                          color: AppColors.warningAmber.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Çapraz Kasa Tahsilatı (Toros → OnPar Virman)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Bağlı OnPar yedek parça borcunu Toros kasasından tahsil eder ve Intercompany mahsup kaydı atar.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: onparAmountController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: ErpTheme.tabular(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                            ),
                            decoration: InputDecoration(
                              labelText: 'Tahsil Edilecek OnPar Borç Tutarı (₺)',
                              filled: true,
                              fillColor: AppColors.surface(context),
                              prefixIcon: const Icon(Icons.currency_lira),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            height: 44,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.energeticOrange,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: isProcessingVirman
                                  ? null
                                  : () async {
                                      final amount = double.tryParse(
                                        onparAmountController.text.replaceAll(
                                          ',',
                                          '.',
                                        ),
                                      );
                                      if (amount == null || amount <= 0) {
                                        AppSnackBar.showError(
                                          this.context,
                                          'Lütfen 0\'dan büyük geçerli bir tahsilat tutarı girin.',
                                        );
                                        return;
                                      }
                                      setModalState(
                                        () => isProcessingVirman = true,
                                      );
                                      try {
                                        final virmanMethod =
                                            selectedPaymentMethod == 'Açık Hesap'
                                                ? 'Nakit'
                                                : selectedPaymentMethod;
                                        final result = await ref
                                            .read(torosRepositoryProvider)
                                            .collectCrossCompanyPayment(
                                              customerId: order
                                                  .effectiveOnparCustomerId!,
                                              amount: amount,
                                              paymentMethod: virmanMethod,
                                              workOrderId: order.id,
                                              description:
                                                  'İş Emri #${order.orderNumber} ekranından OnPar cari borç virmanlı tahsilatı',
                                            );
                                        ref.invalidate(
                                          workOrderDetailProvider(order.id),
                                        );
                                        ref.invalidate(customerProvider);
                                        ref.invalidate(executiveDashboardProvider);
                                        ref.invalidate(executiveAlertsProvider);
                                        ref
                                            .read(workOrdersProvider.notifier)
                                            .refresh();

                                        if (ctx.mounted) Navigator.pop(ctx);
                                        if (mounted) {
                                          final newOnpar =
                                              (result['new_onpar_balance']
                                                      as num?)
                                                  ?.toDouble() ??
                                              0.0;
                                          AppSnackBar.showSuccess(
                                            this.context,
                                            'Çapraz tahsilat (Virman) başarılı! Kalan OnPar Borcu: ${_currencyFormat.format(newOnpar)}',
                                          );
                                        }
                                      } catch (e) {
                                        if (mounted) {
                                          AppSnackBar.showError(
                                            this.context,
                                            'Virman tahsilatı başarısız: ${DioErrorHandler.getErrorMessage(e)}',
                                          );
                                        }
                                      } finally {
                                        if (ctx.mounted) {
                                          setModalState(
                                            () => isProcessingVirman = false,
                                          );
                                        }
                                      }
                                    },
                              icon: isProcessingVirman
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.swap_horiz_rounded),
                              label: const Text(
                                'OnPar Borcunu Toros Kasasından Tahsil Et',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final orderAsync = ref.watch(workOrderDetailProvider(widget.workOrderId));

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('İş Emri Detay & Yönetim'),
        actions: [
          // GÖREV 2: Sağ Üst Köşe 'Yazdır' (Print) İkonu -> ErpPdfHelper.previewTorosWorkOrderPdf(workOrderId)
          IconButton(
            icon: _isGeneratingPdf
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.energeticOrange,
                    ),
                  )
                : const Icon(
                    Icons.print_rounded,
                    color: AppColors.energeticOrange,
                  ),
            tooltip: 'Servis Formu Yazdır (PDF)',
            onPressed: _isGeneratingPdf
                ? null
                : () => _handlePrintPdf(widget.workOrderId),
          ),
          orderAsync.maybeWhen(
            data: (order) => PopupMenuButton<String>(
              icon: const Icon(Icons.share_rounded, color: AppColors.corporateNavy),
              tooltip: 'WhatsApp',
              onSelected: (v) {
                if (v == 'quote') {
                  _sendWhatsAppTemplate(order, ready: false);
                } else if (v == 'ready') {
                  _sendWhatsAppTemplate(order, ready: true);
                } else {
                  _handleShareWhatsApp(order);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'quote', child: Text('Fiyat Teklifi Gönder')),
                PopupMenuItem(value: 'ready', child: Text('Aracınız Hazır')),
                PopupMenuItem(value: 'form', child: Text('Servis Formu Özeti Paylaş')),
              ],
            ),
            orElse: () => const SizedBox.shrink(),
          ),
          orderAsync.maybeWhen(
            data: (order) {
              final isAdmin = ref.watch(authStateProvider)?.isAdmin ?? false;
              return PopupMenuButton<String>(
                tooltip: 'Düzenle / Sil',
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (v) async {
                  if (v == 'edit') {
                    await WorkOrderEditActions.edit(
                      context,
                      ref,
                      order,
                      isAdmin: isAdmin,
                    );
                  } else if (v == 'delete') {
                    final deleted = await WorkOrderEditActions.delete(
                      context,
                      ref,
                      order,
                    );
                    if (deleted && context.mounted) {
                      Navigator.of(context).maybePop();
                    }
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'edit',
                    enabled: order.status != 'CANCELLED' &&
                        (order.status != 'CLOSED' || isAdmin),
                    child: const ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined, size: 18),
                      title: Text('Kaydı Düzenle'),
                    ),
                  ),
                  if (isAdmin)
                    const PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: AppColors.dangerRed,
                        ),
                        title: Text(
                          'İş Emrini Sil',
                          style: TextStyle(color: AppColors.dangerRed),
                        ),
                      ),
                    ),
                ],
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Yenile',
            onPressed: () =>
                ref.invalidate(workOrderDetailProvider(widget.workOrderId)),
          ),
        ],
      ),
      body: orderAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.corporateNavy),
        ),
        error: (err, _) => StateFeedbackWidget.error(
          error: err,
          onRetry: () =>
              ref.invalidate(workOrderDetailProvider(widget.workOrderId)),
        ),
        data: (order) {
          final isClosed = order.status == 'CLOSED';
          final isAwaitingPayment = order.status == 'AWAITING_PAYMENT';
          final statusColor = _getStatusColor(order.status);
          final currentStepIndex = _getStepIndex(order.status);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. ARAÇ VE MÜŞTERİ ÖZET KARTI
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                        border: Border.all(color: AppColors.border(context)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              ErpPlateBadge(
                                plate: order.vehiclePlate ??
                                    order.plateNumber ??
                                    'PLAKASIZ',
                              ),
                              ErpStatusBadge(
                                label: order.statusTitleTr,
                                color: statusColor,
                              ),
                            ],
                          ),
                          Divider(height: 22, color: AppColors.border(context)),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                InkWell(
                                  onTap: order.vehicleId > 0
                                      ? () => Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  TorosVehicleDetailPage(
                                                vehicleId: order.vehicleId,
                                              ),
                                            ),
                                          )
                                      : null,
                                  child: Text(
                                    'Araç: ${order.vehicleInfo ?? "-"} ${order.vehicleId > 0 ? "↗" : ""}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: AppColors.corporateNavy,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                InkWell(
                                  onTap: order.serviceCustomerId != null
                                      ? () => Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  TorosCustomerDetailPage(
                                                serviceCustomerId:
                                                    order.serviceCustomerId!,
                                              ),
                                            ),
                                          )
                                      : null,
                                  child: Text(
                                    'Müşteri: ${order.customerName ?? "Misafir"} (${order.customerPhone ?? "-"}) ${order.isGuestCustomer ? "[Misafir]" : (order.serviceCustomerId != null ? "↗" : "")}',
                                    style: TextStyle(
                                      color: order.serviceCustomerId != null
                                          ? AppColors.accentBlue
                                          : Colors.grey,
                                      fontSize: 12,
                                      fontWeight:
                                          order.serviceCustomerId != null
                                              ? FontWeight.w600
                                              : FontWeight.normal,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'No: ${order.orderNumber}',
                                style: ErpTheme.tabular(
                                  color: AppColors.textTertiary(context),
                                  fontSize: 11.5,
                                ),
                              ),
                              if (order.mileageIn != null)
                                Text(
                                  '${NumberFormat.decimalPattern("tr_TR").format(order.mileageIn)} KM',
                                  style: ErpTheme.tabular(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                    color: AppColors.textPrimary(context),
                                  ),
                                ),
                              Text(
                                order.paymentStatusTitleTr,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: order.paymentStatus == 'PAID'
                                      ? AppColors.successGreen
                                      : AppColors.energeticOrange,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (order.isUrgent)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.red.shade50,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.red.shade400),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.priority_high_rounded,
                                    size: 13,
                                    color: Colors.red,
                                  ),
                                  SizedBox(width: 2),
                                  Text(
                                    'ACİL ÖNCELİK',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.red,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          _infoPill(Icons.build_outlined, order.serviceTypeTitleTr),
                          if (order.fuelLevel != null)
                            _infoPill(Icons.local_gas_station_outlined,
                                'Yakıt: ${order.fuelLevelTitleTr}'),
                          if (order.mechanicName != null)
                            _infoPill(Icons.engineering_outlined,
                                'Usta: ${order.mechanicName}'),
                          if (order.deliveredBy != null &&
                              order.deliveredBy!.isNotEmpty)
                            _infoPill(Icons.person_pin_outlined,
                                'Teslim Eden: ${order.deliveredBy}'),
                          if (order.estimatedDeliveryDate != null)
                            _infoPill(
                              Icons.event_available_outlined,
                              'Tahmini: ${DateFormat("dd.MM HH:mm").format(order.estimatedDeliveryDate!.toLocal())}',
                            ),
                        ],
                      ),
                      if (order.intakeNotes != null &&
                          order.intakeNotes!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Kabul / Emanet: ${order.intakeNotes}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.blue.shade900,
                            ),
                          ),
                        ),
                      ],
                      if ((order.complaints ?? order.complaint)?.isNotEmpty ==
                          true) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Müşteri Şikayeti: ${order.complaints ?? order.complaint}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textDark,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 2. İŞ EMRİ YAŞAM DÖNGÜSÜ STEPPER & DROPDOWN
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'İş Emri Durumu (Yaşam Döngüsü)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: AppColors.corporateNavy,
                            ),
                          ),
                          if (_isUpdatingStatus)
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Görsel Stepper (İlerleme Çubuğu)
                      Row(
                        children: List.generate(_lifecycleSteps.length, (idx) {
                          final step = _lifecycleSteps[idx];
                          final isCompleted = idx <= currentStepIndex;
                          final isCurrent = idx == currentStepIndex;
                          return Expanded(
                            child: InkWell(
                              onTap: _isUpdatingStatus
                                  ? null
                                  : () => _handleChangeStatus(
                                        order,
                                        step['key']!,
                                      ),
                              child: Column(
                                children: [
                                  Container(
                                    height: 6,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isCompleted
                                          ? statusColor
                                          : Colors.grey.shade300,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    step['short']!,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: isCurrent
                                          ? FontWeight.w900
                                          : FontWeight.w500,
                                      color: isCurrent
                                          ? statusColor
                                          : (isCompleted
                                                ? AppColors.textDark
                                                : Colors.grey),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 12),

                      // Şık Durum Dropdown Seçici
                      DropdownButtonFormField<String>(
                        key: ValueKey('wo-status-${order.status}-$_statusFieldEpoch'),
                        initialValue: _lifecycleSteps.any(
                          (s) => s['key'] == order.status,
                        )
                            ? order.status
                            : 'CREATED',
                        decoration: InputDecoration(
                          labelText: 'Durumu Güncelle',
                          prefixIcon: Icon(
                            Icons.published_with_changes_rounded,
                            color: statusColor,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          isDense: true,
                        ),
                        items: _lifecycleSteps
                            .map(
                              (s) => DropdownMenuItem<String>(
                                value: s['key'],
                                child: Text(
                                  s['label']!,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: _isUpdatingStatus
                            ? null
                            : (newVal) {
                                if (newVal != null) {
                                  _handleChangeStatus(order, newVal)
                                      .whenComplete(() {
                                    if (mounted) {
                                      setState(() => _statusFieldEpoch++);
                                    }
                                  });
                                }
                              },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 3. GÖREV 1: 'YEDEK PARÇA EKLE' VE 'İŞÇİLİK EKLE' BUTONLARI
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Kullanılan Parça & İşçilik Kalemleri',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppColors.corporateNavy,
                      ),
                    ),
                    if (!isClosed)
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.corporateNavy,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => _showAddPartModal(order),
                            icon: const Icon(
                              Icons.add_shopping_cart,
                              size: 16,
                              color: AppColors.energeticOrange,
                            ),
                            label: const Text(
                              'Yedek Parça Ekle',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.energeticOrange,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => _showAddLaborModal(order),
                            icon: const Icon(Icons.handyman, size: 16),
                            label: const Text(
                              'İşçilik Ekle',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 10),

                // 4. KALEMLER LİSTESİ (ListView)
                if (order.items.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Center(
                      child: Text(
                        'Henüz yedek parça veya işçilik kalemi eklenmedi.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  )
                else
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: order.items.length,
                    itemBuilder: (context, index) {
                      final item = order.items[index];
                      final isPart = item.itemType == 'PART';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        elevation: 0.5,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListTile(
                          leading: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: isPart
                                  ? Colors.blue.withValues(alpha: 0.1)
                                  : Colors.orange.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              isPart
                                  ? Icons.inventory_2_outlined
                                  : Icons.engineering_outlined,
                              color: isPart ? Colors.blue : Colors.orange,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            item.description,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            '${item.quantity} ${isPart ? "Adet" : "Saat"} x ${_currencyFormat.format(item.unitPrice)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _currencyFormat.format(item.totalPrice),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              if (!isClosed || _isManager)
                                IconButton(
                                  tooltip: 'Fiyat / Adet / İndirim Düzenle',
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 19,
                                  ),
                                  onPressed: () => _showEditItemDialog(order, item),
                                ),
                              if (!isClosed)
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.red,
                                    size: 20,
                                  ),
                                  onPressed: () async {
                                    final confirm = await showDialog<bool>(
                                      context: context,
                                      builder: (dCtx) => AlertDialog(
                                        title: const Text(
                                          'Kalemi Sil',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        content: Text(
                                          '"${item.description}" kalemi iş emrinden silinecektir${isPart ? " ve kullanılan parça OnPar stoğuna iade edilecektir" : ""}. Onaylıyor musunuz?',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(dCtx, false),
                                            child: const Text('Vazgeç'),
                                          ),
                                          ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  AppColors.dangerRed,
                                              foregroundColor: Colors.white,
                                            ),
                                            onPressed: () =>
                                                Navigator.pop(dCtx, true),
                                            child: const Text('Sil'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirm != true) return;
                                    if (_itemMutationBusy) return;
                                    _itemMutationBusy = true;
                                    try {
                                      await ref
                                          .read(torosRepositoryProvider)
                                          .removeWorkOrderItem(
                                            order.id,
                                            item.id,
                                          );
                                      ref.invalidate(
                                        workOrderDetailProvider(order.id),
                                      );
                                      ref
                                          .read(workOrdersProvider.notifier)
                                          .refresh();
                                      if (mounted) {
                                        AppSnackBar.showSuccess(
                                          this.context,
                                          'Kalem silindi ve stok senkronize edildi.',
                                        );
                                      }
                                    } catch (e) {
                                      if (mounted) {
                                        AppSnackBar.showError(
                                          this.context,
                                          'Silinemedi: ${DioErrorHandler.getErrorMessage(e)}',
                                        );
                                      }
                                    } finally {
                                      _itemMutationBusy = false;
                                    }
                                  },
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 16),

                // 5. ALT TOPLAMLAR VE FORMATLI (₺) GENEL TOPLAM KARTI
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Yedek Parça Toplamı:',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                          Text(
                            _currencyFormat.format(order.totalPartsAmount),
                            style: ErpTheme.tabular(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'İşçilik Toplamı:',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                          Text(
                            _currencyFormat.format(order.totalLaborAmount),
                            style: ErpTheme.tabular(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                        ],
                      ),
                      if (order.discountAmount < 0) ...[
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Ek Ücret / Yuvarlama:',
                              style: TextStyle(color: AppColors.successGreen),
                            ),
                            Text(
                              '+${_currencyFormat.format(-order.discountAmount)}',
                              style: ErpTheme.tabular(
                                color: AppColors.successGreen,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (order.discountAmount > 0) ...[
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'İskonto:',
                              style: TextStyle(color: AppColors.dangerRed),
                            ),
                            Text(
                              '-${_currencyFormat.format(order.discountAmount)}',
                              style: ErpTheme.tabular(
                                color: AppColors.dangerRed,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                      Divider(height: 20, color: AppColors.border(context)),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'GENEL TOPLAM:',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          Text(
                            _currencyFormat.format(order.totalCost),
                            style: ErpTheme.tabular(
                              fontWeight: FontWeight.w800,
                              fontSize: 20,
                              color: AppColors.energeticOrange,
                            ),
                          ),
                        ],
                      ),
                      if (order.status != 'CANCELLED' &&
                          (!isClosed || _isManager)) ...[
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton.icon(
                            onPressed: () => _showPricingDialog(order),
                            icon: const Icon(Icons.percent_rounded, size: 18),
                            label: Text(
                              isClosed
                                  ? 'Tutar / İskonto Düzelt (Patron)'
                                  : 'Genel İndirim / Son Tutar',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                if (isAwaitingPayment || !isClosed) ...[
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isAwaitingPayment
                            ? AppColors.energeticOrange
                            : AppColors.successGreen,
                        foregroundColor: Colors.white,
                        elevation: 0,
                      ),
                      onPressed: () => _showCheckoutVirmanModal(order),
                      icon: const Icon(
                        Icons.account_balance_wallet_outlined,
                        size: 18,
                      ),
                      label: Text(
                        order.hasOnparBridge
                            ? 'TAHSİLAT YAP (Toros & OnPar Çift Kasa)'
                            : 'TAHSİLAT YAP (Toros Servis Kasası)',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: _isGeneratingPdf
                        ? null
                        : () => _handlePrintPdf(order.id),
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: const Text(
                      'TOROS TAMİRHANE SERVİS FORMU (PDF YAZDIR)',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 30),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ===========================================================================
  // ESNEK FİYATLANDIRMA: KALEM DÜZENLEME & 3 MODLU GENEL İNDİRİM
  // ===========================================================================

  bool get _isManager => ref.read(authStateProvider)?.isManagerOrOwner ?? false;

  void _refreshOrder(int id) {
    ref.invalidate(workOrderDetailProvider(id));
    ref.invalidate(serviceCustomersProvider);
    ref.invalidate(torosMetricsProvider);
    ref.invalidate(dailyLedgerSalesProvider);
    ref.read(workOrdersProvider.notifier).refresh();
  }

  /// Sunucunun 409 "Zararına Satış Uyarısı"nı Patron onayına çevirir.
  Future<bool> _confirmBelowCost(String message) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        icon: const Icon(Icons.trending_down_rounded, color: AppColors.dangerRed, size: 34),
        title: const Text(
          'Zararına Satış Uyarısı',
          style: TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w800),
        ),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.dangerRed),
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Patron Onayıyla Devam Et'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _runWithBelowCostGuard(Future<void> Function(bool allow) action) async {
    try {
      await action(false);
    } catch (e) {
      final msg = DioErrorHandler.getErrorMessage(e);
      final is409 = e is DioException && e.response?.statusCode == 409;
      if (is409 && _isManager && mounted && await _confirmBelowCost(msg)) {
        await action(true);
        return;
      }
      rethrow;
    }
  }

  void _showEditItemDialog(WorkOrder order, WorkOrderItem item) {
    final qty = TextEditingController(text: item.quantity.toStringAsFixed(item.quantity % 1 == 0 ? 0 : 2));
    final price = TextEditingController(text: item.unitPrice.toStringAsFixed(2));
    final discVal = TextEditingController();
    DiscountMode lineMode = DiscountMode.percent;
    bool saving = false;
    showDialog<void>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setD) {
          final q = double.tryParse(qty.text.replaceAll(',', '.')) ?? 0;
          final u = double.tryParse(price.text.replaceAll(',', '.')) ?? 0;
          final dv = double.tryParse(discVal.text.replaceAll(',', '.'));
          LineTotal? lt;
          String? err;
          try {
            lt = computeLineTotal(u, q, dv == null ? null : lineMode, dv);
          } catch (e) {
            err = e.toString().replaceFirst('Invalid argument(s): ', '');
          }
          final cost = (item.unitCost ?? 0) * q;
          final below = lt != null && isBelowCost(lt.net, cost);
          return AlertDialog(
            title: Text('Kalemi Düzenle • ${item.description}', overflow: TextOverflow.ellipsis),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: qty,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: item.itemType == 'PART' ? 'Adet' : 'Saat / Adet',
                          isDense: true,
                        ),
                        onChanged: (_) => setD(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: price,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Birim Fiyat (₺)', isDense: true),
                        onChanged: (_) => setD(() {}),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    SegmentedButton<DiscountMode>(
                      segments: const [
                        ButtonSegment(value: DiscountMode.percent, label: Text('%')),
                        ButtonSegment(value: DiscountMode.amount, label: Text('₺')),
                      ],
                      selected: {lineMode},
                      onSelectionChanged: (s) => setD(() => lineMode = s.first),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: discVal,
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
                      'Brüt ${_currencyFormat.format(lt.gross)}  •  İndirim ${_currencyFormat.format(lt.discount)}  •  Net ${_currencyFormat.format(lt.net)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  if (below)
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.dangerRed.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Zararına Satış Uyarısı: net tutar alış maliyetinin (${_currencyFormat.format(cost)}) altında.',
                        style: const TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w700),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    'Yalnız bu iş emri için geçerlidir; katalog fiyatı değişmez.',
                    style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary(context)),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Vazgeç')),
              FilledButton(
                onPressed: saving || err != null || q <= 0
                    ? null
                    : () async {
                        setD(() => saving = true);
                        try {
                          await _runWithBelowCostGuard((allow) async {
                            await ref.read(torosRepositoryProvider).updateWorkOrderItem(
                                  order.id,
                                  item.id,
                                  quantity: q != item.quantity ? q : null,
                                  unitPrice: u,
                                  discountMode: dv != null && dv > 0 ? lineMode.apiValue : null,
                                  discountValue: dv != null && dv > 0 ? dv : null,
                                  allowBelowCost: allow,
                                );
                          });
                          _refreshOrder(order.id);
                          ref.invalidate(sparePartsProvider);
                          if (dCtx.mounted) Navigator.pop(dCtx);
                          if (mounted) AppSnackBar.showSuccess(context, 'Kalem güncellendi.');
                        } catch (e) {
                          if (mounted) {
                            AppSnackBar.showError(context, 'Güncellenemedi: ${DioErrorHandler.getErrorMessage(e)}');
                          }
                        } finally {
                          if (dCtx.mounted) setD(() => saving = false);
                        }
                      },
                child: Text(saving ? 'Kaydediliyor…' : 'Kaydet'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 3 modlu genel indirim: % / ₺ / Anlaşılan Son Tutar (yukarı = ek ücret/yuvarlama).
  void _showPricingDialog(WorkOrder order) {
    final valueCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    DiscountMode mode = DiscountMode.finalTotal;
    bool saving = false;
    final subtotal = order.effectiveSubtotal;
    final cost = order.partsCostAmount ?? 0;
    final isClosedOrder = order.status == 'CLOSED';
    showDialog<void>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setD) {
          final v = double.tryParse(valueCtrl.text.replaceAll(',', '.'));
          double? disc;
          String? err;
          if (v != null) {
            try {
              disc = computeDiscount(subtotal, mode, v);
            } catch (e) {
              err = e.toString().replaceFirst('Invalid argument(s): ', '');
            }
          }
          final newTotal = disc == null ? null : round2(subtotal - disc);
          final below = newTotal != null && isBelowCost(newTotal, cost);
          final delta = newTotal == null ? null : round2(newTotal - order.grandTotal);
          return AlertDialog(
            title: const Text('Genel İndirim / Son Tutar'),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Ara Toplam: ${_currencyFormat.format(subtotal)}  •  Mevcut: ${_currencyFormat.format(order.grandTotal)}'),
                  const SizedBox(height: 12),
                  SegmentedButton<DiscountMode>(
                    segments: const [
                      ButtonSegment(value: DiscountMode.percent, label: Text('A) Yüzde %')),
                      ButtonSegment(value: DiscountMode.amount, label: Text('B) Tutar ₺')),
                      ButtonSegment(value: DiscountMode.finalTotal, label: Text('C) Son Tutar')),
                    ],
                    selected: {mode},
                    onSelectionChanged: (s) => setD(() => mode = s.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: valueCtrl,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: mode == DiscountMode.percent
                          ? 'İndirim Oranı (%)'
                          : mode == DiscountMode.amount
                              ? 'İndirim Tutarı (₺)'
                              : 'Anlaşılan Son Tutar (₺)',
                      isDense: true,
                    ),
                    onChanged: (_) => setD(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: InputDecoration(
                      labelText: isClosedOrder ? 'Düzeltme Notu (zorunlu)' : 'Not (opsiyonel)',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (err != null)
                    Text(err, style: const TextStyle(color: AppColors.dangerRed))
                  else if (disc != null && newTotal != null) ...[
                    Text(
                      disc >= 0
                          ? 'İskonto: -${_currencyFormat.format(disc)}'
                          : 'Ek Ücret / Yuvarlama: +${_currencyFormat.format(-disc)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: disc >= 0 ? AppColors.dangerRed : AppColors.successGreen,
                      ),
                    ),
                    Text(
                      'Yeni Genel Toplam: ${_currencyFormat.format(newTotal)}',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                    ),
                    if (order.paidAmount > 0 && delta != null && delta != 0)
                      Text(
                        delta < 0
                            ? 'Tahsil edilenden fazlası iade/cari düzeltmesi olarak işlenir.'
                            : 'Fark kalan bakiyeye eklenir.',
                        style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary(context)),
                      ),
                  ],
                  if (below)
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.dangerRed.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Zararına Satış Uyarısı: yeni toplam parça maliyetinin (${_currencyFormat.format(cost)}) altında.',
                        style: const TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Vazgeç')),
              FilledButton(
                onPressed: saving || v == null || err != null
                    ? null
                    : () async {
                        if (isClosedOrder && noteCtrl.text.trim().length < 3) {
                          AppSnackBar.showWarning(context, 'Teslim edilmiş kayıtta düzeltme notu zorunludur.');
                          return;
                        }
                        setD(() => saving = true);
                        try {
                          await _runWithBelowCostGuard((allow) async {
                            await ref.read(torosRepositoryProvider).updateWorkOrderPricing(
                                  order.id,
                                  mode: mode.apiValue,
                                  value: v,
                                  note: noteCtrl.text,
                                  allowBelowCost: allow,
                                );
                          });
                          _refreshOrder(order.id);
                          if (dCtx.mounted) Navigator.pop(dCtx);
                          if (mounted) AppSnackBar.showSuccess(context, 'Fiyatlandırma güncellendi.');
                        } catch (e) {
                          if (mounted) {
                            AppSnackBar.showError(context, 'Güncellenemedi: ${DioErrorHandler.getErrorMessage(e)}');
                          }
                        } finally {
                          if (dCtx.mounted) setD(() => saving = false);
                        }
                      },
                child: Text(saving ? 'Kaydediliyor…' : 'Uygula'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// WhatsApp wa.me şablonları: Fiyat Teklifi / Aracınız Hazır.
  Future<void> _sendWhatsAppTemplate(WorkOrder order, {required bool ready}) async {
    final phone = normalizeWhatsAppPhone(order.customerPhone ?? order.guestCustomerPhone ?? order.deliveredByPhone);
    final plate = order.vehiclePlate ?? order.plateNumber ?? '';
    final ops = order.items
        .map((i) => '• ${i.description} x${i.quantity % 1 == 0 ? i.quantity.toStringAsFixed(0) : i.quantity} = ${_currencyFormat.format(i.totalPrice)}')
        .join('\n');
    final net = ready ? order.remainingAmount : order.grandTotal;
    final text = ready
        ? 'Sayın ${order.customerName ?? order.guestCustomerName ?? 'Müşterimiz'},\n'
            '$plate plakalı aracınızın işlemleri tamamlanmıştır, teslim almaya hazırdır.\n\n'
            '*Yapılan İşlemler:*\n$ops\n\n'
            '*Ödenecek Net Tutar: ${_currencyFormat.format(net)}*\n'
            '${order.nextServiceKm != null ? 'Sonraki bakım: ${order.nextServiceKm} KM\n' : ''}'
            'Toros Tamirhane'
        : 'Sayın ${order.customerName ?? order.guestCustomerName ?? 'Müşterimiz'},\n'
            '$plate plakalı aracınız için fiyat teklifimiz (İş Emri #${order.orderNumber}):\n\n'
            '$ops\n\n'
            '${order.discountAmount > 0 ? 'İskonto: -${_currencyFormat.format(order.discountAmount)}\n' : ''}'
            '*Toplam: ${_currencyFormat.format(net)}*\n'
            'Onayınızı bekliyoruz. Toros Tamirhane';
    final uri = Uri.parse('https://wa.me/${phone ?? ''}?text=${Uri.encodeComponent(text)}');
    if (phone == null && mounted) {
      AppSnackBar.showWarning(context, 'Müşteri telefonu yok; WhatsApp numara seçimiyle açılıyor.');
    }
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) {
      AppSnackBar.showError(context, 'WhatsApp açılamadı.');
    }
  }

  Widget _infoPill(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.backgroundLight,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppColors.corporateNavy),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textDark,
            ),
          ),
        ],
      ),
    );
  }
}
