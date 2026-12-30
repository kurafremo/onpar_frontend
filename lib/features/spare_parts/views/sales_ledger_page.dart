import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/services/erp_pdf_fonts.dart';

import '../models/sale_record_model.dart';
import '../models/sales_history_page_model.dart';
import '../providers/spare_part_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/sales_ledger_provider.dart';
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

/// Ödeme yöntemi filtresi: ekrandaki ad → sunucuya giden değer.
const Map<String, String> _paymentFilters = {
  '': 'Tüm Ödemeler',
  'Nakit': 'Nakit',
  'Kredi Kartı': 'Kredi Kartı',
  'Havale/EFT': 'Havale / EFT',
  'Açık Hesap': 'Açık Hesap',
  'Karma': 'Karma',
  'TOROS_VIRMAN': 'Toros Virman',
};

class SalesLedgerPage extends ConsumerStatefulWidget {
  const SalesLedgerPage({super.key});

  @override
  ConsumerState<SalesLedgerPage> createState() => _SalesLedgerPageState();
}

class _SalesLedgerPageState extends ConsumerState<SalesLedgerPage> {
  bool _isExporting = false;
  final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
  late final TextEditingController _plateCtrl;
  late final TextEditingController _searchCtrl;
  Timer? _textDebounce;

  @override
  void initState() {
    super.initState();
    final query = ref.read(salesLedgerQueryProvider);
    _plateCtrl = TextEditingController(text: PlateUtils.display(query.plate));
    _searchCtrl = TextEditingController(text: query.search);
  }

  @override
  void dispose() {
    _textDebounce?.cancel();
    _plateCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  SalesLedgerQueryNotifier get _query => ref.read(salesLedgerQueryProvider.notifier);

  DateTime get _today => ledgerToday(ref.read(ledgerClockProvider)());

  void _onTextChanged(String _) {
    _textDebounce?.cancel();
    _textDebounce = Timer(const Duration(milliseconds: 400), _applyText);
  }

  /// Bekleyen yazıyı filtreye geçirir. Diğer filtrelerden önce de çağrılır; ikisi tek istekte birleşir.
  void _applyText() {
    _textDebounce?.cancel();
    if (mounted) _query.setText(plate: _plateCtrl.text, search: _searchCtrl.text);
  }

  Widget _buildTextFilter({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required bool active,
    required double width,
    bool isPlate = false,
  }) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: controller,
        inputFormatters: isPlate ? const [PlateTextInputFormatter()] : null,
        textCapitalization: isPlate ? TextCapitalization.characters : TextCapitalization.none,
        maxLength: isPlate ? 20 : 100, // sunucu sınırı
        onChanged: _onTextChanged,
        onSubmitted: (_) => _applyText(),
        style: TextStyle(fontSize: 13, color: AppColors.textPrimary(context)),
        decoration: InputDecoration(
          isDense: true,
          counterText: '',
          labelText: label,
          prefixIcon: Icon(icon, size: 18),
          suffixIcon: active
              ? IconButton(
                  tooltip: 'Temizle',
                  icon: const Icon(Icons.clear_rounded, size: 16),
                  onPressed: () {
                    controller.clear();
                    _applyText();
                  },
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildPaymentFilter(String selected, double width) {
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<String>(
        initialValue: selected,
        isExpanded: true,
        decoration: const InputDecoration(
          isDense: true,
          labelText: 'Ödeme',
          prefixIcon: Icon(Icons.payment_outlined, size: 18),
        ),
        style: TextStyle(fontSize: 13, color: AppColors.textPrimary(context)),
        items: [
          for (final MapEntry(key: value, value: label) in _paymentFilters.entries)
            DropdownMenuItem(value: value, child: Text(label, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (value) {
          _applyText();
          _query.setPaymentMethod(value ?? '');
        },
      ),
    );
  }

  Widget _buildPresetChips(LedgerDatePreset selected, bool isWide) {
    final chips = [
      for (final preset in LedgerDatePreset.values)
        ChoiceChip(
          label: Text(preset.label),
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          visualDensity: VisualDensity.compact,
          selected: preset == selected,
          onSelected: (_) {
            if (preset == LedgerDatePreset.custom) {
              _pickCustomRange();
            } else {
              _applyText();
              _query.setPreset(preset);
            }
          },
        ),
    ];
    // Farede yatay kaydırma zor: geniş ekranda alt satıra geçer, telefonda yana kayar.
    if (isWide) return Wrap(spacing: 6, runSpacing: 6, children: chips);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(spacing: 6, children: chips),
    );
  }

  Future<void> _pickCustomRange() async {
    final today = _today;
    final (start, end) = ref.read(salesLedgerQueryProvider).range(today, isAdmin: true);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: today,
      currentDate: today,
      initialDateRange: start != null && end != null ? DateTimeRange(start: start, end: end) : null,
      helpText: 'Satış Defteri Tarih Aralığı',
      saveText: 'Uygula',
      // Uygulamada genel yerelleştirme yok; yalnız bu takvim Türkçeleştirilir.
      builder: (ctx, child) => Localizations.override(
        context: ctx,
        locale: const Locale('tr', 'TR'),
        delegates: GlobalMaterialLocalizations.delegates,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 640),
            child: child,
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _applyText();
    _query.setCustomRange(picked.start, picked.end);
  }

  /// Tek gün seçiliyken önceki / sonraki güne geçiş (bugünden ileri gidilmez).
  void _goToDay(DateTime day) {
    _applyText();
    if (day == _today) {
      _query.setPreset(LedgerDatePreset.today);
    } else {
      _query.setCustomRange(day, day);
    }
  }

  static String _rangeLabel(DateTime? start, DateTime? end) {
    if (start == null || end == null) return 'Tüm Zamanlar';
    if (start == end) return DateFormat('dd MMMM yyyy', 'tr_TR').format(start);
    final f = DateFormat('dd.MM.yyyy');
    return '${f.format(start)} – ${f.format(end)}';
  }

  static String _rangeFileSuffix(DateTime? start, DateTime? end) {
    if (start == null || end == null) return 'Tum_Zamanlar';
    final f = DateFormat('yyyyMMdd');
    return start == end ? f.format(start) : '${f.format(start)}_${f.format(end)}';
  }

  Widget _buildDateCard(DateTime? start, DateTime? end) {
    final single = start != null && start == end;
    return ErpDateCard(
      date: start ?? _today,
      overrideTitle: single ? null : _rangeLabel(start, end),
      onTap: _pickCustomRange,
      onPrevious: single ? () => _goToDay(DateTime(start.year, start.month, start.day - 1)) : null,
      onNext: single && start.isBefore(_today)
          ? () => _goToDay(DateTime(start.year, start.month, start.day + 1))
          : null,
    );
  }

  Widget _summaryItem(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textTertiary(context),
          ),
        ),
        Text(value, style: ErpTheme.tabular(fontSize: 17, fontWeight: FontWeight.w800, color: color)),
      ],
    );
  }

