import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/services/erp_pdf_fonts.dart';
import 'package:printing/printing.dart';

import '../models/sale_record_model.dart';
import '../providers/spare_part_provider.dart';
import '../providers/auth_provider.dart';
import 'receipt_detail_page.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/csv_export_service.dart';
import '../../../core/utils/erp_discount.dart';
import '../repositories/erp_admin_repository.dart';
import '../providers/customer_provider.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/plate_utils.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_date_picker.dart';
import '../../../core/widgets/erp_pdf_preview_page.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../../core/network/dio_error_handler.dart';

class LedgerDateNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => DateTime.now();
  void setDate(DateTime date) => state = date;
}

final ledgerDateProvider = NotifierProvider<LedgerDateNotifier, DateTime>(() {
  return LedgerDateNotifier();
});

/// Satış defteri plaka filtresi (normalize: `34ABC123`; boş = filtre yok).
class LedgerPlateFilterNotifier extends Notifier<String> {
  @override
  String build() => '';
  void setPlate(String plate) => state = PlateUtils.normalize(plate);
}

final ledgerPlateFilterProvider =
    NotifierProvider<LedgerPlateFilterNotifier, String>(
      LedgerPlateFilterNotifier.new,
    );

final dailyLedgerSalesProvider = FutureProvider.autoDispose<List<SaleRecord>>((
  ref,
) async {
  final selectedDate = ref.watch(ledgerDateProvider);
  final plate = ref.watch(ledgerPlateFilterProvider);
  final role = ref.watch(userRoleProvider).value;
  final isAdmin = isManagerOrOwner(role);

  // Plaka filtresi sunucu tarafında (GET /api/sales/history?plate=) yapılır.
  // Yönetici için tüm tarihler (araç geçmişi), çalışan için yine yalnız seçili gün.
  final allSales = await ref.watch(salesHistoryProvider(plate).future);

  if (plate.isNotEmpty && isAdmin) {
    final list = allSales.where((s) => s.createdAt != null).toList()
      ..sort((a, b) => b.createdAt!.compareTo(a.createdAt!));
    return list;
  }

  final startOfDay = DateTime(
    selectedDate.year,
    selectedDate.month,
    selectedDate.day,
  );
  final endOfDay = startOfDay.add(const Duration(days: 1));

  final filteredSales = allSales.where((sale) {
    if (sale.createdAt == null) return false;
    final localDate = sale.createdAt!.toLocal();
    return localDate.isAfter(
          startOfDay.subtract(const Duration(milliseconds: 1)),
        ) &&
        localDate.isBefore(endOfDay);
  }).toList();

  filteredSales.sort((a, b) => b.createdAt!.compareTo(a.createdAt!));
  return filteredSales;
});

class SalesLedgerPage extends ConsumerStatefulWidget {
  const SalesLedgerPage({super.key});

  @override
  ConsumerState<SalesLedgerPage> createState() => _SalesLedgerPageState();
}

class _SalesLedgerPageState extends ConsumerState<SalesLedgerPage> {
  bool _isGeneratingPdf = false;
  final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
  late final TextEditingController _plateFilterCtrl = TextEditingController(
    text: PlateUtils.display(ref.read(ledgerPlateFilterProvider)),
  );
  Timer? _plateDebounce;

