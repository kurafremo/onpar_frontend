import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../models/pending_approval_model.dart';
import '../models/spare_part_model.dart';
import '../repositories/erp_admin_repository.dart';
import 'edit_part_page.dart';

final _tl = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

double? _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

String _money(Object? v) {
  final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return d == null ? '-' : _tl.format(d);
}

String _tierLabel(String t) => switch (t) {
      'SITES' => 'Yerli siteler',
      'GEMINI_GROUNDING' => 'Google (Gemini) arama',
      'DDGS' => 'DuckDuckGo',
      'SEARX_SERPER' => 'Ek arama',
      'MULTI_TIER' => 'Çok katmanlı ajan',
      'SITE_JSONLD' || 'VERIFIED_JSONLD' => 'Doğrulanmış site (JSON-LD)',
      'DDGS_JSONLD' => 'DuckDuckGo + JSON-LD',
      'OPTIONAL_JSONLD' => 'Ek arama + JSON-LD',
      'SUPPLIER_LIST' => 'Toptancı listesi',
      _ => t,
    };

/// Eşleşme tipi rengi: Birebir / Muadil / Toptancı / Bulunamadı.
Color matchTypeColor(String? type) => switch (type) {
      'EXACT' => AppColors.successGreen,
      'EQUIVALENT' => AppColors.accentBlue,
      'SUPPLIER_LIST' => AppColors.energeticOrange,
      _ => AppColors.warningAmber,
    };

String matchTypeLabel(String? type, [Object? label]) {
  final l = (label ?? '').toString();
  if (l.isNotEmpty) return l;
  return switch (type) {
    'EXACT' => 'Birebir Eşleşme',
    'EQUIVALENT' => 'Muadil Referans',
    'SUPPLIER_LIST' => 'Toptancı Listesi',
    _ => 'Bulunamadı',
  };
}

