import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../repositories/agent_control_repository.dart';
import 'agent_ui.dart';

enum _MemoryView {
  feedback('Geri Bildirim Günlüğü'),
  barcodes('Barkod/OEM Önbelleği'),
  aliases('Tedarikçi Eşleşmeleri');

  const _MemoryView(this.label);
  final String label;
}

/// 3. Öğrenme Hafızası: kararlar, öğrenilmiş barkodlar ve tedarikçi kodları.
class AgentMemoryTab extends ConsumerStatefulWidget {
  const AgentMemoryTab({super.key});

  @override
  ConsumerState<AgentMemoryTab> createState() => _AgentMemoryTabState();
}

class _AgentMemoryTabState extends ConsumerState<AgentMemoryTab> {
  _MemoryView _view = _MemoryView.feedback;
  String? _agent;
  String? _decision;
  String? _errorType;
  int? _days = 30;
  String _query = '';
  final _search = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _setQuery(String value) {
    _debounce?.cancel();
    if (mounted) setState(() => _query = value.trim());
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(agentControlRepositoryProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final v in _MemoryView.values)
            ChoiceChip(
              label: Text(v.label),
              selected: _view == v,
              onSelected: (_) => setState(() {
                _view = v;
                _search.clear();
                _setQuery('');
              }),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: _view == _MemoryView.feedback ? _filters() : _searchField(),
      ),
      Expanded(
        child: switch (_view) {
          _MemoryView.feedback => _PagedList(
              key: ValueKey(('feedback', _agent, _decision, _errorType, _days)),
              emptyMessage: 'Seçilen filtrelerle kayıtlı kullanıcı kararı yok.',
              load: (offset) => repo.feedbackLogs(
                  offset: offset, agent: _agent, decision: _decision, errorType: _errorType, days: _days),
              title: (r) => '${r['part_name'] ?? r['input_ref'] ?? '-'}',
              subtitle: (r) => joinText([
                agentLabels[r['agent_name']] ?? r['agent_name'],
                errorTypeLabels[r['error_type']] ?? r['error_type'],
                r['supplier_name'],
                r['source_domain'],
                r['username'],
                dateText(r['created_at']),
              ]),
              badge: (r) => ErpStatusBadge(
                label: decisionLabels[r['decision']] ?? '${r['decision']}',
                color: switch (r['decision']) {
                  'APPROVED' => AppColors.successGreen,
                  'CORRECTED' => AppColors.warningAmber,
                  'REJECTED' => AppColors.dangerRed,
                  _ => AppColors.textMuted,
                },
              ),
              onTap: (r) => showDialog<void>(context: context, builder: (_) => _FeedbackDialog(r)),
            ),
          _MemoryView.barcodes => _PagedList(
              key: ValueKey(('barcodes', _query)),
              emptyMessage: 'Onaylanmış barkod eşleşmesi bulunamadı.',
              load: (offset) => repo.barcodes(offset: offset, query: _query),
              title: (r) => joinText([r['barcode'], r['part_name']]),
              subtitle: (r) => joinText([
                r['brand'],
                if (r['oem_codes'] case final List codes when codes.isNotEmpty) 'OEM: ${codes.take(4).join(', ')}',
                '${asInt(r['hit_count'])} kez kullanıldı',
                dateText(r['verified_at']),
              ]),
              deleteWarning: 'Yalnız öğrenilmiş eşleşme silinir; stok kartınız değişmez. '
                  'Bu barkod sonraki okutmada yeniden araştırılır.',
              delete: repo.deleteBarcode,
            ),
          _MemoryView.aliases => _PagedList(
              key: ValueKey(('aliases', _query)),
              emptyMessage: 'Öğrenilmiş tedarikçi eşleşmesi bulunamadı.',
              load: (offset) => repo.supplierAliases(offset: offset, query: _query),
              title: (r) => '${r['supplier_code'] ?? r['raw_name'] ?? '-'}  →  ${r['part_name'] ?? '-'}',
              subtitle: (r) => joinText([
                r['supplier_name'],
                if (r['supplier_code'] != null) r['raw_name'],
                if (asInt(r['pack_multiplier']) > 1) 'Koli çarpanı ${r['pack_multiplier']}',
                '${asInt(r['confirm_count'])} onay',
              ]),
              deleteWarning: 'Yalnız öğrenilmiş eşleşme silinir; fatura, stok ve cari kayıtları değişmez. '
                  'Sonraki faturada bu satırı yeniden eşleştirmeniz gerekir.',
              delete: repo.deleteSupplierAlias,
            ),
        },
      ),
    ]);
  }

  Widget _searchField() => Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              hintText: _view == _MemoryView.barcodes
                  ? 'Barkod, OEM, parça veya marka ara'
                  : 'Tedarikçi, ürün kodu veya parça ara',
            ),
            onChanged: (v) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 400), () => _setQuery(v));
            },
            onSubmitted: _setQuery,
          ),
        ),
      );

  Widget _filters() => Wrap(spacing: 12, runSpacing: 8, children: [
        _dropdown('Ajan', _agent, agentLabels, (v) => _agent = v),
        _dropdown('Karar', _decision, decisionLabels, (v) => _decision = v),
        _dropdown('Hata türü', _errorType, errorTypeLabels, (v) => _errorType = v),
        _dropdown('Dönem', _days, const {7: 'Son 7 gün', 30: 'Son 30 gün', 90: 'Son 90 gün'}, (v) => _days = v),
      ]);

  Widget _dropdown<T>(String label, T? value, Map<T, String> options, ValueChanged<T?> assign) => SizedBox(
        width: 190,
        child: DropdownButtonFormField<T?>(
          initialValue: value,
          isDense: true,
          isExpanded: true,
          decoration: InputDecoration(labelText: label, isDense: true),
          items: [
            DropdownMenuItem<T?>(value: null, child: const Text('Tümü')),
            for (final e in options.entries)
              DropdownMenuItem<T?>(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => assign(v)),
        ),
      );
}

