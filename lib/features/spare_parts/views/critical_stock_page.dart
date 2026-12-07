import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/print_label_modal_sheet.dart';
import '../../../core/widgets/product_card.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../models/spare_part_model.dart';
import '../providers/auth_provider.dart';
import '../providers/spare_part_provider.dart';
import 'part_detail_page.dart';

class CriticalStockPage extends ConsumerWidget {
  const CriticalStockPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final partsAsync = ref.watch(criticalSparePartsProvider);
    final isAdmin = ref.watch(authStateProvider)?.isAdmin ?? false;
    final isWide = MediaQuery.sizeOf(context).width >= 860;
    final currency = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Kritik & Tükenen Stoklar'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Listeyi Yenile',
            onPressed: () => ref.invalidate(criticalSparePartsProvider),
          ),
        ],
      ),
      body: partsAsync.when(
        data: (parts) {
          final criticalParts = [...parts]
            ..sort((a, b) => a.stockQuantity.compareTo(b.stockQuantity));

          if (criticalParts.isEmpty) {
            return StateFeedbackWidget.empty(
              icon: Icons.check_circle_outline_rounded,
              title: 'Kritik Seviyede Stok Yok',
              message: 'Tüm stok kalemleri belirlenen minimum eşiğin üzerinde.',
            );
          }

          if (isWide) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: ErpDataTable<SparePart>(
                items: criticalParts,
                onRowTap: (part) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => PartDetailPage(part: part)),
                ),
                columns: [
                  const ErpTableColumn(label: 'OEM / Barkod', fixedWidth: 164),
                  const ErpTableColumn(label: 'Parça Adı', flex: 4),
                  const ErpTableColumn(label: 'Marka', flex: 2),
                  const ErpTableColumn(label: 'Raf', fixedWidth: 90),
                  const ErpTableColumn(
                    label: 'Kritik Eşik',
                    fixedWidth: 100,
                    alignment: Alignment.centerRight,
                  ),
                  const ErpTableColumn(
                    label: 'Mevcut Stok',
                    fixedWidth: 136,
                    alignment: Alignment.centerRight,
                  ),
                  if (isAdmin)
                    const ErpTableColumn(
                      label: 'Alış (₺)',
                      fixedWidth: 116,
                      alignment: Alignment.centerRight,
                    ),
                  const ErpTableColumn(
                    label: 'Satış (₺)',
                    fixedWidth: 116,
                    alignment: Alignment.centerRight,
                  ),
                ],
                rowBuilder: (ctx, part, _) {
                  final isOut = part.stockQuantity <= 0;
                  return [
                    ErpCodePill(
                      text: part.oemCode?.isNotEmpty == true
                          ? part.oemCode!
                          : (part.barcode ?? '-'),
                    ),
                    Text(
                      part.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(ctx),
                      ),
                    ),
                    Text(
                      part.brand ?? '-',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary(ctx),
                      ),
                    ),
                    Text(
                      part.location ?? '-',
                      style: ErpTheme.tabular(
                        fontSize: 12,
                        color: AppColors.textSecondary(ctx),
                      ),
                    ),
                    Text(
                      '${part.criticalStockLevel} Adet',
                      style: ErpTheme.tabular(
                        fontSize: 12,
                        color: AppColors.textTertiary(ctx),
                      ),
                    ),
                    ErpStatusBadge(
                      label: isOut
                          ? 'TÜKENDİ (0)'
                          : 'Kritik (${part.stockQuantity})',
                      color: isOut
                          ? AppColors.dangerRed
                          : AppColors.warningAmber,
                    ),
                    if (isAdmin)
                      Text(
                        currency.format(part.buyPrice),
                        style: ErpTheme.tabular(
                          fontSize: 12.5,
                          color: AppColors.textSecondary(ctx),
                        ),
                      ),
                    Text(
                      currency.format(part.sellPrice),
                      style: ErpTheme.tabular(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(ctx),
                      ),
                    ),
                  ];
                },
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(14),
            itemCount: criticalParts.length,
            itemBuilder: (context, index) {
              final part = criticalParts[index];
              return ProductCard(
                part: part,
                showAdminPrice: isAdmin,
                onPrintLabel: () =>
                    PrintLabelBottomSheet.show(context, part: part),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => PartDetailPage(part: part)),
                ),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => StateFeedbackWidget.error(
          error: e,
          onRetry: () => ref.invalidate(criticalSparePartsProvider),
        ),
      ),
    );
  }
}