/// Bulunamayan ürün için tek tıkla "Parçayı Düzenle (OEM Ekle)".
Future<void> openEditPartForOem(
  BuildContext context,
  WidgetRef ref, {
  required int partId,
  String? hint,
}) async {
  try {
    final json = await ref.read(erpAdminRepositoryProvider).findSparePartJson(partId, hint: hint);
    if (!context.mounted) return;
    if (json == null) {
      AppSnackBar.showWarning(context, 'Parça bulunamadı (silinmiş olabilir).');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EditPartPage(part: SparePart.fromJson(json))),
    );
  } catch (e) {
    if (context.mounted) {
      AppSnackBar.showError(context, 'Parça açılamadı: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }
}

Future<void> _openUrl(BuildContext context, String? url) async {
  final uri = Uri.tryParse(url ?? '');
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return;
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    AppSnackBar.showError(context, 'Bağlantı açılamadı.');
  }
}

/// Onay satırındaki "N kaynak • Min / Medyan / Max" özeti — tıklayınca kaynak listesi açılır.
class PriceSourceSummary extends StatelessWidget {
  const PriceSourceSummary({super.key, required this.item, this.expanded = false});

  final PendingPriceApproval item;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: expanded ? 11.5 : 12, color: AppColors.textSecondary(context));
    if (!item.hasEvidence) {
      final site = item.sourceSite ?? '-';
      final url = item.sourceUrl;
      return InkWell(
        onTap: url == null || url.isEmpty ? null : () => _openUrl(context, url),
        child: Text(
          expanded ? 'Kaynak: $site' : site,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      );
    }
    final text = '${item.sourceCount} kaynak • '
        '${_money(item.minPrice)} / ${_money(item.medianPrice)} / ${_money(item.maxPrice)}';
    return Tooltip(
      message: 'Min / Medyan / Max — kaynakları görmek için tıklayın',
      child: InkWell(
        onTap: () => showPriceSourcesDialog(
          context,
          title: item.partName,
          oemCode: item.oemCode,
          minPrice: item.minPrice,
          medianPrice: item.medianPrice,
          maxPrice: item.maxPrice,
          sources: item.priceSources,
          tiers: item.tiersUsed,
          sparePartId: item.sparePartId,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.fact_check_outlined, size: 14, color: AppColors.accentBlue),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                text,
                maxLines: expanded ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(
                  color: AppColors.accentBlue,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kaynak listesi (tıklanabilir bağlantılar). [sparePartId] verilirse "Şimdi Fiyat Tara" da sunulur.
Future<void> showPriceSourcesDialog(
  BuildContext context, {
  required String title,
  String? oemCode,
  double? minPrice,
  double? medianPrice,
  double? maxPrice,
  required List<Map<String, dynamic>> sources,
  List<String> tiers = const [],
  int? sparePartId,
}) {
  return showDialog<void>(
    context: context,
    builder: (dCtx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 560,
        child: _ResearchBody(
          oemCode: oemCode,
          minPrice: minPrice,
          medianPrice: medianPrice,
          maxPrice: maxPrice,
          sources: sources,
          tiers: tiers,
        ),
      ),
      actions: [
        if (sparePartId != null && sparePartId > 0)
          Consumer(
            builder: (cCtx, ref, _) => TextButton.icon(
              icon: const Icon(Icons.travel_explore_rounded, size: 18),
              label: const Text('Şimdi Fiyat Tara'),
              onPressed: () {
                Navigator.pop(dCtx);
                runLivePriceResearch(context, ref, sparePartId: sparePartId, title: title);
              },
            ),
          ),
        FilledButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Kapat')),
      ],
    ),
  );
}

/// AppBar "Şimdi Fiyat Tara": OEM / marka / parça adı sorulur, canlı tarama yapılır.
Future<void> showManualPriceResearch(BuildContext context, WidgetRef ref) async {
  final oem = TextEditingController();
  final brand = TextEditingController();
  final name = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (dCtx) => AlertDialog(
      icon: const Icon(Icons.travel_explore_rounded, color: AppColors.accentBlue, size: 30),
      title: const Text('Şimdi Fiyat Tara'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: oem,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'OEM / Üretici Kodu', isDense: true),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: brand,
              decoration: const InputDecoration(labelText: 'Marka (opsiyonel)', isDense: true),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Parça Adı (opsiyonel)', isDense: true),
            ),
            const SizedBox(height: 8),
            const Text(
              'Sorgu merdiveni: Marka+OEM → Marka+Üretici Kodu → OEM+Parça Tipi. '
              'Google (Gemini) resmi arama + robots.txt izinli sitelerde doğrulama; '
              'ilanları LLM Hakem eler. Fiyat güncellenmez, yalnız rapor gösterilir.',
              style: TextStyle(fontSize: 11.5),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Vazgeç')),
        FilledButton.icon(
          onPressed: () {
            if (oem.text.trim().isEmpty && name.text.trim().isEmpty) {
              AppSnackBar.showWarning(dCtx, 'OEM kodu veya parça adı girin.');
              return;
            }
            Navigator.pop(dCtx, true);
          },
          icon: const Icon(Icons.search_rounded, size: 18),
          label: const Text('Tara'),
        ),
      ],
    ),
  );
  final o = oem.text.trim(), b = brand.text.trim(), n = name.text.trim();
  oem.dispose();
  brand.dispose();
  name.dispose();
  if (ok != true || !context.mounted) return;
  await runLivePriceResearch(
    context,
    ref,
    oemCode: o.isEmpty ? null : o,
    brand: b.isEmpty ? null : b,
    partName: n.isEmpty ? null : n,
    title: o.isNotEmpty ? o : n,
  );
}

/// Canlı fiyat araştırması + özet rapor diyaloğu (fiyatı DEĞİŞTİRMEZ).
Future<void> runLivePriceResearch(
  BuildContext context,
  WidgetRef ref, {
  int? sparePartId,
  String? oemCode,
  String? brand,
  String? partName,
  required String title,
}) async {
  final future = ref.read(erpAdminRepositoryProvider).researchPrice(
        sparePartId: sparePartId,
        oemCode: oemCode,
        brand: brand,
        partName: partName,
        forceRefresh: true,
      );
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dCtx) => AlertDialog(
      title: Text('Canlı Fiyat Raporu • $title'),
      content: SizedBox(
        width: 580,
        child: FutureBuilder<Map<String, dynamic>>(
          future: future,
          builder: (fCtx, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('Kaynaklar taranıyor… (en fazla ~2 dk)'),
                  ],
                ),
              );
            }
            if (snap.hasError) {
              return Text('Tarama başarısız: ${DioErrorHandler.getErrorMessage(snap.error!)}');
            }
            final r = snap.data!;
            final sources = (r['sources'] is List ? r['sources'] as List : const [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            final warnings = (r['warnings'] is List ? r['warnings'] as List : const [])
                .map((e) => e.toString())
                .toList();
            final change = _d(r['change_percent_vs_buy']);
            final ladder = (r['ladder'] is List ? r['ladder'] as List : const [])
                .whereType<Map>()
                .map((e) => 'Basamak ${e['step']}: ${e['label']} — "${e['query'] ?? ''}" '
                    '(${e['candidates'] ?? 0} ilan${e['exact'] != null ? ', ${e['exact']} birebir' : ''})')
                .toList();
            final judge = r['judge_summary'] is Map ? r['judge_summary'] as Map : const {};
            final supplier = r['supplier_reference'] is Map ? r['supplier_reference'] as Map : null;
            final equiv = r['equivalent_reference'] is Map ? r['equivalent_reference'] as Map : null;
            return _ResearchBody(
              matchType: r['match_type']?.toString(),
              matchLabel: r['match_label']?.toString(),
              reason: r['reason']?.toString(),
              oemCode: (r['oem_code'] ?? oemCode)?.toString(),
              minPrice: _d(r['min']),
              medianPrice: _d(r['median']),
              maxPrice: _d(r['max']),
              sources: sources,
              tiers: (r['tiers_used'] is List ? r['tiers_used'] as List : const [])
                  .map((e) => e.toString())
                  .toList(),
              header: [
                if (r['catalog_buy_price'] != null)
                  'Katalog alış: ${_money(r['catalog_buy_price'])}'
                      '${change != null ? '  •  Medyan farkı: ${change >= 0 ? '+' : ''}%${change.toStringAsFixed(1)}' : ''}',
                if (r['catalog_sell_price'] != null) 'Katalog satış: ${_money(r['catalog_sell_price'])}',
                if (r['raw_offer_count'] != null)
                  'Toplanan teklif: ${r['raw_offer_count']}  •  Elenen: ${r['rejected_offer_count'] ?? 0}'
                      '${r['duration_seconds'] != null ? '  •  ${r['duration_seconds']} sn' : ''}'
                      '${r['cached'] == true ? '  •  önbellek' : ''}',
                if (judge.isNotEmpty)
                  'Hakem (${r['judge_mode'] ?? '-'}): birebir ${judge['EXACT_MATCH'] ?? 0} • muadil ${judge['EQUIVALENT_OEM'] ?? 0}'
                      ' • set/koli ${judge['BUNDLE_OR_SET'] ?? 0} • uyumsuz ${judge['MISMATCH'] ?? 0}',
                if (equiv != null && equiv['median'] != null) 'Muadil referans medyanı: ${_money(equiv['median'])}',
                if (supplier != null)
                  'Toptancı listesi (${supplier['supplier_name'] ?? '-'}): ${_money(supplier['buy_price'])}',
                ...ladder,
              ],
              warnings: warnings,
            );
          },
        ),
      ),
      actions: [
        if (sparePartId != null && sparePartId > 0)
          TextButton.icon(
            icon: const Icon(Icons.edit_note_rounded, size: 18),
            label: const Text('Parçayı Düzenle (OEM Ekle)'),
            onPressed: () {
              Navigator.pop(dCtx);
              openEditPartForOem(context, ref, partId: sparePartId, hint: partName ?? title);
            },
          ),
        FilledButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Kapat')),
      ],
    ),
  );
}

