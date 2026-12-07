import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../constants/app_colors.dart';
import '../theme/erp_theme.dart';
import '../../features/spare_parts/models/spare_part_model.dart';
import 'erp_ui.dart';

class ProductCard extends StatelessWidget {
  final SparePart part;
  final VoidCallback? onTap;
  final VoidCallback? onQuickSale;
  final VoidCallback? onPrintLabel;

  /// Parça kartını düzenle (EditPartPage).
  final VoidCallback? onEdit;

  /// Parçayı sil / arşivle (yalnız yönetici; onay diyaloğunu çağıran taraf açar).
  final VoidCallback? onDelete;
  final bool showAdminPrice;

  const ProductCard({
    super.key,
    required this.part,
    this.onTap,
    this.onQuickSale,
    this.onPrintLabel,
    this.onEdit,
    this.onDelete,
    this.showAdminPrice = false,
  });

  @override
  Widget build(BuildContext context) {
    final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final bool isOutOfStock = part.stockQuantity <= 0;
    final bool isCritical =
        !isOutOfStock && part.stockQuantity <= part.criticalStockLevel;
    final String brandText =
        (part.brand != null && part.brand!.trim().isNotEmpty)
        ? part.brand!
        : 'Belirtilmemiş';

    final Color borderColor = isOutOfStock
        ? AppColors.dangerRed.withValues(alpha: 0.35)
        : (isCritical
              ? AppColors.warningAmber.withValues(alpha: 0.38)
              : AppColors.border(context));

    final Color statusColor = isOutOfStock
        ? AppColors.dangerRed
        : (isCritical ? AppColors.warningAmber : AppColors.successGreen);

    final String statusLabel = isOutOfStock
        ? 'Tükendi (0)'
        : (isCritical
              ? 'Kritik (${part.stockQuantity} Adet)'
              : 'Stok: ${part.stockQuantity} Adet');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: AppColors.surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        side: BorderSide(color: borderColor, width: 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      part.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                        height: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle(context),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: AppColors.border(context),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      brandText,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.qr_code_2_rounded,
                    size: 13,
                    color: AppColors.textTertiary(context),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'OEM: ${(part.oemCode != null && part.oemCode!.trim().isNotEmpty) ? part.oemCode! : "-"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ErpTheme.tabular(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        fontFamily: 'Consolas',
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                  if (part.location != null && part.location!.trim().isNotEmpty)
                    Text(
                      'Raf: ${part.location!}',
                      style: ErpTheme.tabular(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textTertiary(context),
                      ),
                    ),
                ],
              ),
              if (part.compatibleVehicles.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Uyumlu: ${part.compatibleVehicles.join(", ")}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textTertiary(context),
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: AppColors.border(context),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ErpStatusBadge(label: statusLabel, color: statusColor),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            currencyFormat.format(part.sellPrice),
                            style: ErpTheme.tabular(
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          if (showAdminPrice)
                            Text(
                              'Alış: ${currencyFormat.format(part.buyPrice)}',
                              style: ErpTheme.tabular(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textTertiary(context),
                              ),
                            ),
                        ],
                      ),
                      if (onPrintLabel != null) ...[
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: OutlinedButton(
                            onPressed: onPrintLabel,
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.zero,
                              side: BorderSide(
                                color: AppColors.border(context),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  ErpTheme.buttonRadius,
                                ),
                              ),
                            ),
                            child: Icon(
                              Icons.print_outlined,
                              color: AppColors.textSecondary(context),
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                      if (onQuickSale != null) ...[
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: OutlinedButton(
                            onPressed: onQuickSale,
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.zero,
                              side: BorderSide(
                                color: AppColors.energeticOrange.withValues(
                                  alpha: 0.45,
                                ),
                              ),
                              backgroundColor: AppColors.energeticOrange
                                  .withValues(alpha: 0.08),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  ErpTheme.buttonRadius,
                                ),
                              ),
                            ),
                            child: const Icon(
                              Icons.add_shopping_cart_rounded,
                              color: AppColors.energeticOrange,
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                      if (onEdit != null || onDelete != null) ...[
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: PopupMenuButton<String>(
                            tooltip: 'Diğer İşlemler',
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              Icons.more_vert_rounded,
                              size: 18,
                              color: AppColors.textSecondary(context),
                            ),
                            onSelected: (v) {
                              if (v == 'edit') onEdit?.call();
                              if (v == 'delete') onDelete?.call();
                            },
                            itemBuilder: (_) => [
                              if (onEdit != null)
                                const PopupMenuItem(
                                  value: 'edit',
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                    title: Text('Düzenle'),
                                  ),
                                ),
                              if (onDelete != null)
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: AppColors.dangerRed,
                                    ),
                                    title: Text(
                                      'Sil (Arşivle)',
                                      style: TextStyle(
                                        color: AppColors.dangerRed,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