/// Sayfalı liste: "Daha Fazla Göster" ve isteğe bağlı onaylı silme.
class _PagedList extends StatefulWidget {
  const _PagedList({
    super.key,
    required this.load,
    required this.title,
    required this.subtitle,
    required this.emptyMessage,
    this.badge,
    this.onTap,
    this.delete,
    this.deleteWarning = '',
  });

  final Future<AgentPage> Function(int offset) load;
  final String Function(Json) title;
  final String Function(Json) subtitle;
  final String emptyMessage;
  final Widget Function(Json)? badge;
  final ValueChanged<Json>? onTap;
  final Future<String> Function(int id)? delete;
  final String deleteWarning;

  @override
  State<_PagedList> createState() => _PagedListState();
}

class _PagedListState extends State<_PagedList> with AgentLoader<_PagedList, AgentPage> {
  @override
  Future<AgentPage> fetch() => widget.load(0);

  Future<void> _more() async {
    final current = data!;
    setState(() => busy = true);
    try {
      final next = await widget.load(current.items.length);
      if (mounted) setState(() => data = AgentPage(next.total, [...current.items, ...next.items]));
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, DioErrorHandler.getErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete(Json row) async {
    final ok = await confirmAgentAction(
      context,
      title: 'Hafızadan silinsin mi?',
      message: '${widget.title(row)}\n\n${widget.deleteWarning}',
      action: 'Sil',
      danger: true,
    );
    if (ok && mounted) await runAction(() => widget.delete!(asInt(row['id'])));
  }

  @override
  Widget build(BuildContext context) => buildLoaded((page) {
        if (page.items.isEmpty) {
          return StateFeedbackWidget.empty(title: 'Henüz yeterli veri yok', message: widget.emptyMessage);
        }
        final hasMore = page.items.length < page.total;
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          itemCount: page.items.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 6),
          itemBuilder: (_, i) {
            if (i == page.items.length) {
              return Center(
                child: hasMore
                    ? TextButton(
                        onPressed: busy ? null : _more,
                        child: Text('Daha Fazla Göster (${page.items.length} / ${page.total})'),
                      )
                    : Padding(padding: const EdgeInsets.all(8), child: AgentHint('Toplam ${page.total} kayıt')),
              );
            }
            final row = page.items[i];
            return Material(
              color: AppColors.surface(context),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                side: BorderSide(color: AppColors.border(context)),
              ),
              child: ListTile(
                dense: true,
                onTap: widget.onTap == null ? null : () => widget.onTap!(row),
                title: Text(widget.title(row), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                subtitle: Text(widget.subtitle(row), style: const TextStyle(fontSize: 12)),
                trailing: widget.delete != null
                    ? IconButton(
                        tooltip: 'Hafızadan sil',
                        icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.dangerRed),
                        onPressed: busy ? null : () => _delete(row),
                      )
                    : widget.badge?.call(row),
              ),
            );
          },
        );
      });
}

