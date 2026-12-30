import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/csv_export_service.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../spare_parts/providers/price_approvals_provider.dart';
import '../repositories/agent_control_repository.dart';
import 'agent_ui.dart';

/// Raporu diske yazan işlev; testte sahtesi verilir.
final diagnosticsReportSaverProvider = Provider<Future<void> Function(BuildContext, String, String)>(
  (ref) => (context, fileName, json) => CsvExportService.saveBytesAndNotify(
        context,
        fileName: fileName,
        bytes: utf8.encode(json),
        label: 'Teşhis raporu',
      ),
);

/// 4. Sorun Teşhis & Bakım.
class AgentDiagnosticsTab extends ConsumerStatefulWidget {
  const AgentDiagnosticsTab({super.key});

  @override
  ConsumerState<AgentDiagnosticsTab> createState() => _AgentDiagnosticsTabState();
}

class _AgentDiagnosticsTabState extends ConsumerState<AgentDiagnosticsTab>
    with AgentLoader<AgentDiagnosticsTab, Json> {
  int _days = 7;
  String? _oemIssue;
  bool _exporting = false;

  @override
  Future<Json> fetch() => ref.read(agentControlRepositoryProvider).diagnostics(_days);

  /// Seçili dönemin raporunu bir kez indirir, sonra kopyalama / kaydetme seçimini sorar.
  Future<void> _export() async {
    if (_exporting) return;
    final days = _days;
    setState(() => _exporting = true);
    try {
      final report = await ref.read(agentControlRepositoryProvider).diagnosticsExport(days);
      if (!mounted) return;
      final text = const JsonEncoder.withIndent('  ').convert(report);
      final save = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Teşhis raporu hazır • Son $days gün'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Text('${asInt(jsonMap(report['not_found'])['total'])} bulunamayan ürün, '
                '${asInt(jsonMap(report['domain_reliability'])['total'])} site, '
                '${asInt(jsonMap(report['oem_warnings'])['total_items'])} OEM uyarısı. '
                'Şifre, anahtar ve bağlantı adresi içermez.'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
            OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Kopyala')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('İndir')),
          ],
        ),
      );
      if (save == null || !mounted) return;
      if (save) {
        final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
        await ref.read(diagnosticsReportSaverProvider)(context, 'fiyat_ajani_teshis_${days}gun_$stamp.json', text);
      } else {
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) AppSnackBar.showSuccess(context, 'Teşhis raporu panoya kopyalandı.');
      }
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, DioErrorHandler.getErrorMessage(e));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DaysSelector(
                days: _days,
                onChanged: (d) {
                  _days = d;
                  reload();
                },
              ),
              OutlinedButton.icon(
                onPressed: _exporting ? null : _export,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Teşhis & Bulunamadı Raporu Kopyala / İndir (JSON)'),
              ),
            ],
          ),
        ),
        Expanded(
          child: buildLoaded((d) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final w in [
                    if (d['llm_circuit_open'] == true || asInt(d['llm_unavailable_count']) > 0) _llmWarning(d),
                    const _ZeroPriceCard(),
                    _distribution('Fiyat bulunamama nedenleri', d['reason_codes'], reasonLabels),
                    _distribution('Kullanıcı kararlarındaki hata türleri', d['error_types'], errorTypeLabels),
                    _distribution('İlanları değerlendiren hakem', d['judge_modes'], judgeLabels),
                    _evidence('Alış fiyatı sınırına takılan ilanlar', d['anchor_rejected']),
                    _evidence('Yanlış parça / set diye elenen ilanlar', d['rejected_samples']),
                    _oemWarnings(jsonMap(d['oem_warnings'])),
                  ])
                    Padding(padding: const EdgeInsets.only(bottom: 12), child: w),
                ],
              )),
        ),
      ]);

  Widget _llmWarning(Json d) => AgentCard(
        title: 'Yapay zekâ servisi yoğundu',
        icon: Icons.cloud_off_rounded,
        child: AgentHint(joinText([
          '${asInt(d['llm_unavailable_count'])} üründe yanıt alınamadı (503/504), yalnız kod eşleşmesi kullanıldı',
          if (d['llm_circuit_open'] == true) 'Şu an kısa süreli beklemede, kendiliğinden yeniden denenecek',
        ])),
      );

  Widget _distribution(String title, Object? raw, Map<String, String> labels) {
    final counts = jsonMap(raw);
    final total = counts.values.fold<int>(0, (sum, v) => sum + asInt(v));
    return AgentCard(
      title: title,
      child: total == 0
          ? const AgentHint('Henüz yeterli veri yok')
          : Column(children: [
              for (final e in counts.entries) ...[
                AgentStat(labels[e.key] ?? e.key, '${asInt(e.value)}'),
                LinearProgressIndicator(
                  value: asInt(e.value) / total,
                  minHeight: 4,
                  backgroundColor: AppColors.surfaceSubtle(context),
                ),
                const SizedBox(height: 4),
              ],
            ]),
    );
  }

  Widget _evidence(String title, Object? raw) {
    final rows = jsonList(raw);
    return AgentCard(
      title: title,
      child: rows.isEmpty
          ? const AgentHint('Örnek yok')
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(joinText([r['part_name'], moneyText(r['price']), r['source_name']]),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    AgentHint(joinText([r['title'], listingLabels[r['label']], r['reason']])),
                  ]),
                ),
            ]),
    );
  }

  Widget _oemWarnings(Json w) {
    final labels = jsonMap(w['labels']);
    final counts = jsonMap(w['counts']);
    final all = jsonList(w['items']);
    final rows = [
      for (final r in all)
        if (_oemIssue == null || (r['issues'] as List? ?? const []).contains(_oemIssue)) r,
    ];
    return AgentCard(
      title: 'OEM veri kirliliği uyarıları',
      icon: Icons.rule_rounded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const AgentHint('Bu kartlarda fiyat ajanı doğru ilanı bulmakta zorlanır. Düzeltme stok kartından yapılır.'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final e in counts.entries)
            FilterChip(
              label: Text('${labels[e.key] ?? e.key} (${asInt(e.value)})', style: const TextStyle(fontSize: 12)),
              selected: _oemIssue == e.key,
              onSelected: (on) => setState(() => _oemIssue = on ? e.key : null),
            ),
        ]),
        const SizedBox(height: 6),
        if (rows.isEmpty) const AgentHint('Uyarı yok'),
        for (final r in rows.take(50))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('#${r['part_id']} ${joinText([r['name'], r['brand']])}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              AgentHint(joinText([
                'OEM: ${'${r['oem_code'] ?? ''}'.trim().isEmpty ? '-' : r['oem_code']}',
                for (final i in r['issues'] as List? ?? const []) labels[i] ?? i,
                if (r['duplicate_part_ids'] case final List ids when ids.isNotEmpty)
                  'Diğer kartlar: ${ids.map((i) => '#$i').join(', ')}',
              ])),
            ]),
          ),
        if (rows.length > 50 || (_oemIssue == null && asInt(w['total_items']) > rows.length))
          AgentHint('İlk ${rows.length > 50 ? 50 : rows.length} kart gösteriliyor '
              '(toplam ${_oemIssue == null ? asInt(w['total_items']) : asInt(counts[_oemIssue])}).'),
      ]),
    );
  }
}