  @override
  void initState() {
    super.initState();
    // Liste ana sayfadan hazırsa defter açılırken BİR kez tazelenir (başka kasada yapılan satış görünsün).
    // Hazır değilse ilk izleme zaten tek isteği atar.
    final source = salesHistoryProvider(ref.read(ledgerPlateFilterProvider));
    if (ref.exists(source) && !ref.read(source).isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.invalidate(source);
      });
    }
  }

  @override
  void dispose() {
    _plateDebounce?.cancel();
    _plateFilterCtrl.dispose();
    super.dispose();
  }

  void _onPlateFilterChanged(String value) {
    _plateDebounce?.cancel();
    _plateDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) {
        ref.read(ledgerPlateFilterProvider.notifier).setPlate(value);
      }
    });
  }

  Widget _buildPlateFilterField(BuildContext context, bool isAdmin) {
    final active = ref.watch(ledgerPlateFilterProvider).isNotEmpty;
    return SizedBox(
      width: 230,
      child: TextField(
        controller: _plateFilterCtrl,
        inputFormatters: const [PlateTextInputFormatter()],
        textCapitalization: TextCapitalization.characters,
        onChanged: _onPlateFilterChanged,
        onSubmitted: (v) {
          _plateDebounce?.cancel();
          ref.read(ledgerPlateFilterProvider.notifier).setPlate(v);
        },
        style: ErpTheme.tabular(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          fontFamily: 'Consolas',
          color: AppColors.textPrimary(context),
        ),
        decoration: InputDecoration(
          isDense: true,
          labelText: isAdmin ? 'Plakaya göre (tüm tarihler)' : 'Plakaya göre',
          hintText: '34 ABC 123',
          prefixIcon: const Icon(Icons.directions_car_outlined, size: 18),
          suffixIcon: active
              ? IconButton(
                  tooltip: 'Plaka filtresini temizle',
                  icon: const Icon(Icons.clear_rounded, size: 16),
                  onPressed: () {
                    _plateDebounce?.cancel();
                    _plateFilterCtrl.clear();
                    ref.read(ledgerPlateFilterProvider.notifier).setPlate('');
                  },
                )
              : null,
        ),
      ),
    );
  }

  void _selectDateCupertino(BuildContext context, WidgetRef ref, bool isAdmin) {
    if (!isAdmin) {
      AppSnackBar.showWarning(
        context,
        'Çalışan yetkisiyle sadece bugünün kayıtlarını görüntüleyebilirsiniz.',
      );
      return;
    }

    final currentDate = ref.read(ledgerDateProvider);
    final now = DateTime.now();

    final cleanCurrent = DateTime(
      currentDate.year,
      currentDate.month,
      currentDate.day,
    );
    final cleanMax = DateTime(now.year, now.month, now.day);
    final cleanMin = DateTime(2020, 1, 1);

    final DateTime selectedTmpDate = cleanCurrent.isAfter(cleanMax)
        ? cleanMax
        : cleanCurrent;

    // Tüm platformlarda aynı Türkçe, Apple tarzı takvim (ErpDatePicker).
    ErpDatePicker.pickDate(
      context,
      title: 'Satış Defteri Günü',
      initialDate: selectedTmpDate,
      firstDate: cleanMin,
      lastDate: cleanMax,
      presets: ErpDatePreset.past(),
    ).then((picked) {
      if (picked != null && mounted) {
        ref.read(ledgerDateProvider.notifier).setDate(picked);
      }
    });
  }

  /// Önceki / sonraki güne hızlı geçiş (yalnız yönetici; bugünden ileri gidilmez).
  void _shiftLedgerDay(WidgetRef ref, int delta) {
    final current = ErpDatePicker.dateOnly(ref.read(ledgerDateProvider));
    final target = current.add(Duration(days: delta));
    final today = ErpDatePicker.dateOnly(DateTime.now());
    if (target.isAfter(today) || target.isBefore(DateTime(2020, 1, 1))) return;
    ref.read(ledgerDateProvider.notifier).setDate(target);
  }

  /// Patron: tamamlanmış satışın tutarını/iskontosunu sonradan düzelt (kasa/cari senkron + audit).
  void _showAdjustSaleModal(SaleRecord sale) {
    final currency = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final totalCtrl = TextEditingController(text: sale.totalPrice.toStringAsFixed(2));
    final noteCtrl = TextEditingController();
    var saving = false;
    showDialog<void>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setD) {
          final nt = double.tryParse(totalCtrl.text.replaceAll(',', '.'));
          final delta = nt == null ? null : round2(nt - sale.totalPrice);
          final cost = (sale.unitBuyPrice ?? 0) * sale.quantity;
          final below = nt != null && isBelowCost(nt, cost);
          return AlertDialog(
            title: Text('Tutar / İskonto Düzelt • ${sale.partName ?? ''}', overflow: TextOverflow.ellipsis),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${sale.quantity} adet • Mevcut tutar ${currency.format(sale.totalPrice)}'
                    '${sale.listUnitPrice != null ? ' • Liste ${currency.format(sale.listUnitPrice! * sale.quantity)}' : ''}',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: totalCtrl,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Yeni Satır Tutarı (₺)', isDense: true),
                    onChanged: (_) => setD(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(labelText: 'Düzeltme Notu (zorunlu)', isDense: true),
                  ),
                  if (delta != null && delta != 0) ...[
                    const SizedBox(height: 10),
                    Text(
                      delta < 0
                          ? 'Müşteriye iade / cari düşümü: ${currency.format(-delta)}'
                          : 'Ek tahsilat / cari borç: ${currency.format(delta)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                  if (below)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Zararına Satış Uyarısı: yeni tutar alış maliyetinin altında.',
                        style: TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w800),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Vazgeç')),
              FilledButton(
                onPressed: saving || nt == null || nt < 0 || delta == 0
                    ? null
                    : () async {
                        if (noteCtrl.text.trim().length < 3) {
                          AppSnackBar.showWarning(dCtx, 'Düzeltme notu zorunludur.');
                          return;
                        }
                        setD(() => saving = true);
                        try {
                          await ref.read(erpAdminRepositoryProvider).adjustSale(
                                int.parse(sale.id!),
                                newTotal: nt,
                                note: noteCtrl.text.trim(),
                              );
                          ref.invalidate(salesHistoryProvider);
                          ref.invalidate(customerProvider);
                          if (dCtx.mounted) Navigator.pop(dCtx);
                          if (mounted) AppSnackBar.showSuccess(context, 'Satış tutarı düzeltildi.');
                        } catch (e) {
                          if (dCtx.mounted) {
                            setD(() => saving = false);
                            AppSnackBar.showError(dCtx, 'Düzeltilemedi: ${DioErrorHandler.getErrorMessage(e)}');
                          }
                        }
                      },
                child: Text(saving ? 'Kaydediliyor…' : 'Düzelt'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _deleteSaleRecord(SaleRecord sale) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text(
          'Satışı İptal Et',
          style: TextStyle(color: AppColors.dangerRed),
        ),
        content: Text(
          'DİKKAT: "${sale.partName}" adlı satışı iptal ederseniz, satılan ${sale.quantity} adet ürün STOĞA GERİ EKLENECEKTİR.\n\nEmin misiniz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              try {
                await ref.read(sparePartsProvider.notifier).deleteSale(sale);
                if (!mounted) return;
                ref.invalidate(salesHistoryProvider);
                AppSnackBar.showSuccess(
                  context,
                  'Satış iptal edildi ve stok iade edildi.',
                );
              } catch (e) {
                if (!mounted) return;
                AppSnackBar.showError(
                  context,
                  'Satış iptal edilemedi: ${DioErrorHandler.getErrorMessage(e)}',
                );
              }
            },
            child: const Text('Evet, İptal Et'),
          ),
        ],
      ),
    );
  }

  void _showEditSaleModal(SaleRecord sale) {
    final qtyCtrl = TextEditingController(text: sale.quantity.toString());
    final priceCtrl = TextEditingController(text: sale.unitPrice.toString());
    final buyerCtrl = TextEditingController(text: sale.buyerName);
    final plateCtrl = TextEditingController(text: sale.vehiclePlate);
    final notesCtrl = TextEditingController(text: sale.notes);

    final paymentOptions = <String>[
      'Nakit',
      'Kredi Kartı',
      'Havale',
      'Havale/EFT',
      if (sale.customerId != null || sale.paymentMethod == 'Açık Hesap')
        'Açık Hesap',
    ];
    if (!paymentOptions.contains(sale.paymentMethod) &&
        sale.paymentMethod.isNotEmpty) {
      paymentOptions.add(sale.paymentMethod);
    }
    String selectedPaymentMethod = paymentOptions.contains(sale.paymentMethod)
        ? sale.paymentMethod
        : 'Nakit';

    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: AppColors.surface(context),
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (BuildContext sheetContext, StateSetter setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20,
                left: 20,
                right: 20,
                top: 18,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Satışı Düzenle',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(sheetContext),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => Navigator.pop(modalCtx),
                        ),
                      ],
                    ),
                    Divider(color: AppColors.border(sheetContext)),
                    const SizedBox(height: 8),
                    Text(
                      sale.partName ?? 'Ürün',
                      style: TextStyle(
                        color: AppColors.textPrimary(sheetContext),
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _buildTextField(
                            qtyCtrl,
                            'Adet',
                            Icons.numbers_rounded,
                            isNumber: true,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildTextField(
                            priceCtrl,
                            'Birim Fiyat (₺)',
                            Icons.payments_outlined,
                            isNumber: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildTextField(
                            buyerCtrl,
                            'Müşteri',
                            Icons.person_outline,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildTextField(
                            plateCtrl,
                            'Plaka',
                            Icons.directions_car_outlined,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildTextField(notesCtrl, 'Notlar', Icons.notes_rounded),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: selectedPaymentMethod,
                      decoration: const InputDecoration(
                        labelText: 'Ödeme Yöntemi',
                        prefixIcon: Icon(Icons.payment_outlined, size: 18),
                      ),
                      items: paymentOptions.map((String method) {
                        return DropdownMenuItem(
                          value: method,
                          child: Text(method),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setSheetState(() => selectedPaymentMethod = val);
                        }
                      },
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton(
                        onPressed: isSaving
                            ? null
                            : () async {
                                final newQty = int.tryParse(
                                  qtyCtrl.text.trim(),
                                );
                                final newPrice = double.tryParse(
                                  priceCtrl.text.replaceAll(',', '.').trim(),
                                );
                                if (newQty == null || newQty <= 0) {
                                  AppSnackBar.showError(
                                    context,
                                    'Adet en az 1 olmalıdır.',
                                  );
                                  return;
                                }
                                if (newPrice == null || newPrice < 0) {
                                  AppSnackBar.showError(
                                    context,
                                    'Geçerli bir birim fiyat giriniz.',
                                  );
                                  return;
                                }
                                setSheetState(() => isSaving = true);
                                try {
                                  final updatedRecord = SaleRecord(
                                    id: sale.id,
                                    partId: sale.partId,
                                    partName: sale.partName,
                                    quantity: newQty,
                                    unitPrice: newPrice,
                                    totalPrice: newQty * newPrice,
                                    buyerName: buyerCtrl.text.trim(),
                                    companyName: sale.companyName,
                                    vehiclePlate: plateCtrl.text.trim(),
                                    vehicleBrandModel: sale.vehicleBrandModel,
                                    notes: notesCtrl.text.trim(),
                                    paymentMethod: selectedPaymentMethod,
                                    customerId: sale.customerId,
                                    createdAt: sale.createdAt,
                                  );

                                  await ref
                                      .read(sparePartsProvider.notifier)
                                      .updateExistingSale(
                                        sale.id!.toString(),
                                        updatedRecord,
                                      );

                                  if (modalCtx.mounted) {
                                    Navigator.pop(modalCtx);
                                  }
                                  if (mounted) {
                                    ref.invalidate(salesHistoryProvider);
                                    AppSnackBar.showSuccess(
                                      context,
                                      'Satış başarıyla güncellendi!',
                                    );
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    AppSnackBar.showError(
                                      context,
                                      'Güncelleme başarısız: ${DioErrorHandler.getErrorMessage(e)}',
                                    );
                                  }
                                } finally {
                                  if (modalCtx.mounted) {
                                    setSheetState(() => isSaving = false);
                                  }
                                }
                              },
                        child: isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('KAYDET'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String label,
    IconData icon, {
    bool isNumber = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: isNumber ? TextInputType.number : TextInputType.text,
      style: TextStyle(
        fontSize: 13.5,
        fontFeatures: isNumber ? ErpTheme.tabularFigures : null,
      ),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 18),
      ),
    );
  }

  Future<void> _handlePdfAction(
    List<SaleRecord> sales,
    DateTime selectedDate,
    double totalRevenue, {
    required bool isShare,
  }) async {
    setState(() => _isGeneratingPdf = true);
    AppSnackBar.showInfo(
      context,
      isShare ? 'Paylaşım hazırlanıyor...' : 'PDF indiriliyor...',
    );

    try {
      final erpFonts = await ErpPdfFonts.load();
      final pdf = erpFonts.newDocument();
      final fontRegular = erpFonts.regular;
      final fontBold = erpFonts.bold;
      final dateName = DateFormat('dd MMMM yyyy', 'tr_TR').format(selectedDate);

      final tableData = <List<String>>[
        [
          'Saat',
          'Ürün / Marka',
          'Adet',
          'Birim (₺)',
          'Toplam (₺)',
          'Müşteri / Plaka',
        ],
      ];

      for (final sale in sales) {
        final localDate = sale.createdAt?.toLocal();
        final timeString = localDate != null
            ? DateFormat('HH:mm').format(localDate)
            : '-';
        final product = sale.isTorosVirman
            ? '[TOROS VİRMAN${sale.workOrderNumber != null ? ' #${sale.workOrderNumber}' : ''}] ${sale.partName ?? 'Bilinmeyen Ürün'}'
            : (sale.partName ?? 'Bilinmeyen Ürün');
        final customerInfo = [
          sale.buyerName ?? '',
          sale.vehiclePlate ?? '',
        ].where((e) => e.isNotEmpty).join(' - ');

        tableData.add([
          timeString,
          product,
          sale.quantity.toString(),
          currencyFormat.format(sale.unitPrice),
          currencyFormat.format(sale.totalPrice),
          customerInfo.isEmpty
              ? (sale.isTorosVirman ? 'Toros İç Virman' : 'Peşin')
              : customerInfo,
        ]);
      }

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(30),
          header: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'ON-PAR OTOMOTİV',
                          style: pw.TextStyle(
                            font: fontBold,
                            fontSize: 22,
                            color: PdfColors.blueGrey900,
                          ),
                        ),
                        pw.Text(
                          'Günlük Satış Defteri Raporu',
                          style: pw.TextStyle(
                            font: fontRegular,
                            fontSize: 11,
                            color: PdfColors.grey700,
                          ),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'Tarih: $dateName',
                          style: pw.TextStyle(font: fontBold, fontSize: 13),
                        ),
                        pw.Text(
                          'Toplam Ciro: ${currencyFormat.format(totalRevenue)}',
                          style: pw.TextStyle(
                            font: fontBold,
                            fontSize: 13,
                            color: PdfColors.green800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 10),
                pw.Divider(thickness: 1.5, color: PdfColors.blueGrey300),
                pw.SizedBox(height: 16),
              ],
            );
          },
          build: (pw.Context context) {
            return [
              pw.TableHelper.fromTextArray(
                context: context,
                data: tableData,
                headerStyle: pw.TextStyle(
                  font: fontBold,
                  fontSize: 9,
                  color: PdfColors.white,
                ),
                headerDecoration: const pw.BoxDecoration(
                  color: PdfColors.blueGrey900,
                ),
                cellStyle: pw.TextStyle(font: fontRegular, fontSize: 9),
                cellAlignment: pw.Alignment.centerLeft,
                border: pw.TableBorder.all(
                  color: PdfColors.grey400,
                  width: 0.5,
                ),
                oddRowDecoration: const pw.BoxDecoration(
                  color: PdfColors.grey100,
                ),
                columnWidths: {
                  0: const pw.FixedColumnWidth(38),
                  1: const pw.FlexColumnWidth(),
                  2: const pw.FixedColumnWidth(34),
                  3: const pw.FixedColumnWidth(68),
                  4: const pw.FixedColumnWidth(72),
                  5: const pw.FixedColumnWidth(118),
                },
              ),
            ];
          },
        ),
      );

      final bytes = await pdf.save();
      final safeDateStr = DateFormat('dd_MM_yyyy').format(selectedDate);
      final fileName = 'OnPar_Satis_Defteri_$safeDateStr.pdf';

      if (isShare &&
          !(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
        await Printing.sharePdf(bytes: bytes, filename: fileName);
      } else if (mounted) {
        await ErpPdfPreviewPage.show(
          context,
          title:
              'On-Par Günlük Satış Defteri (${DateFormat('dd.MM.yyyy').format(selectedDate)})',
          fileName: fileName,
          pdfBytes: bytes,
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Hata oluştu: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  Color _paymentColor(SaleRecord sale) {
    if (sale.isTorosVirman) return AppColors.energeticOrange;
    if (sale.paymentMethod == 'Nakit') return AppColors.successGreen;
    if (sale.paymentMethod == 'Kredi Kartı') return AppColors.accentBlue;
    return AppColors.energeticOrange;
  }

  void _openSaleReceiptDetail(SaleRecord clicked, List<SaleRecord> daySales) {
    List<SaleRecord> groupedRecords = [clicked];
    String receiptNo = 'FIS-${clicked.id ?? '0'}';

    if (clicked.isTorosVirman && clicked.workOrderId != null) {
      groupedRecords = daySales
          .where((s) => s.isTorosVirman && s.workOrderId == clicked.workOrderId)
          .toList();
      if (groupedRecords.isEmpty) groupedRecords = [clicked];
      receiptNo = clicked.workOrderNumber ?? 'TOROS-WO-${clicked.workOrderId}';
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ReceiptDetailPage(receiptId: receiptNo, records: groupedRecords),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final salesAsync = ref.watch(dailyLedgerSalesProvider);
    final selectedDate = ref.watch(ledgerDateProvider);
    final formattedDate = DateFormat(
      'dd MMMM yyyy',
      'tr_TR',
    ).format(selectedDate);

    final roleAsync = ref.watch(userRoleProvider);
    final isAdmin = isManagerOrOwner(roleAsync.value);
    final isWide = MediaQuery.sizeOf(context).width >= 860;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Günlük Satış Defteri'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () => ref.invalidate(salesHistoryProvider),
          ),
          if (isAdmin)
            salesAsync.maybeWhen(
              data: (sales) {
                if (sales.isEmpty) return const SizedBox.shrink();
                final total = sales.fold<double>(
                  0,
                  (sum, item) => sum + item.totalPrice,
                );
                if (_isGeneratingPdf) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.table_view_outlined,
                        color: AppColors.successGreen,
                      ),
                      tooltip: 'Excel / CSV Dışa Aktar',
                      onPressed: () {
                        final headers = [
                          'Fiş No',
                          'Tarih / Saat',
                          'Parça Adı',
                          'Adet',
                          'Birim Fiyat (TL)',
                          'Toplam Tutar (TL)',
                          'Ödeme Yöntemi',
                          'Müşteri / Plaka / Not',
                        ];
                        final rows = sales.map((s) {
                          return [
                            s.id ?? '',
                            s.createdAt != null
                                ? DateFormat(
                                    'dd.MM.yyyy HH:mm',
                                  ).format(s.createdAt!.toLocal())
                                : '',
                            s.partName ?? '',
                            s.quantity,
                            s.unitPrice.toStringAsFixed(2),
                            s.totalPrice.toStringAsFixed(2),
                            s.paymentMethod,
                            [
                              if (s.buyerName != null &&
                                  s.buyerName!.isNotEmpty)
                                s.buyerName!,
                              if (s.vehiclePlate != null &&
                                  s.vehiclePlate!.isNotEmpty)
                                s.vehiclePlate!,
                              if (s.notes != null && s.notes!.isNotEmpty)
                                s.notes!,
                            ].join(' | '),
                          ];
                        }).toList();
                        CsvExportService.exportAndNotify(
                          context,
                          baseFileName:
                              'OnPar_Satis_Defteri_${DateFormat('yyyyMMdd').format(selectedDate)}',
                          headers: headers,
                          rows: rows,
                        );
                      },
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.picture_as_pdf_outlined,
                        color: AppColors.energeticOrange,
                      ),
                      tooltip: 'A4 PDF Önizle & Yazdır',
                      onPressed: () => _handlePdfAction(
                        sales,
                        selectedDate,
                        total,
                        isShare: false,
                      ),
                    ),
                  ],
                );
              },
              orElse: () => const SizedBox.shrink(),
            ),
        ],
      ),
      body: Column(
        children: [
          // KESKİN ENDÜSTRİYEL ÜST ÖZET VE TARİH SEÇİM BANDI (1px alt sınır)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              border: Border(
                bottom: BorderSide(color: AppColors.border(context), width: 1),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 10,
              children: [
                _buildPlateFilterField(context, isAdmin),
                Builder(
                  builder: (_) {
                    final plateMode =
                        isAdmin && ref.watch(ledgerPlateFilterProvider).isNotEmpty;
                    final isToday =
                        ErpDatePicker.dateOnly(selectedDate) ==
                        ErpDatePicker.dateOnly(DateTime.now());
                    return ErpDateCard(
                      date: selectedDate,
                      overrideTitle: plateMode ? 'Tüm tarihler (plaka)' : null,
                      onTap: () => _selectDateCupertino(context, ref, isAdmin),
                      onPrevious: isAdmin && !plateMode
                          ? () => _shiftLedgerDay(ref, -1)
                          : null,
                      onNext: isAdmin && !plateMode && !isToday
                          ? () => _shiftLedgerDay(ref, 1)
                          : null,
                    );
                  },
                ),
                salesAsync.maybeWhen(
                  data: (sales) {
                    final totalRevenue = sales.fold<double>(
                      0,
                      (sum, item) => sum + item.totalPrice,
                    );
                    final virmanRevenue = sales
                        .where((s) => s.isTorosVirman)
                        .fold<double>(0, (sum, item) => sum + item.totalPrice);
                    final totalItems = sales.fold<int>(
                      0,
                      (sum, item) => sum + item.quantity,
                    );
                    return Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        ErpCodePill(
                          text: '${sales.length} İşlem • $totalItems Adet',
                        ),
                        if (virmanRevenue > 0)
                          ErpStatusBadge(
                            label:
                                'Toros Virman: ${currencyFormat.format(virmanRevenue)}',
                            color: AppColors.energeticOrange,
                            icon: Icons.swap_horiz_rounded,
                          ),
                        if (isAdmin)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                virmanRevenue > 0
                                    ? 'Toplam Defter Hacmi (POS + Virman)'
                                    : 'Seçili Gün Cirosu',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textTertiary(context),
                                ),
                              ),
                              Text(
                                currencyFormat.format(totalRevenue),
                                style: ErpTheme.tabular(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.successGreen,
                                ),
                              ),
                            ],
                          ),
                      ],
                    );
                  },
                  orElse: () => const SizedBox.shrink(),
                ),
              ],
            ),
          ),

          Expanded(
            child: salesAsync.when(
              data: (sales) {
                if (sales.isEmpty) {
                  return StateFeedbackWidget.empty(
                    icon: Icons.receipt_long_outlined,
                    title: 'Satış Kaydı Yok',
                    message:
                        '$formattedDate tarihine ait satış kaydı bulunmuyor.',
                  );
                }

                if (isWide) {
                  final totalRev = sales.fold<double>(
                    0,
                    (sum, item) => sum + item.totalPrice,
                  );
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: ErpDataTable<SaleRecord>(
                      items: sales,
                      onRowTap: (sale) => _openSaleReceiptDetail(sale, sales),
                      columns: [
                        const ErpTableColumn(label: 'Saat', fixedWidth: 74),
                        const ErpTableColumn(
                          label: 'Satılan Parça / İş Emri',
                          flex: 4,
                        ),
                        const ErpTableColumn(label: 'Müşteri / Firma', flex: 3),
                        const ErpTableColumn(label: 'Plaka', fixedWidth: 132),
                        const ErpTableColumn(
                          label: 'Ödeme / Tür',
                          fixedWidth: 138,
                        ),
                        const ErpTableColumn(
                          label: 'Adet',
                          fixedWidth: 64,
                          alignment: Alignment.centerRight,
                        ),
                        const ErpTableColumn(
                          label: 'Birim (₺)',
                          fixedWidth: 110,
                          alignment: Alignment.centerRight,
                        ),
                        const ErpTableColumn(
                          label: 'Toplam (₺)',
                          fixedWidth: 120,
                          alignment: Alignment.centerRight,
                        ),
                        if (isAdmin)
                          const ErpTableColumn(
                            label: 'İşlem',
                            fixedWidth: 76,
                            alignment: Alignment.centerRight,
                          ),
                      ],
                      rowBuilder: (ctx, sale, _) {
                        final localDate = sale.createdAt?.toLocal();
                        final timeStr = localDate != null
                            ? DateFormat('HH:mm').format(localDate)
                            : '-';
                        final payColor = _paymentColor(sale);

                        return [
                          Text(
                            timeStr,
                            style: ErpTheme.tabular(
                              fontSize: 12,
                              fontFamily: 'Consolas',
                              color: AppColors.textSecondary(ctx),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        sale.partName ?? 'Bilinmeyen Parça',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textPrimary(ctx),
                                        ),
                                      ),
                                    ),
                                    if (sale.isTorosVirman &&
                                        sale.workOrderNumber != null) ...[
                                      const SizedBox(width: 6),
                                      ErpCodePill(
                                        text: '#${sale.workOrderNumber}',
                                      ),
                                    ],
                                  ],
                                ),
                                if (sale.notes != null &&
                                    sale.notes!.isNotEmpty)
                                  Text(
                                    sale.notes!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textTertiary(ctx),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              sale.buyerName?.isNotEmpty == true
                                  ? sale.buyerName!
                                  : (sale.companyName?.isNotEmpty == true
                                        ? sale.companyName!
                                        : (sale.isTorosVirman
                                              ? 'Toros Oto Servis'
                                              : 'Peşin Müşteri')),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary(ctx),
                              ),
                            ),
                          ),
                          sale.vehiclePlate != null &&
                                  sale.vehiclePlate!.trim().isNotEmpty
                              ? ErpPlateBadge(
                                  plate: sale.vehiclePlate!,
                                  compact: true,
                                )
                              : Text(
                                  '-',
                                  style: TextStyle(
                                    color: AppColors.textTertiary(ctx),
                                  ),
                                ),
                          ErpStatusBadge(
                            label: sale.paymentMethodLabel,
                            color: payColor,
                            icon: sale.isTorosVirman
                                ? Icons.swap_horiz_rounded
                                : null,
                          ),
                          Text(
                            '${sale.quantity}',
                            style: ErpTheme.tabular(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(ctx),
                            ),
                          ),
                          Text(
                            currencyFormat.format(sale.unitPrice),
                            style: ErpTheme.tabular(
                              fontSize: 12.5,
                              color: AppColors.textSecondary(ctx),
                            ),
                          ),
                          Text(
                            currencyFormat.format(sale.totalPrice),
                            style: ErpTheme.tabular(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: sale.isTorosVirman
                                  ? AppColors.energeticOrange
                                  : AppColors.successGreen,
                            ),
                          ),
                          if (isAdmin)
                            sale.isTorosVirman
                                ? IconButton(
                                    icon: const Icon(
                                      Icons.receipt_long_outlined,
                                      size: 16,
                                      color: AppColors.energeticOrange,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                      minWidth: 28,
                                      minHeight: 28,
                                    ),
                                    padding: EdgeInsets.zero,
                                    tooltip: 'Toros Virman Fiş Detayı',
                                    onPressed: () =>
                                        _openSaleReceiptDetail(sale, sales),
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: Icon(
                                          Icons.edit_outlined,
                                          size: 16,
                                          color: AppColors.textSecondary(ctx),
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        constraints: const BoxConstraints(
                                          minWidth: 28,
                                          minHeight: 28,
                                        ),
                                        padding: EdgeInsets.zero,
                                        tooltip: 'Düzenle',
                                        onPressed: () =>
                                            _showEditSaleModal(sale),
                                      ),
                                      if (isAdmin && sale.id != null)
                                        IconButton(
                                          icon: const Icon(
                                            Icons.percent_rounded,
                                            size: 16,
                                            color: AppColors.accentBlue,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          constraints: const BoxConstraints(
                                            minWidth: 28,
                                            minHeight: 28,
                                          ),
                                          padding: EdgeInsets.zero,
                                          tooltip: 'Tutar / İskonto Düzelt (Patron)',
                                          onPressed: () =>
                                              _showAdjustSaleModal(sale),
                                        ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 16,
                                          color: AppColors.dangerRed,
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        constraints: const BoxConstraints(
                                          minWidth: 28,
                                          minHeight: 28,
                                        ),
                                        padding: EdgeInsets.zero,
                                        tooltip: 'İptal Et / İade Al',
                                        onPressed: () =>
                                            _deleteSaleRecord(sale),
                                      ),
                                    ],
                                  ),
                        ];
                      },
                      footer: isAdmin
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Toplam Kayıt: ${sales.length}',
                                  style: ErpTheme.tabular(
                                    fontSize: 11.5,
                                    color: AppColors.textSecondary(context),
                                  ),
                                ),
                                Text(
                                  'Günlük Defter Toplamı: ${currencyFormat.format(totalRev)}',
                                  style: ErpTheme.tabular(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.successGreen,
                                  ),
                                ),
                              ],
                            )
                          : null,
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: sales.length,
                  itemBuilder: (context, index) {
                    final sale = sales[index];
                    final localDate = sale.createdAt?.toLocal();
                    final timeString = localDate != null
                        ? DateFormat('HH:mm').format(localDate)
                        : '-';
                    final payColor = _paymentColor(sale);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(
                          ErpTheme.cardRadius,
                        ),
                        onTap: () => _openSaleReceiptDetail(sale, sales),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      sale.partName ?? 'Bilinmeyen Parça',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        color: AppColors.textPrimary(context),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '+ ${currencyFormat.format(sale.totalPrice)}',
                                    style: ErpTheme.tabular(
                                      color: sale.isTorosVirman
                                          ? AppColors.energeticOrange
                                          : AppColors.successGreen,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    timeString,
                                    style: ErpTheme.tabular(
                                      color: AppColors.textTertiary(context),
                                      fontSize: 12,
                                    ),
                                  ),
                                  ErpStatusBadge(
                                    label: sale.paymentMethodLabel,
                                    color: payColor,
                                    icon: sale.isTorosVirman
                                        ? Icons.swap_horiz_rounded
                                        : null,
                                  ),
                                  if (sale.isTorosVirman &&
                                      sale.workOrderNumber != null)
                                    ErpCodePill(
                                      text: '#${sale.workOrderNumber}',
                                    ),
                                  if (isAdmin && !sale.isTorosVirman) ...[
                                    IconButton(
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 17,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => _showEditSaleModal(sale),
                                    ),
                                    if (sale.id != null)
                                      IconButton(
                                        icon: const Icon(
                                          Icons.percent_rounded,
                                          size: 17,
                                          color: AppColors.accentBlue,
                                        ),
                                        tooltip: 'Tutar / İskonto Düzelt',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _showAdjustSaleModal(sale),
                                      ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 17,
                                        color: AppColors.dangerRed,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => _deleteSaleRecord(sale),
                                    ),
                                  ],
                                ],
                              ),
                              Divider(
                                height: 16,
                                color: AppColors.border(context),
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '${sale.quantity} Adet × ${currencyFormat.format(sale.unitPrice)}',
                                    style: ErpTheme.tabular(
                                      fontSize: 12,
                                      color: AppColors.textSecondary(context),
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      sale.buyerName?.isNotEmpty == true
                                          ? sale.buyerName!
                                          : (sale.isTorosVirman
                                                ? 'Toros Oto Servis'
                                                : 'Peşin Müşteri'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (sale.vehiclePlate != null &&
                                  sale.vehiclePlate!.trim().isNotEmpty) ...[
                                const SizedBox(height: 6),
                                ErpPlateBadge(
                                  plate: sale.vehiclePlate!,
                                  compact: true,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => StateFeedbackWidget.error(
                error: err,
                onRetry: () => ref.invalidate(salesHistoryProvider),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
