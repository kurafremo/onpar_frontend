import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../spare_parts/providers/auth_provider.dart';
import '../repositories/agent_control_repository.dart';
import 'agent_diagnostics_tab.dart';
import 'agent_memory_tab.dart';
import 'agent_ui.dart';

/// Ajan Kontrol Merkezi (yalnız Patron/Yönetici).
class AgentControlCenterPage extends ConsumerWidget {
  const AgentControlCenterPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAdmin = ref.watch(authStateProvider)?.isAdmin ?? false;
    if (!isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ajan Kontrol Merkezi')),
        body: StateFeedbackWidget.forbidden(),
      );
    }
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: AppColors.bg(context),
        appBar: AppBar(
          title: const Text('Ajan Kontrol Merkezi'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Genel Bakış'),
              Tab(text: 'Site Güvenliği'),
              Tab(text: 'Öğrenme Hafızası'),
              Tab(text: 'Sorun Teşhis & Bakım'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_OverviewTab(), _DomainsTab(), AgentMemoryTab(), AgentDiagnosticsTab()],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Genel Bakış
// ---------------------------------------------------------------------------
class _OverviewTab extends ConsumerStatefulWidget {
  const _OverviewTab();

  @override
  ConsumerState<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends ConsumerState<_OverviewTab> with AgentLoader<_OverviewTab, (Json, Json)> {
  int _days = 7;

  @override
  Future<(Json, Json)> fetch() async {
    final repo = ref.read(agentControlRepositoryProvider);
    final (metrics, diagnostics) = await (repo.metrics(_days), repo.diagnostics(_days)).wait.onError(
          // İki isteğin ortak hata zarfı yerine ilk gerçek hata gösterilir.
          (ParallelWaitError<(Json?, Json?), (AsyncError?, AsyncError?)> e, _) =>
              throw (e.errors.$1 ?? e.errors.$2)!.error,
        );
    return (jsonMap(metrics['agents']), jsonMap(diagnostics['schedule']));
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: DaysSelector(
              days: _days,
              onChanged: (d) {
                _days = d;
                reload();
              },
            ),
          ),
        ),
        Expanded(
          child: buildLoaded((d) {
            final (agents, schedule) = d;
            return LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 760;
              final width = wide ? (box.maxWidth - 44) / 2 : box.maxWidth - 32;
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Wrap(spacing: 12, runSpacing: 12, children: [
                  SizedBox(width: box.maxWidth - 32, child: _schedule(schedule)),
                  for (final key in agentLabels.keys)
                    SizedBox(width: width, child: _agent(key, jsonMap(agents[key]))),
                ]),
              );
            });
          }),
        ),
      ]);

  Widget _schedule(Json s) {
    final enabled = s['enabled'] == true;
    return AgentCard(
      title: 'Günlük Fiyat Taraması',
      icon: Icons.schedule_rounded,
      trailing: ErpStatusBadge(
        label: s['is_running'] == true ? 'ŞU AN TARIYOR' : (enabled ? 'AKTİF' : 'KAPALI'),
        color: enabled ? AppColors.successGreen : AppColors.dangerRed,
      ),
      child: Column(children: [
        AgentStat('Çalışma', enabled ? 'Günde ${s['runs_per_day'] ?? '-'} kez, saat ${s['time'] ?? '-'} (TSİ)' : '-'),
        AgentStat('Sıradaki tarama', dateText(s['next_run_time'])),
        AgentStat('Sunucu açıldığından beri son tarama', dateText(s['last_run_time'])),
      ]),
    );
  }

  Widget _agent(String key, Json a) {
    final (total, icon, stats) = switch (key) {
      'PRICING' => (
          asInt(a['total_feedback']),
          Icons.travel_explore_rounded,
          [
            AgentStat('Kullanıcı kararı', '${asInt(a['total_feedback'])}'),
            AgentStat('Geçerli öneri', percentText(a['valid_suggestion_rate'])),
            AgentStat('Onay oranı', percentText(a['approval_rate'])),
            AgentStat('Red oranı', percentText(a['rejection_rate'])),
          ]
        ),
      'BARCODE_OEM' => (
          asInt(a['total']),
          Icons.qr_code_scanner_rounded,
          [
            AgentStat('Kayıt', '${asInt(a['total'])}'),
            AgentStat('İlk aday tuttu', percentText(a['top1_hit_rate'])),
            AgentStat('Düzeltme oranı', percentText(a['correction_rate'])),
            AgentStat('Reddedilen', '${asInt(a['rejected'])}'),
          ]
        ),
      'INVOICE_PARSER' => (
          asInt(a['total_lines']),
          Icons.receipt_long_outlined,
          [
            AgentStat('Fatura satırı', '${asInt(a['total_lines'])}'),
            AgentStat('Otomatik eşleşme', percentText(a['auto_match_rate'])),
            AgentStat('Düzeltilen satır', '${asInt(a['corrected'])}'),
            AgentStat(
              'En sık düzeltilen',
              jsonList(a['most_corrected_fields']).take(2).map((f) => '${f['label']} (${f['count']})').join(', '),
            ),
          ]
        ),
      _ => (
          asInt(a['total_applied']) + asInt(a['dismissed']),
          Icons.sell_outlined,
          [
            AgentStat('Uygulanan fiyat', '${asInt(a['total_applied'])}'),
            AgentStat('Öneri elle değiştirildi', percentText(a['correction_rate'])),
            AgentStat('Kuyruktan çıkarılan', '${asInt(a['dismissed'])}'),
          ]
        ),
    };
    return AgentCard(
      title: agentLabels[key]!,
      icon: icon,
      child: total == 0 ? const AgentHint('Henüz yeterli veri yok') : Column(children: stats),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Site Güvenliği
// ---------------------------------------------------------------------------
class _DomainsTab extends ConsumerStatefulWidget {
  const _DomainsTab();

  @override
  ConsumerState<_DomainsTab> createState() => _DomainsTabState();
}

class _DomainsTabState extends ConsumerState<_DomainsTab> with AgentLoader<_DomainsTab, AgentPage> {
  AgentControlRepository get _repo => ref.read(agentControlRepositoryProvider);

  @override
  Future<AgentPage> fetch() => _repo.domains();

  Future<void> _resetCooldown(String domain) async {
    final ok = await confirmAgentAction(
      context,
      title: 'Soğuma kaldırılsın mı?',
      message: '$domain bot engeli verdiği için 24 saat bekletiliyor. Kaldırırsanız sonraki taramada yeniden denenir; '
          'site yine engellerse bekleme tekrar başlar.',
      action: 'Soğumayı Kaldır',
    );
    if (ok && mounted) await runAction(() => _repo.resetCooldown(domain));
  }

  Future<void> _resetScore(String domain) async {
    final ok = await confirmAgentAction(
      context,
      title: 'Puan sıfırlansın mı?',
      message: '$domain puanı 50\'ye döner. Geçmiş sayaçlar korunur; puan bundan sonraki sonuçlara göre yeniden oluşur.',
      action: 'Skoru Sıfırla',
    );
    if (ok && mounted) await runAction(() => _repo.resetScore(domain));
  }

  @override
  Widget build(BuildContext context) => buildLoaded((page) {
        if (page.items.isEmpty) {
          return StateFeedbackWidget.empty(
            icon: Icons.public_off_rounded,
            title: 'Henüz yeterli veri yok',
            message: 'İlk fiyat taramasından sonra denenen siteler burada listelenir.',
          );
        }
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: page.items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) => _card(page.items[i]),
          ),
        );
      });

  Widget _card(Json d) {
    final domain = '${d['domain']}';
    final score = d['reliability_score'] as num?;
    final cooling = d['in_cooldown'] == true;
    final blocks = asInt(d['bot_block_count']);
    final color = score == null
        ? AppColors.textTertiary(context)
        : (score >= 50 ? AppColors.successGreen : (score >= 30 ? AppColors.warningAmber : AppColors.dangerRed));
    return AgentCard(
      title: domain,
      icon: Icons.public_rounded,
      trailing: ErpStatusBadge(label: 'PUAN ${score?.toStringAsFixed(0) ?? '-'}', color: color, showDot: false),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (cooling || blocks > 0) ...[
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (blocks > 0)
              ErpStatusBadge(label: 'BOT ENGELİ: $blocks', color: AppColors.dangerRed, icon: Icons.block_rounded),
            if (cooling)
              ErpStatusBadge(
                label: 'SOĞUMADA: ${dateText(d['cooldown_until'])}',
                color: AppColors.warningAmber,
                icon: Icons.hourglass_bottom_rounded,
              ),
          ]),
          const SizedBox(height: 8),
        ],
        AgentHint(joinText([
          'Deneme ${asInt(d['total_attempts'])}',
          'Fiyat bulundu ${asInt(d['valid_price_count'])}',
          'Boş ${asInt(d['zero_or_empty_count'])}',
          'Onay ${asInt(d['approved_count'])}',
          'Red ${asInt(d['rejected_count'])}',
          'Son kontrol ${dateText(d['last_checked_at'])}',
        ])),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          if (cooling)
            OutlinedButton.icon(
              onPressed: busy ? null : () => _resetCooldown(domain),
              icon: const Icon(Icons.lock_open_rounded, size: 16),
              label: const Text('Soğumayı Kaldır'),
            ),
          OutlinedButton.icon(
            onPressed: busy ? null : () => _resetScore(domain),
            icon: const Icon(Icons.restart_alt_rounded, size: 16),
            label: const Text('Skoru Sıfırla'),
          ),
        ]),
      ]),
    );
  }
}
