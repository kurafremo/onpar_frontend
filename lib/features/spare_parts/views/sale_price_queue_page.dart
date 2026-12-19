import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/hardware_barcode_service.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../models/sale_price_queue_model.dart';
import '../models/spare_part_model.dart';
import '../providers/spare_part_provider.dart';
import '../repositories/sale_price_queue_repository.dart';
import 'purchase_invoice_detail_page.dart' show PartPickerDialog;

final _tl = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
final _price = NumberFormat('0.00', 'tr_TR');
final _pct = NumberFormat('0.#', 'tr_TR');
final _day = DateFormat('dd.MM.yyyy HH:mm');

String _money(double? v) => v == null ? '—' : _tl.format(v);
String _percent(double? v) => v == null ? '—' : '${v < 0 ? '-' : ''}%${_pct.format(v.abs())}';

/// Satırın önerisinin hesaplandığı ayar (sunucudaki `suggest` parametreleri).
typedef _Settings = ({String mode, double? percent, int? roundTo});
const _Settings _keepMargin = (mode: 'KEEP_MARGIN', percent: null, roundTo: null);

/// Bekleyen bir satırın düzenleme durumu.
class _Row {
  _Row(this.item) : price = TextEditingController(text: _text(item.suggestedPrice));

  static String _text(double? v) => v == null ? '' : _price.format(v);

  SaleQueueItem item;
  final TextEditingController price;
  bool selected = false;

  /// Kullanıcı kutuya elle yazdı; baz maliyet değişse de fiyatı korunur.
  bool typed = false;
  _Settings settings = _keepMargin;

  double? get value => parsePriceInput(price.text);

  void update(SaleQueueItem next) {
    item = next;
    if (!typed) price.text = _text(next.suggestedPrice);
  }
}

enum _View {
  all('Tümü', SaleQueueStatus.pending),
  zero('0 TL Yeni Ürün', SaleQueueStatus.pending),
  loss('Zararına Risk', SaleQueueStatus.pending),
  applied('Onaylanan', SaleQueueStatus.applied),
  dismissed('Kuyruktan Çıkarılan', SaleQueueStatus.dismissed);

  const _View(this.label, this.status);
  final String label;
  final SaleQueueStatus status;
}

/// Satış Fiyatı Güncelleme: alışı değişen / yeni eklenen ürünlerin satış fiyatını inceleme ve onay.
class SalePriceQueuePage extends ConsumerStatefulWidget {
  const SalePriceQueuePage({super.key});

  @override
  ConsumerState<SalePriceQueuePage> createState() => _SalePriceQueuePageState();
}

class _SalePriceQueuePageState extends ConsumerState<SalePriceQueuePage> {
  final _percentInput = TextEditingController(text: '30');
  List<_Row> _rows = [];
  List<SaleQueueItem> _closed = const [];
  SaleQueueData _info = const SaleQueueData();
  _View _view = _View.all;
  int? _invoiceId;
  String _base = 'LAST';
  bool _loading = true;
  bool _busy = false;
  String? _error;
  int _request = 0;

  SalePriceQueueRepository get _repo => ref.read(salePriceQueueRepositoryProvider);
  bool get _pending => _view.status == SaleQueueStatus.pending;

  List<_Row> get _visible => [
        for (final r in _rows)
          if ((_view != _View.zero || r.item.isZeroPrice) &&
              (_view != _View.loss || r.item.isLossRisk) &&
              (_invoiceId == null || r.item.invoiceId == _invoiceId))
            r,
      ];

