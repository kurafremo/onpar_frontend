import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/erp_theme.dart';
import '../../models/barcode_candidate_model.dart';

/// "Bu barkod zaten kayıtlı" uyarısı.
class ExistingPartCard extends StatelessWidget {
  final ExistingPart part;
  final VoidCallback onOpen;
  final VoidCallback onAddStock;

  const ExistingPartCard({
    super.key,
    required this.part,
    required this.onOpen,
    required this.onAddStock,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningAmber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.warningAmber),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: AppColors.warningAmber,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bu barkod zaten kayıtlı',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              part.name,
              ?part.brand,
              if (part.oemCode != null) 'OEM: ${part.oemCode}',
            ].join(' • '),
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textPrimary(context),
            ),
          ),
          Text(
            'Stok: ${part.stockQuantity} adet • Raf: ${part.location ?? '-'}',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: onAddStock,
                icon: const Icon(Icons.add_box_outlined, size: 16),
                label: const Text('Stok ekle'),
              ),
              OutlinedButton.icon(
                onPressed: onOpen,
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Mevcut ürüne git'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Sıralı aday kartları. Form yalnız kullanıcı bir düğmeye basınca değişir.
class BarcodeCandidatePanel extends StatelessWidget {
  final BarcodeResolution resolution;
  final int? selectedRank;
  final ValueChanged<BarcodeCandidate> onFill;
  final VoidCallback? onNext;
  final VoidCallback? onUndo;
  final VoidCallback onSearchWeb;
  final ValueChanged<String> onOpenSource;

  const BarcodeCandidatePanel({
    super.key,
    required this.resolution,
    required this.selectedRank,
    required this.onFill,
    required this.onNext,
    required this.onUndo,
    required this.onSearchWeb,
    required this.onOpenSource,
  });

  @override
  Widget build(BuildContext context) {
    final candidates = resolution.candidates;
    final notes = <String>{?resolution.barcodeMessage, ?resolution.warning};
    if (resolution.existingPart != null) {
      // Uyarı kartı zaten üstte; mükerrer ürün için aday aranmaz.
      notes.remove(resolution.warning);
    } else if (candidates.isEmpty && notes.isEmpty) {
      notes.add('Aday bulunamadı; alanları elle doldurun.');
    }
    final canSearchWeb =
        !resolution.webSearched && resolution.existingPart == null;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final note in notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 14,
                    color: AppColors.warningAmber,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(note, style: const TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            ),
          if (candidates.isNotEmpty || canSearchWeb)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (candidates.isNotEmpty) ...[
                  OutlinedButton.icon(
                    onPressed: onNext,
                    icon: const Icon(Icons.skip_next_rounded, size: 16),
                    label: const Text('Sıradaki Aday'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onUndo,
                    icon: const Icon(Icons.undo_rounded, size: 16),
                    label: const Text('Geri Al'),
                  ),
                ],
                if (canSearchWeb)
                  TextButton.icon(
                    onPressed: onSearchWeb,
                    icon: const Icon(Icons.travel_explore_rounded, size: 16),
                    label: const Text('Webde de ara'),
                  ),
              ],
            ),
          for (final c in candidates)
            _CandidateCard(
              candidate: c,
              selected: c.rank == selectedRank,
              onFill: () => onFill(c),
              onOpenSource: onOpenSource,
            ),
        ],
      ),
    );
  }
}

class _CandidateCard extends StatelessWidget {
  final BarcodeCandidate candidate;
  final bool selected;
  final VoidCallback onFill;
  final ValueChanged<String> onOpenSource;

  const _CandidateCard({
    required this.candidate,
    required this.selected,
    required this.onFill,
    required this.onOpenSource,
  });

  @override
  Widget build(BuildContext context) {
    final c = candidate;
    final scoreColor = c.confidenceScore >= 80
        ? AppColors.successGreen
        : c.confidenceScore >= 55
        ? AppColors.warningAmber
        : AppColors.dangerRed;
    final secondary = TextStyle(
      fontSize: 11.5,
      color: AppColors.textSecondary(context),
    );
    final url = c.sourceUrl;

    return Container(
      key: ValueKey('barcode_candidate_${c.rank}'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(
          color: selected ? AppColors.successGreen : AppColors.border(context),
          width: selected ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                '${c.rank}. Aday • %${c.confidenceScore}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                  color: scoreColor,
                ),
              ),
              ElevatedButton.icon(
                onPressed: onFill,
                icon: Icon(
                  selected ? Icons.check_rounded : Icons.edit_note_rounded,
                  size: 16,
                ),
                label: const Text('Bu Bilgilerle Doldur'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [c.partName, ?c.brand, ?c.category].join(' • '),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: AppColors.textPrimary(context),
            ),
          ),
          if (c.oemCodes.isNotEmpty)
            Text('OEM: ${c.oemCodes.join(', ')}', style: secondary),
          if (c.manufacturerCode != null)
            Text('Üretici kodu: ${c.manufacturerCode}', style: secondary),
          if (c.compatibleVehicles.isNotEmpty)
            Text(
              'Araçlar: ${c.compatibleVehicles.join(', ')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: secondary,
            ),
          if (c.matchReason != null)
            Text('Neden: ${c.matchReason}', style: secondary),
          if (c.sourceLabel != null)
            InkWell(
              onTap: url == null ? null : () => onOpenSource(url),
              child: Text(
                'Kaynak: ${c.sourceLabel}',
                style: secondary.copyWith(
                  color: url == null ? null : AppColors.accentBlue,
                  decoration: url == null ? null : TextDecoration.underline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
