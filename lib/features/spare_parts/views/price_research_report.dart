import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../models/pending_approval_model.dart';
import '../repositories/erp_admin_repository.dart';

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
      _ => t,
    };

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
              'Yerli siteler → Google (Gemini) arama → DuckDuckGo sırasıyla taranır; '
              'kaynaksız fiyat kabul edilmez. Fiyat güncellenmez, yalnız rapor gösterilir.',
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
            return _ResearchBody(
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
              ],
              warnings: warnings,
            );
          },
        ),
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Kapat')),
      ],
    ),
  );
}

class _ResearchBody extends StatelessWidget {
  const _ResearchBody({
    this.oemCode,
    this.minPrice,
    this.medianPrice,
    this.maxPrice,
    required this.sources,
    this.tiers = const [],
    this.header = const [],
    this.warnings = const [],
  });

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
          const SizedBox(height: 8),
          if (!found)
            const Text(
              'Doğrulanabilir fiyat bulunamadı. Kaynaksız tahmin gösterilmez.',
              style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.warningAmber),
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