  /// Sunucunun filtredeki bütün kayıtlar için verdiği toplamlar (tutarlar yalnız yöneticiye).
  Widget _buildSummaryStrip(SalesHistorySummary summary, bool isAdmin) {
    return Wrap(
      spacing: 26,
      runSpacing: 6,
      children: [
        _summaryItem('Kayıt Sayısı', '${summary.saleCount}', AppColors.textPrimary(context)),
        if (isAdmin) ...[
          _summaryItem(
            'Toplam Tutar (virman dahil)',
            currencyFormat.format(summary.totalAmount),
            AppColors.successGreen,
          ),
          if (summary.totalDiscount != 0)
            _summaryItem(
              'Toplam İskonto',
              currencyFormat.format(summary.totalDiscount),
              AppColors.energeticOrange,
            ),
        ],
      ],
    );
  }

  Widget _buildPager(SalesHistoryPage page) {
    final label = page.items.isEmpty
        ? '${page.total} kayıt'
        : '${page.offset + 1}–${page.offset + page.items.length} / ${page.total} kayıt';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        border: Border(top: BorderSide(color: AppColors.border(context))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: ErpTheme.tabular(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          TextButton(
            onPressed: page.offset > 0 ? () => _query.setOffset(page.offset - kLedgerPageSize) : null,
            child: const Text('Önceki'),
          ),
          TextButton(
            onPressed: page.hasMore ? () => _query.setOffset(page.offset + kLedgerPageSize) : null,
            child: const Text('Sonraki'),
          ),
        ],
      ),
    );
  }

  /// Ekrandaki sayfayı değil, filtreye uyan bütün kayıtları dışa aktarır.
  Future<void> _export({required bool asPdf}) async {
    final today = _today;
    final query = ref.read(salesLedgerQueryProvider);
    final (start, end) = query.range(today, isAdmin: true);
    setState(() => _isExporting = true);
    AppSnackBar.showInfo(context, asPdf ? 'PDF hazırlanıyor...' : 'Dışa aktarma hazırlanıyor...');
    try {
      final all = await fetchAllLedgerSales(
        ref.read(sparePartRepositoryProvider),
        query.toFilter(today, isAdmin: true),
      );
      if (!mounted) return;
      if (asPdf) {
        await _exportPdf(all, start, end);
      } else {
        _exportCsv(all.items, start, end);
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Dışa aktarılamadı: ${DioErrorHandler.getErrorMessage(e)}');
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _exportCsv(List<SaleRecord> sales, DateTime? start, DateTime? end) {
    CsvExportService.exportAndNotify(
      context,
      baseFileName: 'OnPar_Satis_Defteri_${_rangeFileSuffix(start, end)}',
      headers: [
        'Fiş No',
        'Tarih / Saat',
        'Parça Adı',
        'Adet',
        'Birim Fiyat (TL)',
        'Toplam Tutar (TL)',
        'Ödeme Yöntemi',
        'Müşteri / Plaka / Not',
      ],
      rows: [
        for (final s in sales)
          [
            s.id ?? '',
            s.createdAt != null ? DateFormat('dd.MM.yyyy HH:mm').format(s.createdAt!.toLocal()) : '',
            s.partName ?? '',
            s.quantity,
            s.unitPrice.toStringAsFixed(2),
            s.totalPrice.toStringAsFixed(2),
            s.paymentMethod,
            [s.buyerName, s.vehiclePlate, s.notes].where((v) => v != null && v.isNotEmpty).join(' | '),
          ],
      ],
    );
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
                          ref.invalidate(salesDataVersionProvider);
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

  /// Yönetici her günü, personel yalnız bugünü (TSİ) değiştirebilir; sunucu da aynı kuralı uygular.
  bool _canChange(SaleRecord sale, String? role) {
    if (sale.id == null || sale.isTorosVirman) return false;
    if (isManagerOrOwner(role)) return true;
    final soldAt = sale.createdAt;
    return !_isMechanic(role) && soldAt != null && ledgerToday(soldAt) == _today;
  }

  bool _isMechanic(String? role) => UserRole.fromString(role) == UserRole.mechanic;

  static String? _reasonError(String reason) =>
      reason.trim().length < 3 ? 'Neden en az 3 karakter olmalı.' : null;

  void _deleteSaleRecord(SaleRecord sale) {
    final reasonCtrl = TextEditingController();
    String? reasonError;
    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(builder: (dialogCtx, setDialogState) => AlertDialog(
        title: const Text(
          'Satışı İptal Et',
          style: TextStyle(color: AppColors.dangerRed),
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'DİKKAT: "${sale.partName}" adlı satışı iptal ederseniz, satılan ${sale.quantity} adet ürün STOĞA GERİ EKLENECEKTİR.\n\nEmin misiniz?',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: reasonCtrl,
                  autofocus: true,
                  maxLength: 500,
                  decoration: InputDecoration(labelText: 'Silme nedeni *', errorText: reasonError),
                ),
              ],
            ),
          ),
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
              final reason = reasonCtrl.text.trim();
              setDialogState(() => reasonError = _reasonError(reason));
              if (reasonError != null) return;
              Navigator.pop(dialogCtx);
              try {
                await ref.read(sparePartsProvider.notifier).deleteSale(sale, reason: reason);
                if (mounted) ref.invalidate(customerProvider);
                if (!mounted) return;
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
      )),
    );
  }

  void _showEditSaleModal(SaleRecord sale) {
    final qtyCtrl = TextEditingController(text: sale.quantity.toString());
    final priceCtrl = TextEditingController(text: sale.unitPrice.toString());
    final buyerCtrl = TextEditingController(text: sale.buyerName);
    final plateCtrl = TextEditingController(text: sale.vehiclePlate);
    final notesCtrl = TextEditingController(text: sale.notes);
    final reasonCtrl = TextEditingController();
    String? reasonError;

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
            final qty = int.tryParse(qtyCtrl.text.trim());
            final price = double.tryParse(priceCtrl.text.replaceAll(',', '.').trim());
            // Maliyet yalnız yöneticiye gelir; personelde bu uyarı hiç oluşmaz.
            final belowCost = sale.unitBuyPrice != null &&
                qty != null &&
                price != null &&
                isBelowCost(qty * price - (sale.discountAmount ?? 0), sale.unitBuyPrice! * qty);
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
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildTextField(
                            priceCtrl,
                            'Birim Fiyat (₺)',
                            Icons.payments_outlined,
                            isNumber: true,
                            onChanged: (_) => setSheetState(() {}),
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
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      maxLength: 500,
                      decoration: InputDecoration(
                        labelText: 'Değişiklik nedeni *',
                        prefixIcon: const Icon(Icons.edit_note_rounded, size: 18),
                        errorText: reasonError,
                      ),
                    ),
                    if (belowCost)
                      const Text(
                        'Zararına satış: tutar alış maliyetinin altında. Kaydederseniz onaylamış olursunuz.',
                        style: TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w600, fontSize: 12.5),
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
                                final reason = reasonCtrl.text.trim();
                                setSheetState(() => reasonError = _reasonError(reason));
                                if (reasonError != null) return;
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
                                    allowBelowCost: belowCost,
                                    createdAt: sale.createdAt,
                                  );

                                  await ref
                                      .read(sparePartsProvider.notifier)
                                      .updateExistingSale(
                                        sale.id!.toString(),
                                        updatedRecord,
                                        reason: reason,
                                      );
                                  if (mounted) ref.invalidate(customerProvider);

                                  if (modalCtx.mounted) {
                                    Navigator.pop(modalCtx);
                                  }
                                  if (mounted) {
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
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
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

  Future<void> _exportPdf(SalesHistoryPage data, DateTime? start, DateTime? end) async {
    final erpFonts = await ErpPdfFonts.load();
    final pdf = erpFonts.newDocument();
    final fontRegular = erpFonts.regular;
    final fontBold = erpFonts.bold;
    final dateName = _rangeLabel(start, end);
    final multiDay = start == null || start != end;

    final tableData = <List<String>>[
      [
        multiDay ? 'Tarih' : 'Saat',
        'Ürün / Marka',
        'Adet',
        'Birim (₺)',
        'Toplam (₺)',
        'Müşteri / Plaka',
      ],
    ];

    for (final sale in data.items) {
      final localDate = sale.createdAt?.toLocal();
      final timeString = localDate != null
          ? DateFormat(multiDay ? 'dd.MM.yy HH:mm' : 'HH:mm').format(localDate)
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
        maxPages: 1000, // varsayılan 20 sayfa uzun aralıkta hata verir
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
                        'Satış Defteri Raporu',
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
                        'Toplam Ciro: ${currencyFormat.format(data.summary.totalAmount)}',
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
                0: pw.FixedColumnWidth(multiDay ? 72 : 38),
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
    final fileName = 'OnPar_Satis_Defteri_${_rangeFileSuffix(start, end)}.pdf';

    if (mounted) {
      await ErpPdfPreviewPage.show(
        context,
        title:
            'On-Par Satış Defteri ($dateName)',
        fileName: fileName,
        pdfBytes: bytes,
      );
    }
  }

  Color _paymentColor(SaleRecord sale) {
    if (sale.isTorosVirman) return AppColors.energeticOrange;
    if (sale.paymentMethod == 'Nakit') return AppColors.successGreen;
    if (sale.paymentMethod == 'Kredi Kartı') return AppColors.accentBlue;
    return AppColors.energeticOrange;
  }

  Future<void> _openSaleReceiptDetail(SaleRecord clicked) async {
    List<SaleRecord> groupedRecords = [clicked];
    String receiptNo = 'FIS-${clicked.id ?? '0'}';

    if (clicked.isTorosVirman && clicked.workOrderId != null) {
      receiptNo = clicked.workOrderNumber ?? 'TOROS-WO-${clicked.workOrderId}';
      // İş emrinin kalemleri başka sayfaya düşmüş veya aramayla elenmiş olabilir: o günün virmanları sorulur.
      final day = clicked.createdAt == null ? null : ledgerToday(clicked.createdAt!);
      try {
        final virmans = await fetchAllLedgerSales(
          ref.read(sparePartRepositoryProvider),
          SalesHistoryFilter(startDate: day, endDate: day, paymentMethod: 'TOROS_VIRMAN'),
        );
        final group = virmans.items.where((s) => s.workOrderId == clicked.workOrderId).toList();
        if (group.isNotEmpty) groupedRecords = group;
      } catch (e) {
        if (mounted) {
          AppSnackBar.showError(context, 'Fiş açılamadı: ${DioErrorHandler.getErrorMessage(e)}');
        }
        return;
      }
      if (!mounted) return;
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
    final pageAsync = ref.watch(salesLedgerPageProvider);
    final query = ref.watch(salesLedgerQueryProvider);
    final role = ref.watch(userRoleProvider).value;
    final isAdmin = isManagerOrOwner(role);
    final showActions = !_isMechanic(role);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 860;
    final (start, end) = query.range(_today, isAdmin: isAdmin);
    final multiDay = start == null || start != end;
    final timeFormat = DateFormat(multiDay ? 'dd.MM.yy HH:mm' : 'HH:mm');
    final page = pageAsync.isLoading && !pageAsync.isRefreshing ? null : pageAsync.value;
    final half = (width - 32 - 10) / 2;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      resizeToAvoidBottomInset: false, // telefonda klavye filtre bandını sıkıştırmasın
      appBar: AppBar(
        title: const Text('Satış Defteri'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () => ref.invalidate(salesLedgerPageProvider),
          ),
          if (_isExporting)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (isAdmin && page != null && page.total > 0) ...[
            IconButton(
              icon: const Icon(Icons.table_view_outlined, color: AppColors.successGreen),
              tooltip: 'Excel / CSV Dışa Aktar',
              onPressed: () => _export(asPdf: false),
            ),
            IconButton(
              icon: const Icon(Icons.picture_as_pdf_outlined, color: AppColors.energeticOrange),
              tooltip: 'A4 PDF Önizle & Yazdır',
              onPressed: () => _export(asPdf: true),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              border: Border(bottom: BorderSide(color: AppColors.border(context))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isAdmin) ...[
                  _buildPresetChips(query.preset, isWide),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (isAdmin) _buildDateCard(start, end) else ErpDateCard(date: start),
                    _buildTextFilter(
                      controller: _searchCtrl,
                      label: 'Müşteri, parça veya satış no',
                      icon: Icons.search_rounded,
                      active: query.search.isNotEmpty,
                      width: isWide ? 260 : width - 32,
                    ),
                    _buildTextFilter(
                      controller: _plateCtrl,
                      label: 'Plaka',
                      icon: Icons.directions_car_outlined,
                      active: query.plate.isNotEmpty,
                      width: isWide ? 170 : half,
                      isPlate: true,
                    ),
                    _buildPaymentFilter(query.paymentMethod, isWide ? 190 : half),
                  ],
                ),
                if (page != null) ...[
                  const SizedBox(height: 10),
                  _buildSummaryStrip(page.summary, isAdmin),
                ],
              ],
            ),
          ),

          Expanded(
            child: pageAsync.when(
              data: (data) {
                final sales = data.items;
                if (sales.isEmpty) {
                  final canWiden = isAdmin && query.preset != LedgerDatePreset.all;
                  return StateFeedbackWidget.empty(
                    icon: Icons.receipt_long_outlined,
                    title: 'Satış Kaydı Yok',
                    message: '${_rangeLabel(start, end)} için seçili filtrelere uyan satış bulunmuyor.',
                    actionLabel: canWiden ? 'Tüm Zamanlarda Ara' : null,
                    actionIcon: canWiden ? Icons.manage_search_rounded : null,
                    onAction: canWiden ? () => _query.setPreset(LedgerDatePreset.all) : null,
                  );
                }

                if (isWide) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: ErpDataTable<SaleRecord>(
                      items: sales,
                      onRowTap: (sale) => _openSaleReceiptDetail(sale),
                      columns: [
                        ErpTableColumn(
                          label: multiDay ? 'Tarih' : 'Saat',
                          fixedWidth: multiDay ? 118 : 74,
                        ),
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
                        if (showActions)
                          const ErpTableColumn(
                            label: 'İşlem',
                            fixedWidth: 124,
                            alignment: Alignment.centerRight,
                          ),
                      ],
                      rowBuilder: (ctx, sale, _) {
                        final localDate = sale.createdAt?.toLocal();
                        final timeStr = localDate != null
                            ? timeFormat.format(localDate)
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
                          if (showActions)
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
                                        _openSaleReceiptDetail(sale),
                                  )
                                : !_canChange(sale, role)
                                ? const SizedBox.shrink()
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
                                      if (isAdmin)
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
                        ? timeFormat.format(localDate)
                        : '-';
                    final payColor = _paymentColor(sale);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(
                          ErpTheme.cardRadius,
                        ),
                        onTap: () => _openSaleReceiptDetail(sale),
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
                                  if (_canChange(sale, role)) ...[
                                    IconButton(
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 17,
                                      ),
                                      tooltip: 'Düzenle',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => _showEditSaleModal(sale),
                                    ),
                                    if (isAdmin)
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
                                      tooltip: 'İptal Et / İade Al',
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
                onRetry: () => ref.invalidate(salesLedgerPageProvider),
              ),
            ),
          ),
          if (page != null) _buildPager(page),
        ],
      ),
    );
  }
}
