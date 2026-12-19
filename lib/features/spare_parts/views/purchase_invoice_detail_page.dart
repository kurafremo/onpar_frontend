import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_date_picker.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../models/purchase_invoice_model.dart';
import '../models/spare_part_model.dart';
import '../providers/spare_part_provider.dart';
import '../providers/supplier_provider.dart';
import '../repositories/purchase_invoice_repository.dart';
import '../repositories/sale_price_queue_repository.dart';
import 'purchase_invoices_page.dart' show invoiceStatusColor;

final _tl = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
final _day = DateFormat('dd.MM.yyyy');
final _plain = NumberFormat('0.####', 'tr_TR');

/// Bir fatura satırının düzenleme durumu.
class InvoiceLineEditor {
  InvoiceLineEditor(this.item)
      : quantity = TextEditingController(text: _plain.format(item.quantity)),
        pack = TextEditingController(text: '${item.packMultiplier}'),
        unitPrice = TextEditingController(text: _plain.format(item.unitPrice)),
        discount = TextEditingController(text: (item.discountRates ?? '').replaceAll('.', ',')),
        vat = TextEditingController(text: _plain.format(item.vatRate)),
        newName = TextEditingController(text: item.newPartName ?? item.rawName),
        newCategory = TextEditingController(text: item.newPartCategory ?? ''),
        action = item.action,
        partId = item.sparePartId,
        partLabel = item.partName == null ? null : [item.partName!, ?item.partBrand].join(' • ');

  final PurchaseInvoiceItem item;
  final TextEditingController quantity, pack, unitPrice, discount, vat, newName, newCategory;
  String? action;
  int? partId;
  String? partLabel;

  double? get quantityValue => parseTrNumber(quantity.text);
  int? get packValue {
    final v = int.tryParse(pack.text.trim());
    return v == null || v < 1 || v > 10000 ? null : v;
  }

  double? get vatValue {
    final v = parseTrNumber(vat.text);
    return v == null || v > 100 ? null : v;
  }

  double? get netUnitCost => previewNetUnitCost(
        unitPrice: parseTrNumber(unitPrice.text),
        discounts: parseDiscounts(discount.text),
        packMultiplier: packValue,
      );

  /// Sunucuya gidecek satır; geçersiz giriş varsa Türkçe açıklamayla [FormatException].
  Map<String, dynamic> toPatch() {
    Never bad(String what) => throw FormatException('Satır ${item.lineNo}: $what geçersiz.');
    final price = parseTrNumber(unitPrice.text) ?? bad('birim fiyat');
    final rates = parseDiscounts(discount.text) ?? bad('iskonto (ör. 10+5)');
    return {
      'id': item.id,
      'quantity': quantityValue ?? bad('miktar'),
      'pack_multiplier': packValue ?? bad('koli çarpanı'),
      'unit_price': price,
      'discount_rates': rates.isEmpty ? null : rates.map(_trim).join('+'),
      'vat_rate': vatValue ?? bad('KDV oranı'),
      'action': ?action,
      if (action == 'LINK') 'spare_part_id': partId,
      if (action == 'NEW') 'new_part_name': newName.text.trim(),
      if (action == 'NEW') 'new_part_category': newCategory.text.trim(),
    };
  }

  static String _trim(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  void dispose() {
    for (final c in [quantity, pack, unitPrice, discount, vat, newName, newCategory]) {
      c.dispose();
    }
  }
}

/// Fatura inceleme: düzelt → kaydet ve kontrol et → Onayla ve Stoğa İşle / Geri Al.
class PurchaseInvoiceDetailPage extends ConsumerStatefulWidget {
  const PurchaseInvoiceDetailPage({super.key, required this.invoiceId});

  final int invoiceId;

  @override
  ConsumerState<PurchaseInvoiceDetailPage> createState() => _PurchaseInvoiceDetailPageState();
}

class _PurchaseInvoiceDetailPageState extends ConsumerState<PurchaseInvoiceDetailPage> {
  PurchaseInvoice? _inv;
  List<InvoiceLineEditor> _lines = [];
  final _invoiceNo = TextEditingController();
  DateTime? _invoiceDate;
  DateTime? _dueDate;
  int? _supplierId;
  bool _busy = false;
  bool _dirty = false;
  String? _loadError;