// ---------------------------------------------------------------------------
// Ham öneri / son onaylı değer karşılaştırması
// ---------------------------------------------------------------------------
const _fieldLabels = {
  'action': 'İşlem',
  'market_price': 'Piyasa fiyatı',
  'market_reference_price': 'Piyasa referansı',
  'current_price': 'Mevcut fiyat',
  'change_percentage': 'Değişim %',
  'buy_price': 'Alış fiyatı',
  'sell_price': 'Satış fiyatı',
  'sale_price': 'Onaylanan satış fiyatı',
  'suggested_sale_price': 'Önerilen satış fiyatı',
  'suggestion_mode': 'Öneri yöntemi',
  'old_buy_price': 'Eski alış',
  'new_buy_price': 'Yeni alış',
  'unit_cost': 'Birim maliyet',
  'base_cost': 'Maliyet esası',
  'margin_percent': 'Marj %',
  'confidence_score': 'Güven puanı',
  'match_type': 'Eşleşme türü',
  'matched_title': 'Eşleşen ilan',
  'source_url': 'Kaynak adres',
  'source_label': 'Kaynak',
  'reason_code': 'Neden',
  'part_name': 'Parça adı',
  'brand': 'Marka',
  'manufacturer_code': 'Üretici kodu',
  'oem_code': 'OEM',
  'oem_codes': 'OEM kodları',
  'category': 'Kategori',
  'compatible_vehicles': 'Uyumlu araçlar',
  'raw_name': 'Faturadaki ad',
  'supplier_code': 'Tedarikçi kodu',
  'part_id': 'Eşleşen ürün no',
  'spare_part_id': 'Stok kartı no',
  'pack_multiplier': 'Koli çarpanı',
  'vat_rate': 'KDV oranı',
  'discount_rates': 'İskonto',
  'quantity': 'Miktar',
  'unit': 'Birim',
  'unit_price': 'Birim fiyat',
};
const _hiddenFields = {'corrected_fields', 'approval_id', 'price_history_id'};

class _FeedbackDialog extends StatelessWidget {
  const _FeedbackDialog(this.row);

  final Json row;

  static String _text(Object? v) {
    if (v == null) return '-';
    if (v is List) return v.isEmpty ? '-' : v.join(', ');
    return '$v'.isEmpty ? '-' : '$v';
  }

  @override
  Widget build(BuildContext context) {
    final raw = jsonMap(row['raw_ai_output']);
    final last = jsonMap(row['user_final_output']);
    final corrected = {if (last['corrected_fields'] case final List f) ...f};
    final keys = {...raw.keys, ...last.keys}.difference(_hiddenFields);
    const head = TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5);
    Widget cell(String text, [TextStyle? style]) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Text(text, style: style ?? const TextStyle(fontSize: 12.5)),
        );
    return AlertDialog(
      title: Text('${agentLabels[row['agent_name']] ?? row['agent_name']} • '
          '${decisionLabels[row['decision']] ?? row['decision']}'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: keys.isEmpty
              ? const AgentHint('Bu kayıtta ayrıntı tutulmamış.')
              : Table(
                  columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(3), 2: FlexColumnWidth(3)},
                  border: TableBorder(horizontalInside: BorderSide(color: AppColors.border(context))),
                  children: [
                    TableRow(children: [
                      cell('Alan', head),
                      cell('Ajanın önerisi', head),
                      cell('Son onaylı değer', head),
                    ]),
                    for (final k in keys)
                      TableRow(
                        decoration: corrected.contains(k)
                            ? BoxDecoration(color: AppColors.warningAmber.withValues(alpha: 0.14))
                            : null,
                        children: [
                          cell(_fieldLabels[k] ?? k, head),
                          cell(_text(raw[k])),
                          cell(_text(last[k])),
                        ],
                      ),
                  ],
                ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat'))],
    );
  }
}