/// Toplu tarama "Neden bulunamadı?" raporu.
Future<void> showScanReportDialog(
  BuildContext context,
  WidgetRef ref,
  List<Map<String, dynamic>> report,
) {
  final counts = <String, int>{};
  for (final r in report) {
    final t = (r['match_type'] ?? 'NOT_FOUND').toString();
    counts[t] = (counts[t] ?? 0) + 1;
  }
  return showDialog<void>(
    context: context,
    builder: (dCtx) => AlertDialog(
      title: Text('Tarama Raporu • ${report.length} ürün'),
      content: SizedBox(
        width: 720,
        height: 520,
        child: report.isEmpty
            ? const Center(child: Text('Henüz tarama raporu yok. Ajanı çalıştırın.'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final t in const ['EXACT', 'EQUIVALENT', 'SUPPLIER_LIST', 'NOT_FOUND'])
                        if ((counts[t] ?? 0) > 0)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: matchTypeColor(t).withValues(alpha: 0.12),
                            side: BorderSide(color: matchTypeColor(t).withValues(alpha: 0.4)),
                            label: Text('${matchTypeLabel(t)}: ${counts[t]}'),
                          ),
                    ],
                  ),
                  const Divider(height: 16),
                  Expanded(
                    child: ListView.separated(
                      itemCount: report.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) => _ScanReportRow(row: report[i], parentContext: context),
                    ),
                  ),
                ],
              ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Kapat'))],
    ),
  );
}

class _ScanReportRow extends ConsumerWidget {
  const _ScanReportRow({required this.row, required this.parentContext});