  PurchaseInvoiceRepository get _repo => ref.read(purchaseInvoiceRepositoryProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _invoiceNo.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  void _apply(PurchaseInvoice inv) {
    final old = _lines;
    setState(() {
      _inv = inv;
      _lines = inv.items.map(InvoiceLineEditor.new).toList();
      _invoiceNo.text = inv.invoiceNo ?? '';
      _invoiceDate = inv.invoiceDate;
      _dueDate = inv.dueDate;
      _supplierId = inv.supplierId;
      _dirty = false;
      _loadError = null;
    });
    // Eski alanlar bu karede hâlâ ağaçta; sonraki karede bırakılır.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final l in old) {
        l.dispose();
      }
    });
  }

  Future<void> _load() async {
    try {
      final inv = await _repo.get(widget.invoiceId);
      if (mounted) _apply(inv);
    } catch (e) {
      if (mounted) setState(() => _loadError = DioErrorHandler.getErrorMessage(e));
    }
  }

  void _touch([VoidCallback? change]) => setState(() {
        change?.call();
        _dirty = true;
      });

  /// Tek seferde tek işlem; hata mesajı gösterir, başarıda true döner.
  Future<bool> _run(Future<void> Function() action) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await action();
      return true;
    } on FormatException catch (e) {
      if (mounted) AppSnackBar.showWarning(context, e.message);
    } on DuplicateInvoiceException catch (e) {
      if (mounted) AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, DioErrorHandler.getErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return false;
  }

  Future<bool> _save({bool createSupplier = false}) => _run(() async {
        final body = <String, dynamic>{
          'supplier_id': ?_supplierId,
          if (createSupplier) 'create_supplier': true,
          'invoice_no': _invoiceNo.text.trim(),
          'invoice_date': _invoiceDate == null ? null : formatApiDate(_invoiceDate!),
          'due_date': _dueDate == null ? null : formatApiDate(_dueDate!),
          'items': [for (final l in _lines) l.toPatch()],
        };
        final updated = await _repo.update(widget.invoiceId, body);
        if (!mounted) return;
        _apply(updated);
        if (createSupplier) ref.invalidate(supplierProvider);
      });

  void _refreshStock() {
    ref
      ..invalidate(sparePartsProvider)
      ..invalidate(brandPartsProvider)
      ..invalidate(criticalSparePartsProvider)
      ..invalidate(salePriceQueueCountProvider)
      ..invalidate(supplierProvider);
  }

  Future<void> _approve() async {
    if (_dirty && !await _save()) return;
    final inv = _inv;
    if (!mounted || inv == null) return;
    if (inv.problemCount > 0) {
      AppSnackBar.showWarning(context, '${inv.problemCount} eksik var; kırmızı notları tamamlayın.');
      return;
    }
    final choice = await showDialog<InvoiceApprovalChoice>(
      context: context,
      builder: (_) => InvoiceApprovalDialog(invoice: inv),
    );
    if (choice == null || !mounted) return;
    await _run(() async {
      final message = await _repo.approve(
        inv.id,
        confirmWarnings: choice.confirmWarnings,
        registerDebt: choice.registerDebt,
        costIncludesVat: choice.costIncludesVat,
        dueDate: choice.dueDate,
      );
      if (!mounted) return;
      _refreshStock();
      AppSnackBar.showSuccess(context, message);
      await _load();
    });
  }

  Future<String?> _askNote(String title, String text, String button, Color color) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text),
              const SizedBox(height: 12),
              TextField(
                controller: note,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Not (isteğe bağlı)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: color),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(button),
          ),
        ],
      ),
    );
    final value = note.text.trim();
    // Kapanış animasyonu alanı hâlâ kullanır.
    Future<void>.delayed(const Duration(milliseconds: 400), note.dispose);
    return ok == true ? value : null;
  }

  Future<void> _reject() async {
    final note = await _askNote(
      'Faturayı reddet',
      'Taslak kapatılır; stok ve alış fiyatı değişmez. Fatura daha sonra yeniden yüklenebilir.',
      'Reddet',
      AppColors.dangerRed,
    );
    if (note == null || !mounted) return;
    final ok = await _run(() => _repo.reject(widget.invoiceId, note: note));
    if (ok && mounted) Navigator.pop(context);
  }

  Future<void> _revert() async {
    final note = await _askNote(
      'Faturayı geri al',
      'Eklenen stok düşülür, alış maliyeti önceki değerine döner, cariye yazılan borç iade edilir ve '
          'bekleyen satış fiyatı kayıtları iptal edilir.',
      'Faturayı Geri Al',
      AppColors.dangerRed,
    );
    if (note == null || !mounted) return;
    Future<void> send({required bool force}) async {
      final message = await _repo.revert(widget.invoiceId, note: note, force: force);
      if (!mounted) return;
      _refreshStock();
      AppSnackBar.showSuccess(context, message);
      await _load();
    }

    NegativeStockException? conflict;
    await _run(() async {
      try {
        await send(force: false);
      } on NegativeStockException catch (e) {
        conflict = e;
      }
    });
    final c = conflict;
    if (c == null || !mounted) return;
    final force = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: AppColors.dangerRed, size: 30),
        title: const Text('Stok eksiye düşecek'),
        content: Text('${c.message}\n\n${c.parts.take(8).join('\n')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.dangerRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yine de Geri Al'),
          ),
        ],
      ),
    );
    if (force == true && mounted) await _run(() => send(force: true));
  }

  Future<void> _pickPart(InvoiceLineEditor line) async {
    final barcodes = HardwareBarcodeService()..isGlobalModalSuppressed = true;
    final SparePart? part;
    try {
      part = await showDialog<SparePart>(
        context: context,
        builder: (_) => PartPickerDialog(initialQuery: line.item.oemCode ?? line.item.supplierCode ?? ''),
      );
    } finally {
      barcodes.isGlobalModalSuppressed = false;
    }
    final id = int.tryParse(part?.id ?? '');
    if (part == null || id == null || !mounted) return;
    _touch(() {
      line
        ..action = 'LINK'
        ..partId = id
        ..partLabel = [part!.name, ?part.brand].join(' • ');
    });
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Kaydedilmemiş değişiklik var'),
            content: const Text('Çıkarsanız yaptığınız düzeltmeler kaybolur.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Kaydetmeden Çık')),
              FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Düzenlemeye Dön')),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final inv = _inv;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: AppColors.bg(context),
        appBar: AppBar(
          title: Text(inv == null ? 'Fatura' : 'Fatura ${inv.invoiceNo ?? '(no okunamadı)'}'),
          actions: [
            if (inv != null)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: ErpStatusBadge(label: inv.status.label, color: invoiceStatusColor(inv.status)),
              ),
          ],
        ),
        bottomNavigationBar: inv == null ? null : _actionBar(inv),
        body: inv == null
            ? (_loadError == null
                ? const Center(child: CircularProgressIndicator())
                : StateFeedbackWidget.empty(
                    icon: Icons.error_outline_rounded,
                    title: 'Fatura açılamadı',
                    message: _loadError!,
                    actionLabel: 'Tekrar Dene',
                    onAction: _load,
                  ))
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _lines.length + 1,
                itemBuilder: (_, i) => i == 0 ? _header(inv) : _lineCard(_lines[i - 1], inv.isDraft),
              ),
      ),
    );
  }

  Widget _panel({required Widget child, Color? border}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface(context),
          borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
          border: Border.all(color: border ?? AppColors.border(context)),
        ),
        child: child,
      );

  Widget _note(String text, {bool problem = false}) {
    final color = problem ? AppColors.dangerRed : AppColors.warningAmber;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(problem ? Icons.error_outline_rounded : Icons.warning_amber_rounded, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12.5, color: color, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _dateButton(String label, DateTime? value, bool enabled, ValueChanged<DateTime> onPicked) =>
      OutlinedButton.icon(
        icon: const Icon(Icons.event_rounded, size: 18),
        label: Text('$label: ${value == null ? '-' : _day.format(value)}'),
        onPressed: !enabled
            ? null
            : () async {
                final picked = await ErpDatePicker.pickDate(context, initialDate: value, title: label);
                if (picked != null && mounted) _touch(() => onPicked(picked));
              },
      );

  Widget _header(PurchaseInvoice inv) {
    final suppliers = ref.watch(supplierProvider).value ?? const [];
    String money(double? v) => v == null
        ? '-'
        : (inv.currency == 'TRY' ? _tl.format(v) : '${NumberFormat('#,##0.00', 'tr_TR').format(v)} ${inv.currency}');
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownMenu<int>(
                key: ValueKey('supplier-${inv.supplierId}-${suppliers.length}'),
                width: 320,
                enabled: inv.isDraft,
                enableFilter: true,
                requestFocusOnTap: true,
                label: const Text('Tedarikçi'),
                initialSelection: _supplierId,
                onSelected: (v) => _touch(() => _supplierId = v),
                dropdownMenuEntries: [
                  for (final s in suppliers)
                    if (int.tryParse(s.id ?? '') case final id?) DropdownMenuEntry(value: id, label: s.name),
                ],
              ),
              if (inv.isDraft && _supplierId == null && inv.parsedSupplierName != null)
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _save(createSupplier: true),
                  icon: const Icon(Icons.add_business_outlined, size: 18),
                  label: Text('"${inv.parsedSupplierName}" olarak yeni tedarikçi aç'),
                ),
              SizedBox(
                width: 200,
                child: TextField(
                  controller: _invoiceNo,
                  enabled: inv.isDraft,
                  onChanged: (_) => _touch(),
                  decoration: const InputDecoration(labelText: 'Fatura No', isDense: true),
                ),
              ),
              _dateButton('Fatura tarihi', _invoiceDate, inv.isDraft, (d) => _invoiceDate = d),
              _dateButton('Vade', _dueDate, inv.isDraft, (d) => _dueDate = d),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Ara toplam: ${money(inv.subtotal)}   •   KDV: ${money(inv.vatTotal)}   •   Ödenecek: ${money(inv.payableTotal)}'
            '${inv.debtAmount == null ? '' : '   •   Cariye yazılan borç: ${_tl.format(inv.debtAmount)}'}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (inv.ettn != null)
            SelectableText(
              'ETTN: ${inv.ettn}',
              style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary(context)),
            ),
          if (inv.closeNote != null) Text('Not: ${inv.closeNote}', style: const TextStyle(fontSize: 12.5)),
          for (final p in inv.problems) _note(p, problem: true),
          for (final w in inv.warnings) _note(w),
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String label, double width, bool enabled) => SizedBox(
        width: width,
        child: TextField(
          controller: c,
          enabled: enabled,
          onChanged: (_) => _touch(),
          decoration: InputDecoration(labelText: label, isDense: true),
        ),
      );

  Widget _lineCard(InvoiceLineEditor l, bool editable) {
    final item = l.item;
    final skipped = l.action == 'SKIP';
    final net = l.netUnitCost;
    final vat = l.vatValue;
    final qty = l.quantityValue;
    final pack = l.packValue;
    final border = editable && item.problems.isNotEmpty
        ? AppColors.dangerRed
        : (editable && item.warnings.isNotEmpty ? AppColors.warningAmber : null);
    return Opacity(
      opacity: skipped ? 0.55 : 1,
      child: _panel(
        border: border,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item.lineNo}. ${item.rawName}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            Text(
              [
                if (item.supplierCode != null) 'Kod: ${item.supplierCode}',
                if (item.oemCode != null) 'OEM: ${item.oemCode}',
                if (item.barcode != null) 'Barkod: ${item.barcode}',
                if (item.lineTotal != null) 'Faturadaki satır toplamı: ${_tl.format(item.lineTotal)}',
              ].join('   •   '),
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context)),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _field(l.quantity, 'Miktar${item.unit == null ? '' : ' (${item.unit})'}', 120, editable),
                _field(l.pack, 'Koli içi adet', 100, editable),
                _field(l.unitPrice, 'Birim fiyat', 120, editable),
                _field(l.discount, 'İskonto % (10+5)', 130, editable),
                _field(l.vat, 'KDV %', 80, editable),
                Text(
                  item.stockAdded != null && !editable
                      ? 'Stoğa: ${item.stockAdded} adet'
                      : (qty == null || pack == null ? 'Stoğa: -' : 'Stoğa: ${_plain.format(qty * pack)} adet'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  net == null
                      ? 'Net alış: -'
                      : 'Net alış: ${_tl.format(net)} + KDV'
                          '${vat == null ? '' : '  (${_tl.format(net * (100 + vat) / 100)} dahil)'}',
                ),
                if (item.partBuyPrice != null && l.partId == item.sparePartId && editable)
                  Text(
                    'Mevcut alış: ${_tl.format(item.partBuyPrice)}',
                    style: TextStyle(color: AppColors.textSecondary(context)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _matchRow(l, editable),
            if (editable) ...[
              for (final p in item.problems) _note(p, problem: true),
              for (final w in item.warnings) _note(w),
            ],
          ],
        ),
      ),
    );
  }

  Widget _matchRow(InvoiceLineEditor l, bool editable) {
    final item = l.item;
    final unchanged = l.partId == item.sparePartId;
    final linked = l.action == 'LINK' && l.partLabel != null
        ? '${l.partLabel}'
            '${unchanged && item.matchLabel != null ? '  (${item.matchLabel})' : ''}'
            '${unchanged && item.partStock != null ? '  •  Stok: ${item.partStock}' : ''}'
        : null;
    if (!editable) {
      return Text(
        l.action == 'SKIP' ? 'Atlandı' : '${l.action == 'NEW' ? 'Yeni ürün: ' : ''}${l.partLabel ?? '-'}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              avatar: const Icon(Icons.link_rounded, size: 16),
              label: Text(linked == null ? 'Mevcut ürüne bağla' : 'Ürünü değiştir'),
              selected: l.action == 'LINK',
              onSelected: (_) => _pickPart(l),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Yeni ürün oluştur'),
              selected: l.action == 'NEW',
              onSelected: (_) => _touch(() => l.action = 'NEW'),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.block_rounded, size: 16),
              label: const Text('Satırı atla'),
              selected: l.action == 'SKIP',
              onSelected: (_) => _touch(() => l.action = 'SKIP'),
            ),
            if (linked != null)
              Text(linked, style: const TextStyle(color: AppColors.successGreen, fontWeight: FontWeight.w700)),
          ],
        ),
        if (l.action == 'NEW')
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _field(l.newName, 'Yeni ürün adı', 360, true),
                _field(l.newCategory, 'Kategori', 180, true),
              ],
            ),
          ),
        if (l.action == null && item.candidates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Benzer ürünler:', style: TextStyle(fontSize: 12.5)),
                for (final c in item.candidates)
                  ActionChip(
                    label: Text(c.label, style: const TextStyle(fontSize: 12)),
                    onPressed: () => _touch(() {
                      l
                        ..action = 'LINK'
                        ..partId = c.partId
                        ..partLabel = [c.name, ?c.brand].join(' • ');
                    }),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget? _actionBar(PurchaseInvoice inv) {
    if (inv.status != InvoiceStatus.draft && inv.status != InvoiceStatus.approved) return null;
    return Material(
      color: AppColors.surface(context),
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            if (inv.isDraft) ...[
              Text(
                _dirty
                    ? 'Kaydedilmemiş değişiklik var'
                    : '${inv.items.length} satır  •  ${inv.problemCount} eksik  •  ${inv.warningCount} uyarı',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.dangerRed),
                onPressed: _busy ? null : _reject,
                child: const Text('Reddet'),
              ),
              OutlinedButton.icon(
                onPressed: _busy || !_dirty ? null : _save,
                icon: const Icon(Icons.rule_rounded, size: 18),
                label: const Text('Kaydet ve Kontrol Et'),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : _approve,
                icon: const Icon(Icons.inventory_rounded, size: 18),
                label: const Text('Onayla ve Stoğa İşle'),
              ),
            ] else
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.dangerRed),
                onPressed: _busy ? null : _revert,
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: const Text('Faturayı Geri Al'),
              ),
          ],
        ),
      ),
    );
  }
}