/// Mevcut `zero-price-cleanup` ucu: önce önizleme, sonra onaylı temizlik.
class _ZeroPriceCard extends ConsumerStatefulWidget {
  const _ZeroPriceCard();

  @override
  ConsumerState<_ZeroPriceCard> createState() => _ZeroPriceCardState();
}

class _ZeroPriceCardState extends ConsumerState<_ZeroPriceCard> {
  Json? _preview;
  bool _busy = false;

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

  Future<void> _load() async {
    final result = await ref.read(agentControlRepositoryProvider).previewZeroPrice();
    if (mounted) setState(() => _preview = result);
  }

  Future<void> _clean(int count) async {
    final ok = await confirmAgentAction(
      context,
      title: '$count kayıt temizlensin mi?',
      message: 'Fiyatı bulunamayan (0 TL) kayıtlar onay masasından kalkar ve "Reddedildi" olarak saklanır. '
          'Stok kartları ve fiyatlar değişmez. Bu işlem topluca geri alınamaz.',
      action: 'Temizle',
      danger: true,
    );
    if (!ok || !mounted) return;
    await _run(() async {
      final done = await ref.read(agentControlRepositoryProvider).cleanZeroPrice();
      if (!mounted) return;
      ref.invalidate(pendingApprovalsProvider);
      AppSnackBar.showSuccess(context, '$done adet 0 TL kaydı temizlendi.');
      await _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final count = asInt(preview?['count']);
    return AgentCard(
      title: '0 TL Kayıtlarını Önizle / Temizle',
      icon: Icons.cleaning_services_outlined,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AgentHint(preview == null
            ? 'Fiyatı bulunamayan açık onay kayıtlarını listeler. Önizleme hiçbir şeyi değiştirmez.'
            : (count == 0 ? 'Temizlenecek 0 TL kaydı yok.' : '$count adet 0 TL kaydı bulundu.')),
        for (final r in jsonList(preview?['items']).take(10)) AgentHint('▪ ${joinText([r['part_name'], r['oem_code']])}'),
        if (count > 10) AgentHint('… ve ${count - 10} kayıt daha'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          OutlinedButton(onPressed: _busy ? null : () => _run(_load), child: const Text('Önizle')),
          if (count > 0)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.dangerRed),
              onPressed: _busy ? null : () => _clean(count),
              child: const Text('Temizle'),
            ),
        ]),
      ]),
    );
  }
}