  final Map<String, dynamic> row;
  final BuildContext parentContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = (row['match_type'] ?? 'NOT_FOUND').toString();
    final color = matchTypeColor(type);
    final notFound = type == 'NOT_FOUND';
    final price = type == 'SUPPLIER_LIST' ? row['supplier_price'] : row['median'];
    final partId = row['part_id'] is num ? (row['part_id'] as num).toInt() : int.tryParse('${row['part_id']}');
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(notFound ? Icons.search_off_rounded : Icons.check_circle_outline_rounded, color: color, size: 20),
      title: Text(
        '${row['name'] ?? '-'}${(row['oem_code'] ?? '').toString().isNotEmpty ? '  •  ${row['oem_code']}' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        [
          matchTypeLabel(type, row['match_label']),
          if ((row['reason'] ?? '').toString().isNotEmpty) row['reason'].toString(),
          if (row['equivalent_median'] != null && type == 'EXACT') 'Muadil medyan: ${_money(row['equivalent_median'])}',
        ].join('  •  '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: notFound ? AppColors.warningAmber : null),
      ),
      trailing: notFound && partId != null
          ? TextButton.icon(
              icon: const Icon(Icons.edit_note_rounded, size: 18),
              label: const Text('Parçayı Düzenle (OEM Ekle)'),
              onPressed: () {
                Navigator.of(context).pop();
                openEditPartForOem(parentContext, ref, partId: partId, hint: row['name']?.toString());
              },
            )
          : Text(_money(price), style: TextStyle(fontWeight: FontWeight.w800, color: color)),
    );
  }
}

class _ResearchBody extends StatelessWidget {
  const _ResearchBody({
    this.matchType,
    this.matchLabel,
    this.reason,
    this.oemCode,
    this.minPrice,
    this.medianPrice,
    this.maxPrice,
    required this.sources,
    this.tiers = const [],
    this.header = const [],
    this.warnings = const [],
  });

  final String? matchType;
  final String? matchLabel;
  final String? reason;
  final String? oemCode;
  final double? minPrice;
  final double? medianPrice;
  final double? maxPrice;
  final List<Map<String, dynamic>> sources;
  final List<String> tiers;
  final List<String> header;
  final List<String> warnings;

  @override
  Widget build(BuildContext context) {
    final found = sources.isNotEmpty && medianPrice != null;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (oemCode != null && oemCode!.isNotEmpty)
            Text('OEM: $oemCode', style: const TextStyle(fontFamily: 'Consolas', fontWeight: FontWeight.w700)),
          if (matchType != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: matchTypeColor(matchType).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: matchTypeColor(matchType).withValues(alpha: 0.4)),
              ),
              child: Text(
                '${matchTypeLabel(matchType, matchLabel)}'
                '${(reason ?? '').isNotEmpty ? ' — $reason' : ''}',
                style: TextStyle(fontWeight: FontWeight.w700, color: matchTypeColor(matchType)),
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (!found)
            Text(
              (reason ?? '').isNotEmpty
                  ? 'Doğrulanabilir fiyat yok. Sebep: $reason'
                  : 'Doğrulanabilir fiyat bulunamadı. Kaynaksız tahmin gösterilmez.',
              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.warningAmber),
            )
          else
            Row(
              children: [
                _stat(context, 'Min', minPrice, AppColors.successGreen),
                _stat(context, 'Medyan', medianPrice, AppColors.energeticOrange),
                _stat(context, 'Max', maxPrice, AppColors.dangerRed),
              ],
            ),
          const SizedBox(height: 8),
          Text(
            '${sources.length} kaynak'
            '${tiers.isEmpty ? '' : '  •  Katmanlar: ${tiers.map(_tierLabel).join(' → ')}'}',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context)),
          ),
          for (final h in header)
            Text(h, style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context))),
          if (sources.isNotEmpty) const Divider(height: 18),
          for (final s in sources)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link_rounded, color: AppColors.accentBlue, size: 18),
              title: Text(
                (s['source_name'] ?? 'Kaynak').toString(),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                [
                  if ((s['title'] ?? '').toString().isNotEmpty) s['title'].toString(),
                  if ((s['tier'] ?? '').toString().isNotEmpty) _tierLabel(s['tier'].toString()),
                ].join('  •  '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                _money(s['price']),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              onTap: (s['url'] ?? '').toString().isEmpty ? null : () => _openUrl(context, s['url'].toString()),
            ),
          if (warnings.isNotEmpty) ...[
            const Divider(height: 18),
            for (final w in warnings.take(5))
              Text('• $w', style: const TextStyle(fontSize: 11.5, color: AppColors.warningAmber)),
          ],
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, String label, double? v, Color color) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: AppColors.textSecondary(context))),
            Text(_money(v), style: TextStyle(fontWeight: FontWeight.w800, color: color)),
          ],
        ),
      ),
    );
  }
}