class InvoiceApprovalChoice {
  const InvoiceApprovalChoice({
    required this.confirmWarnings,
    required this.registerDebt,
    required this.costIncludesVat,
    this.dueDate,
  });

  final bool confirmWarnings;
  final bool registerDebt;
  final bool costIncludesVat;
  final DateTime? dueDate;
}

/// Son onay: uyarı teyidi, isteğe bağlı cari borç + vade, alış maliyetinin KDV esası.
class InvoiceApprovalDialog extends StatefulWidget {
  const InvoiceApprovalDialog({super.key, required this.invoice});

  final PurchaseInvoice invoice;

  @override
  State<InvoiceApprovalDialog> createState() => _InvoiceApprovalDialogState();
}

class _InvoiceApprovalDialogState extends State<InvoiceApprovalDialog> {
  late bool _withVat = widget.invoice.costIncludesVat;
  late DateTime? _due = widget.invoice.dueDate;
  bool _debt = false;
  bool _warningsOk = false;

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    final warnings = inv.warningCount;
    final total = inv.payableTotal;
    return AlertDialog(
      icon: const Icon(Icons.inventory_rounded, color: AppColors.successGreen, size: 30),
      title: const Text('Onayla ve Stoğa İşle'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Stok artar ve alış maliyeti güncellenir. Satış fiyatları değişmez; alışı değişen ürünler '
                'satış fiyatı güncelleme kuyruğuna eklenir.',
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Alış maliyeti KDV dahil yazılsın'),
                subtitle: const Text('Seçiminiz sonraki faturalar için hatırlanır.'),
                value: _withVat,
                onChanged: (v) => setState(() => _withVat = v),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text('Tedarikçi carisine borç yaz${total == null ? '' : ' (${_tl.format(total)})'}'),
                value: _debt,
                onChanged: (v) => setState(() => _debt = v ?? false),
              ),
              if (_debt)
                Padding(
                  padding: const EdgeInsets.only(left: 12, bottom: 8),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event_rounded, size: 18),
                    label: Text('Vade: ${_due == null ? 'seçilmedi' : _day.format(_due!)}'),
                    onPressed: () async {
                      final d = await ErpDatePicker.pickDate(context, initialDate: _due, title: 'Vade tarihi');
                      if (d != null && mounted) setState(() => _due = d);
                    },
                  ),
                ),
              if (warnings > 0)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text('$warnings uyarıyı kontrol ettim'),
                  value: _warningsOk,
                  onChanged: (v) => setState(() => _warningsOk = v ?? false),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(
          onPressed: warnings > 0 && !_warningsOk
              ? null
              : () => Navigator.pop(
                    context,
                    InvoiceApprovalChoice(
                      confirmWarnings: _warningsOk,
                      registerDebt: _debt,
                      costIncludesVat: _withVat,
                      dueDate: _due,
                    ),
                  ),
          child: const Text('Onayla ve Stoğa İşle'),
        ),
      ],
    );
  }
}