  /// İşlemler yalnız ekranda görünen seçili satırlara uygulanır.
  List<_Row> get _selected => _visible.where((r) => r.selected).toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.price.dispose();
    }
    _percentInput.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.list(status: _view.status, baseCost: _base);
      if (!mounted || request != _request) return;
      setState(() {
        _info = data;
        if (_pending) {
          _merge(data.items);
        } else {
          _closed = data.items;
        }
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      final message = DioErrorHandler.getErrorMessage(e);
      setState(() => _error = message);
      if (_pending && _rows.isNotEmpty) AppSnackBar.showError(context, message); // eldeki liste kalır
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  /// Yenilemede elle yazılmış fiyatlar ve seçimler korunur.
  void _merge(List<SaleQueueItem> items) {
    final old = {for (final r in _rows) r.item.id: r};
    _rows = [
      for (final item in items)
        if (old.remove(item.id) case final kept?)
          kept
            ..settings = _keepMargin
            ..update(item)
        else
          _Row(item),
    ];
    _disposeLater(old.values);
    if (!_rows.any((r) => r.item.invoiceId == _invoiceId)) _invoiceId = null;
  }

  /// Kutular ekrandan kalktıktan sonra serbest bırakılır.
  void _disposeLater(Iterable<_Row> rows) {
    final gone = rows.toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final r in gone) {
        r.price.dispose();
      }
    });
  }

  void _show(_View view) {
    final reload = view.status != _view.status;
    setState(() => _view = view);
    if (reload) _load();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, DioErrorHandler.getErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Satırların önerisini kendi ayarlarıyla sunucuda yeniden hesaplatır.
  Future<void> _suggest(List<_Row> rows, String base) async {
    final groups = <_Settings, List<_Row>>{};
    for (final r in rows) {
      groups.putIfAbsent(r.settings, () => []).add(r);
    }
    final fresh = <int, SaleQueueItem>{};
    for (final MapEntry(key: settings, value: group) in groups.entries) {
      final items = await _repo.suggest(
        ids: [for (final r in group) r.item.id],
        baseCost: base,
        mode: settings.mode,
        percent: settings.percent,
        roundTo: settings.roundTo,
      );
      for (final i in items) {
        fresh[i.id] = i;
      }
    }
    if (!mounted) return;
    setState(() {
      for (final r in rows) {
        if (fresh[r.item.id] case final item?) r.update(item);
      }
    });
    if (fresh.length < rows.length) {
      AppSnackBar.showWarning(context, 'Bazı satırlar başka yerde işlenmiş; listeyi yenileyin.');
    }
  }

  Future<void> _setBase(String base) => _run(() async {
        if (_rows.isNotEmpty) await _suggest(_rows, base);
        if (mounted) setState(() => _base = base);
      });

  /// Seçili satırların ayarını değiştirip öneriyi kutuya yazar; sunucu hatasında eski ayara döner.
  Future<void> _change(List<_Row> rows, _Settings Function(_Settings) next) async {
    final before = [for (final r in rows) (r.settings, r.typed)];
    for (final r in rows) {
      r
        ..settings = next(r.settings)
        ..typed = false;
    }
    try {
      await _suggest(rows, _base);
    } catch (_) {
      for (final (i, r) in rows.indexed) {
        r
          ..settings = before[i].$1
          ..typed = before[i].$2;
      }
      rethrow;
    }
  }

  Future<void> _applyMode(String mode, {double? percent}) {
    final rows = _selected;
    return _run(() => _change(rows, (_) => (mode: mode, percent: percent, roundTo: null)));
  }

  void _applyPercent() {
    final percent = double.tryParse(_percentInput.text.trim().replaceAll('%', '').replaceAll(',', '.'));
    if (percent == null || !percent.isFinite || percent < 0 || percent > 1000) {
      AppSnackBar.showWarning(context, '0 ile 1000 arasında bir yüzde girin.');
      return;
    }
    _applyMode('FIXED', percent: percent);
  }

  /// Elle yazılan fiyat olduğu yerde, öneri ise sunucuda yuvarlanır.
  Future<void> _round(int step) async {
    final rows = _selected;
    await _run(() async {
      for (final r in rows.where((r) => r.typed)) {
        if (r.value case final v?) r.price.text = _price.format(roundToStep(v, step, r.item.unitCost));
      }
      final suggested = rows.where((r) => !r.typed).toList();
      if (suggested.isNotEmpty) {
        await _change(suggested, (s) => (mode: s.mode, percent: s.percent, roundTo: step));
      }
    });
  }

  Future<void> _approve() async {
    final rows = _selected;
    final empty = rows.where((r) => r.value == null).toList();
    if (empty.isNotEmpty) {
      AppSnackBar.showWarning(
        context,
        '${empty.length} üründe geçerli satış fiyatı yok (0 TL onaylanamaz): ${empty.first.item.name}',
      );
      return;
    }
    final changes = [
      for (final r in rows)
        SalePriceChange(
          id: r.item.id,
          price: r.value!,
          suggested: r.item.suggestedPrice,
          mode: r.item.suggestionMode,
        ),
    ];
    final losing = rows.where((r) => r.item.isBelowCost(r.value)).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ApproveDialog(count: rows.length, losing: losing),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      final message = await _repo.apply(changes: changes, baseCost: _base, allowBelowCost: losing.isNotEmpty);
      _finish(rows, message);
      ref
        ..invalidate(sparePartsProvider)
        ..invalidate(brandPartsProvider)
        ..invalidate(criticalSparePartsProvider);
    });
  }

  Future<void> _dismiss() async {
    final rows = _selected;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${rows.length} ürün kuyruktan çıkarılsın mı?'),
        content: const Text('Mevcut satış fiyatları aynen kalır.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Fiyatı Koru, Çıkar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async => _finish(rows, await _repo.dismiss([for (final r in rows) r.item.id])));
  }

  void _finish(List<_Row> done, String message) {
    if (!mounted) return;
    setState(() => _rows = _rows.where((r) => !done.contains(r)).toList());
    _disposeLater(done);
    ref.invalidate(salePriceQueueCountProvider);
    AppSnackBar.showSuccess(context, message);
  }

  Future<void> _add() async {
    final barcodes = HardwareBarcodeService()..isGlobalModalSuppressed = true;
    final SparePart? part;
    try {
      part = await showDialog<SparePart>(
        context: context,
        builder: (_) => const PartPickerDialog(title: 'Kuyruğa ürün ekle'),
      );
    } finally {
      barcodes.isGlobalModalSuppressed = false;
    }
    final id = int.tryParse(part?.id ?? '');
    if (id == null || !mounted) return;
    await _run(() async {
      final message = await _repo.add(id);
      if (!mounted) return;
      AppSnackBar.showSuccess(context, message);
      ref.invalidate(salePriceQueueCountProvider);
      setState(() => _view = _View.all);
      await _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Satış Fiyatı Güncelleme'),
        actions: [
          TextButton.icon(
            onPressed: _busy ? null : _add,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Ürün Ekle'),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: _busy
                ? null
                : () {
                    ref.invalidate(salePriceQueueCountProvider);
                    _load();
                  },
          ),
        ],
      ),
      body: LayoutBuilder(builder: (context, box) {
        final header = [
          _filters(),
          if (_pending && _rows.isNotEmpty) _toolbar(),
          if (_busy || (_loading && _rows.isNotEmpty)) const LinearProgressIndicator(minHeight: 2),
        ];
        // Telefonda araç çubuğu çok satıra iner; listeyle birlikte kayar.
        return box.maxWidth < 800
            ? NestedScrollView(
                headerSliverBuilder: (_, _) => [for (final h in header) SliverToBoxAdapter(child: h)],
                body: _body(),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [...header, Expanded(child: _body())],
              );
      }),
    );
  }

  Widget _filters() {
    final invoices = {for (final r in _rows) ?r.item.invoiceId: r.item};
    final zero = _rows.where((r) => r.item.isZeroPrice).length;
    final loss = _rows.where((r) => r.item.isLossRisk).length;
    String label(_View v) => switch (v) {
          _View.all => '${v.label} (${_rows.length})',
          _View.zero => '${v.label} ($zero)',
          _View.loss => '${v.label} ($loss)',
          _ => v.label,
        };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final v in _View.values)
            ChoiceChip(
              label: Text(label(v), style: const TextStyle(fontSize: 12)),
              selected: _view == v,
              onSelected: _busy ? null : (_) => _show(v),
            ),
          if (_pending && invoices.isNotEmpty)
            DropdownButton<int?>(
              value: _invoiceId,
              isDense: true,
              onChanged: (v) => setState(() => _invoiceId = v),
              items: [
                const DropdownMenuItem(value: null, child: Text('Tüm faturalar', style: TextStyle(fontSize: 13))),
                for (final MapEntry(:key, :value) in invoices.entries)
                  DropdownMenuItem(
                    value: key,
                    child: Text(
                      [value.invoiceNo ?? 'Fatura #$key', ?value.supplierName].join(' • '),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
            ),
          Text(
            _info.salePriceIncludesVat
                ? 'Tüm tutarlar KDV DAHİL. KDV hariç kayıtlı alış, ürünün KDV oranıyla dahile çevrilir.'
                : 'Tüm tutarlar KDV HARİÇ. KDV dahil kayıtlı alış, ürünün KDV oranıyla harice çevrilir.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context)),
          ),
        ],
      ),
    );
  }

  Widget _toolbar() {
    final visible = _visible;
    final selected = _selected;
    final enabled = selected.isNotEmpty && !_busy;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                tristate: true,
                value: selected.isEmpty ? false : (selected.length == visible.length ? true : null),
                onChanged: _busy || visible.isEmpty
                    ? null
                    : (_) => setState(() {
                          final on = selected.length != visible.length;
                          for (final r in visible) {
                            r.selected = on;
                          }
                        }),
              ),
              Text('Tümünü Seç (${selected.length}/${visible.length})',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ],
          ),
          SegmentedButton<String>(
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'LAST', label: Text('Son Alış')),
              ButtonSegment(value: 'AVG', label: Text('Ortalama')),
            ],
            selected: {_base},
            onSelectionChanged: _busy ? null : (s) => _setBase(s.single),
          ),
          OutlinedButton(
            onPressed: enabled ? () => _applyMode('KEEP_MARGIN') : null,
            child: const Text('Mevcut Marjı Koru'),
          ),
          Tooltip(
            message: 'Kategoride en az ${_info.minCategorySamples} onaylı kayıt varsa gerçekleşen orta marj kullanılır; '
                'yoksa mevcut marj.',
            child: OutlinedButton(
              onPressed: enabled ? () => _applyMode('CATEGORY') : null,
              child: const Text('Kategori Marjı'),
            ),
          ),
          SizedBox(
            width: 84,
            child: TextField(
              controller: _percentInput,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(prefixText: '+%', isDense: true, border: OutlineInputBorder()),
              onSubmitted: enabled ? (_) => _applyPercent() : null,
            ),
          ),
          OutlinedButton(onPressed: enabled ? _applyPercent : null, child: const Text('Oranı Uygula')),
          OutlinedButton(onPressed: enabled ? () => _round(5) : null, child: const Text("5 TL'ye Yuvarla")),
          OutlinedButton(onPressed: enabled ? () => _round(10) : null, child: const Text("10 TL'ye Yuvarla")),
          TextButton(onPressed: enabled ? _dismiss : null, child: const Text('Kuyruktan Çıkar')),
          FilledButton.icon(
            onPressed: enabled ? _approve : null,
            icon: const Icon(Icons.check_rounded, size: 18),
            label: Text('Seçilen Satış Fiyatlarını Onayla (${selected.length})'),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final rows = _visible;
    final count = _pending ? rows.length : _closed.length;
    if (_error != null && (count == 0 || !_pending)) {
      return StateFeedbackWidget.empty(
        icon: Icons.error_outline_rounded,
        title: 'Liste alınamadı',
        message: _error!,
        actionLabel: 'Tekrar Dene',
        onAction: _load,
      );
    }
    if (_loading && (count == 0 || !_pending)) return const Center(child: CircularProgressIndicator());
    if (count == 0) {
      return StateFeedbackWidget.empty(
        icon: Icons.sell_outlined,
        title: _pending ? 'Fiyat bekleyen ürün yok' : 'Kayıt yok',
        message: _pending
            ? 'Fatura onaylandığında alışı değişen ve yeni eklenen ürünler burada listelenir.'
            : 'Bu durumda kayıt bulunmuyor.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: count + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (_, i) {
        if (i == count) {
          final loaded = _pending ? _rows.length : _closed.length;
          return _info.total > 1000 && loaded >= 1000
              ? const Text('İlk 1000 kayıt gösteriliyor; kalanlar bunlar işlendikçe gelir (Yenile).',
                  textAlign: TextAlign.center)
              : const SizedBox.shrink();
        }
        return _pending ? _pendingCard(rows[i]) : _card(_closed[i], trailing: [_closedBlock(_closed[i])]);
      },
    );
  }

  Widget _card(SaleQueueItem item, {Widget? leading, List<Widget> trailing = const []}) => Card(
        key: ValueKey(item.id),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ?leading,
              Expanded(
                child: Wrap(
                  spacing: 18,
                  runSpacing: 10,
                  children: [_product(item), _costs(item), _current(item), ...trailing],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _block(String label, double width, List<Widget> children) => SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: AppColors.textSecondary(context))),
            const SizedBox(height: 2),
            ...children,
          ],
        ),
      );

  Widget _note(String text, [Color? color]) =>
      Text(text, style: TextStyle(fontSize: 11.5, color: color ?? AppColors.textSecondary(context)));

  static const _bold = TextStyle(fontSize: 14, fontWeight: FontWeight.w700);

  Widget _product(SaleQueueItem i) => SizedBox(
        width: 290,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(i.name, style: _bold, maxLines: 2, overflow: TextOverflow.ellipsis),
            _note([?i.brand, if (i.oemCode != null) 'OEM ${i.oemCode}', 'Stok ${i.stockQuantity}'].join(' • ')),
            _note(
              i.source == 'MANUAL'
                  ? 'Elle eklendi'
                  : ['Fatura ${i.invoiceNo ?? '—'}', ?i.supplierName].join(' • '),
            ),
            if (i.isZeroPrice || i.isLossRisk)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: i.isZeroPrice
                    ? const ErpStatusBadge(label: 'Yeni Ürün (0 TL)', color: AppColors.accentBlue)
                    : const ErpStatusBadge(label: 'Mevcut fiyat maliyetin altında', color: AppColors.dangerRed),
              ),
            for (final w in i.warnings) _note(w, AppColors.warningAmber),
          ],
        ),
      );

  Widget _costs(SaleQueueItem i) {
    final change = i.costChangePercent;
    return _block('Eski Alış → Yeni Alış', 220, [
      Text('${_money(i.oldCost)} → ${_money(i.newCost)}', style: _bold),
      if (change != null && change != 0)
        _note('${change > 0 ? '+' : '-'}%${_pct.format(change.abs())}',
            change > 0 ? AppColors.dangerRed : AppColors.successGreen),
      if (i.baseCostUsed == 'AVG') _note('Baz: ortalama ${_money(i.avgCost)}'),
      if (i.recordedCost != null && i.costIncludesVat != _info.salePriceIncludesVat)
        _note('Kayıtlı alış ${_money(i.recordedCost)} (KDV ${i.costIncludesVat ? 'dahil' : 'hariç'}, '
            '%${_pct.format(i.vatRate)})'),
    ]);
  }

  Widget _current(SaleQueueItem i) => _block('Mevcut Satış', 140, [
        Text(_money(i.currentSellPrice), style: _bold),
        _note('Marj ${_percent(i.currentMarginPercent)}'),
        if (i.marginAfterCostPercent != null && i.marginAfterCostPercent != i.currentMarginPercent)
          _note('Yeni maliyetle ${_percent(i.marginAfterCostPercent)}',
              i.marginAfterCostPercent! < 0 ? AppColors.dangerRed : null),
      ]);

  Widget _closedBlock(SaleQueueItem i) => _block(_view.label, 180, [
        Text(_view == _View.applied ? _money(i.appliedPrice) : 'Fiyat korundu', style: _bold),
        if (i.reviewedAt != null) _note(_day.format(i.reviewedAt!)),
      ]);

  Widget _pendingCard(_Row r) {
    final i = r.item;
    return _card(
      i,
      leading: Checkbox(value: r.selected, onChanged: _busy ? null : (v) => setState(() => r.selected = v ?? false)),
      trailing: [
        _block('Önerilen Satış', 150, [
          Text(_money(i.suggestedPrice), style: _bold.copyWith(color: AppColors.accentBlue)),
          if (i.suggestionLabel.isNotEmpty) _note(i.suggestionLabel),
          if (i.categoryMarginPercent != null)
            _note('Kategori: ${_percent(i.categoryMarginPercent)} (${i.categorySampleCount} kayıt)'),
        ]),
        SizedBox(
          width: 230,
          child: ListenableBuilder(
            listenable: r.price,
            builder: (context, _) {
              final price = r.value;
              final profit = i.profitFor(price);
              final loss = i.isBelowCost(price);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    key: ValueKey('price-${i.id}'),
                    controller: r.price,
                    enabled: !_busy,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                    decoration: InputDecoration(
                      labelText: 'Yeni Satış Fiyatı',
                      suffixText: '₺',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      errorText: price == null ? "0'dan büyük fiyat girin" : null,
                    ),
                    onChanged: (_) => r.typed = true,
                  ),
                  const SizedBox(height: 4),
                  if (profit != null)
                    Text(
                      'Marj ${_percent(i.marginFor(price))} • Kâr ${_money(profit)}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: loss ? AppColors.dangerRed : AppColors.successGreen,
                      ),
                    ),
                  if (profit != null && !loss && _info.salePriceIncludesVat)
                    _note('KDV hariç kâr ${_money(profit / (1 + i.vatRate / 100))}'),
                  if (loss)
                    const Text(
                      'ZARARINA SATIŞ: fiyat maliyetin altında',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.dangerRed),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Onay özeti; zararına satış varsa ayrıca işaretlenmeden onaylanamaz.
class _ApproveDialog extends StatefulWidget {
  const _ApproveDialog({required this.count, required this.losing});

  final int count;
  final List<_Row> losing;

  @override
  State<_ApproveDialog> createState() => _ApproveDialogState();
}

class _ApproveDialogState extends State<_ApproveDialog> {
  bool _accepted = false;

  @override
  Widget build(BuildContext context) {
    final losing = widget.losing;
    return AlertDialog(
      title: Text('${widget.count} ürünün satış fiyatı güncellensin mi?'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Yeni fiyatlar satış ekranında hemen geçerli olur.'),
              if (losing.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '${losing.length} ürün maliyetinin altında:',
                  style: const TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.w700),
                ),
                for (final r in losing.take(8))
                  Text('• ${r.item.name}: ${_money(r.value)} (maliyet ${_money(r.item.unitCost)})'),
                if (losing.length > 8) Text('• ve ${losing.length - 8} ürün daha'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _accepted,
                  onChanged: (v) => setState(() => _accepted = v ?? false),
                  title: const Text('Zararına satışı onaylıyorum'),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
        FilledButton(
          onPressed: losing.isEmpty || _accepted ? () => Navigator.pop(context, true) : null,
          child: const Text('Fiyatları Güncelle'),
        ),
      ],
    );
  }
}
