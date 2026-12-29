import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/state_feedback_widget.dart';

const agentLabels = {
  'PRICING': 'Fiyat Ajanı',
  'BARCODE_OEM': 'Barkod / OEM',
  'INVOICE_PARSER': 'Fatura Okuma',
  'SALE_PRICE_SUGGESTION': 'Satış Fiyatı Önerisi',
};
const decisionLabels = {
  'APPROVED': 'Onaylandı',
  'CORRECTED': 'Düzeltildi',
  'REJECTED': 'Reddedildi',
  'NOT_FOUND': 'Fiyatsız',
};
const errorTypeLabels = {
  'ZERO_PRICE': 'Fiyatsız sonuç',
  'BOT_BLOCK': 'Bot engeli',
  'OUTLIER': 'Yüksek sapma',
  'WRONG_MATCH': 'Yanlış eşleşme',
  'NO_MATCH': 'Eşleşme yok',
  'WRONG_FIELD': 'Yanlış alan',
  'MISSING_FIELD': 'Eksik alan',
  'MISSED_LINE': 'Okunmayan satır',
};
const reasonLabels = {
  'NO_CODES': 'OEM / üretici kodu yok',
  'NO_LISTINGS': 'İlan bulunamadı',
  'ANCHOR_REJECTED': 'Alış fiyatına göre çok ucuz / pahalı',
  'JUDGE_REJECTED_ALL': 'İlanların tamamı yanlış parça / set',
  'BOT_BLOCK': 'Siteler erişimi engelledi',
  'LLM_UNAVAILABLE': 'Yapay zekâ servisi yanıt vermedi',
  'VALIDATION_REJECTED': 'Güvenlik kontrolü reddetti',
  'ERROR': 'Tarama hatası',
};
const judgeLabels = {
  'LLM': 'Yapay zekâ hakemi',
  'HEURISTIC': 'Kod eşleşmesi (yapay zekâsız)',
  'NONE': 'Değerlendirilecek ilan yok',
};
const listingLabels = {'BUNDLE_OR_SET': 'Set / koli', 'MISMATCH': 'Yanlış parça'};

final _money = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

int asInt(Object? v) => v is num ? v.toInt() : 0;

String percentText(Object? v) =>
    v is num ? '%${NumberFormat('0.#', 'tr_TR').format(v)}' : '-';

String moneyText(Object? v) {
  final n = v is num ? v : num.tryParse('$v');
  return n == null ? '-' : _money.format(n);
}

String dateText(Object? v) {
  final d = v is String ? DateTime.tryParse(v) : null;
  return d == null ? '-' : DateFormat('dd.MM.yyyy HH:mm').format(d.toLocal());
}

/// Boş değerleri atlayıp ` • ` ile birleştirir.
String joinText(Iterable<Object?> parts) =>
    parts.where((p) => p != null && '$p'.trim().isNotEmpty).join(' • ');

class AgentCard extends StatelessWidget {
  const AgentCard({super.key, required this.title, required this.child, this.icon, this.trailing});

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.surface(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
          side: BorderSide(color: AppColors.border(context)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: AppColors.textSecondary(context)),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary(context))),
                ),
                ?trailing,
              ]),
              const SizedBox(height: 10),
              child,
            ],
          ),
        ),
      );
}

/// Etiket solda, değer sağda tek satır.
class AgentStat extends StatelessWidget {
  const AgentStat(this.label, this.value, {super.key, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary(context))),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.right,
                style: ErpTheme.tabular(
                    fontSize: 13, fontWeight: FontWeight.w700, color: color ?? AppColors.textPrimary(context))),
          ),
        ]),
      );
}

class AgentHint extends StatelessWidget {
  const AgentHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary(context)));
}

/// 7 / 30 / 90 gün seçici.
class DaysSelector extends StatelessWidget {
  const DaysSelector({super.key, required this.days, required this.onChanged});

  final int days;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<int>(
        showSelectedIcon: false,
        segments: [for (final d in const [7, 30, 90]) ButtonSegment(value: d, label: Text('$d Gün'))],
        selected: {days},
        onSelectionChanged: (s) => onChanged(s.first),
      );
}

Future<bool> confirmAgentAction(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool danger = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: AppColors.dangerRed) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Tek seferlik yükleme: bekleme, hata (Türkçe + Tekrar Dene) ve veri durumları.
mixin AgentLoader<W extends StatefulWidget, T> on State<W> {
  T? data;
  Object? error;
  bool loading = true;
  bool busy = false;
  int _generation = 0;

  Future<T> fetch();

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final generation = ++_generation; // eski dönemin geç gelen yanıtı yenisini ezmesin
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await fetch();
      if (mounted && generation == _generation) setState(() => data = result);
    } catch (e) {
      if (mounted && generation == _generation) setState(() => error = e);
    } finally {
      if (mounted && generation == _generation) setState(() => loading = false);
    }
  }

  /// Yazma işlemi: çift tıklamayı engeller, sonucu bildirir, listeyi tazeler.
  Future<void> runAction(Future<String> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final message = await action();
      if (!mounted) return;
      AppSnackBar.showSuccess(context, message);
      await reload();
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, DioErrorHandler.getErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget buildLoaded(Widget Function(T data) builder) {
    if (error != null) return StateFeedbackWidget.error(error: error, onRetry: reload);
    final value = data;
    if (value == null) return const Center(child: CircularProgressIndicator());
    return Stack(children: [
      builder(value),
      if (loading || busy) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
    ]);
  }
}