/// Katalogda arayıp ürün seçtirir ("Mevcut ürüne bağla", satış fiyatı kuyruğuna ekleme).
class PartPickerDialog extends ConsumerStatefulWidget {
  const PartPickerDialog({super.key, this.initialQuery = '', this.title = 'Mevcut ürüne bağla'});

  final String title;
  final String initialQuery;

  @override
  ConsumerState<PartPickerDialog> createState() => _PartPickerDialogState();
}

class _PartPickerDialogState extends ConsumerState<PartPickerDialog> {
  late final _query = TextEditingController(text: widget.initialQuery);
  Timer? _debounce;
  List<SparePart> _results = const [];
  bool _loading = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.isNotEmpty) unawaited(_search());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final text = _query.text.trim();
    final request = ++_request;
    if (text.length < 2) {
      setState(() {
        _results = const [];
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await ref.read(sparePartRepositoryProvider).getSpareParts(query: text);
      if (mounted && request == _request) setState(() => _results = rows);
    } catch (e) {
      if (mounted && request == _request) setState(() => _error = DioErrorHandler.getErrorMessage(e));
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 620,
          height: 460,
          child: Column(
            children: [
              TextField(
                controller: _query,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Ürün adı, OEM veya barkod',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onSubmitted: (_) => _search(),
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 350), _search);
                },
              ),
              const SizedBox(height: 8),
              if (_loading) const LinearProgressIndicator(),
              if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.dangerRed)),
              Expanded(
                child: _results.isEmpty
                    ? Center(child: Text(_loading ? '' : 'Aramak için en az 2 karakter yazın.'))
                    : ListView.builder(
                        itemCount: _results.length,
                        itemBuilder: (_, i) {
                          final part = _results[i];
                          return ListTile(
                            dense: true,
                            title: Text(part.name),
                            subtitle: Text([?part.brand, ?part.oemCode, ?part.barcode].join(' • ')),
                            trailing: Text('Stok: ${part.stockQuantity}\n${_tl.format(part.buyPrice)}'),
                            onTap: () => Navigator.pop(context, part),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç'))],
      );
}
