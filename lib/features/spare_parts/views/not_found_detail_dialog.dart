import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../agents/repositories/agent_control_repository.dart' show Json, jsonList, jsonMap;
import '../../agents/views/agent_ui.dart';
import '../models/pending_approval_model.dart';

const legacyScanMessage = 'Bu kayıt eski taramadan kalma; detay üretilmemiş.';

const _judgeSummaryLabels = {
  'EXACT_MATCH': 'Birebir eşleşen',
  'EQUIVALENT_OEM': 'Muadil marka',
  'BUNDLE_OR_SET': 'Set / koli',
  'MISMATCH': 'Yanlış parça',
};
const _outcomeLabels = {
  'VALID': 'Fiyat okundu',
  'LISTED': 'Aramada listelendi',
  'EMPTY': 'Fiyat yok',
  'BLOCKED': 'Erişimi engelledi',
  'ERROR': 'Bağlantı hatası',
};

/// Onay masasındaki "Bulunamadı" satırının ürün bazlı teşhisi (sunucunun `scan_detail` alanı).
Future<void> showNotFoundDetailDialog(BuildContext context, PendingPriceApproval item) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Neden bulunamadı? • ${item.partName}', maxLines: 2, overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: 680,
          child: SingleChildScrollView(
            child: SelectionArea(child: _NotFoundDetail(item)),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Kapat'))],
      ),
    );

class _NotFoundDetail extends StatelessWidget {
  const _NotFoundDetail(this.item);

  final PendingPriceApproval item;

  @override
  Widget build(BuildContext context) {
    final d = item.scanDetail;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AgentHint(joinText([
          'OEM: ${(item.oemCode ?? '').trim().isEmpty ? '-' : item.oemCode}',
          if (item.createdAt != null) 'Tarama: ${dateText(item.createdAt!.toIso8601String())}',
        ])),
        if (d == null)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(legacyScanMessage, style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.warningAmber)),
          )
        else
          ..._sections(d),
      ],
    );
  }

  List<Widget> _sections(Json d) {
    final code = d['reason_code'];
    final ladder = jsonList(d['ladder']);
    final summary = jsonMap(d['judge_summary']);
    final domains = jsonMap(d['domain_outcomes']);
    return [
      _Section('Neden', [
        AgentStat('Neden kodu', code == null ? '-' : joinText([reasonLabels[code], code])),
        if (d['reason'] != null) AgentHint('${d['reason']}'),
      ]),
      _Section('Hakem', [
        AgentStat('Değerlendiren', judgeLabels[d['judge_mode']] ?? '${d['judge_mode'] ?? '-'}'),
        if (d['llm_unavailable'] == true) const AgentHint('Yapay zekâ servisi tarama sırasında yanıt vermedi (503/504).'),
        for (final e in summary.entries)
          if (asInt(e.value) > 0) AgentStat(_judgeSummaryLabels[e.key] ?? e.key, '${asInt(e.value)} ilan'),
      ]),
      _Section('Arama adımları', [
        if (ladder.isEmpty) const AgentHint('Bu taramada kaydedilmiş arama adımı yok.'),
        for (final s in ladder) ...[
          AgentStat('${s['step']}. ${s['label'] ?? ''}', '${asInt(s['candidates'])} aday'),
          Text('${s['query'] ?? '-'}', style: const TextStyle(fontFamily: 'Consolas', fontSize: 12.5)),
          if (asInt(s['noise_filtered']) > 0) AgentHint('${asInt(s['noise_filtered'])} alakasız ilan ayrıca elendi'),
        ],
      ]),
      _Section('Site sonuçları', [
        if (domains.isEmpty) const AgentHint('Denenen site yok.'),
        for (final e in domains.entries) AgentStat(e.key, _outcomeLabels[e.value] ?? '${e.value}'),
      ]),
      _Section('Alış fiyatı sınırına takılanlar', _rows(d['anchor_rejected'])),
      _Section('Elenen ilan örnekleri', _rows(d['rejected_samples'])),
    ];
  }

  List<Widget> _rows(Object? raw) {
    final rows = jsonList(raw);
    return [
      if (rows.isEmpty) const AgentHint('Yok'),
      for (final r in rows) ...[
        Text(joinText([moneyText(r['price']), r['source_name'], listingLabels[r['label']]]),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        AgentHint(joinText([r['title'], r['reason']])),
        const SizedBox(height: 4),
      ],
    ];
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.children);

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.textPrimary(context))),
          const Divider(height: 10),
          ...children,
        ]),
      );
}
