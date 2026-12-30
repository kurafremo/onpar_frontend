import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/spare_part_model.dart';
import '../providers/auth_provider.dart';
import '../providers/cart_provider.dart';
import '../providers/spare_part_provider.dart';
import 'edit_part_page.dart';
import 'new_sale_page.dart';
import '../../../core/navigation/shell_navigation.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/print_label_modal_sheet.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/snackbar_utils.dart';

class PartDetailPage extends ConsumerWidget {
  final SparePart part;

  const PartDetailPage({super.key, required this.part});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liveList = ref.watch(sparePartsProvider).value;
    final currentPart = (part.id != null && liveList != null)
        ? liveList.where((p) => p.id == part.id).firstOrNull ?? part
        : part;
    final isOutOfStock = currentPart.stockQuantity <= 0;
    final isCritical = !isOutOfStock &&
        currentPart.stockQuantity <= currentPart.criticalStockLevel;
    final isAdmin = ref.watch(authStateProvider)?.isAdmin ?? false;
    final currency = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Parça Stok Kartı'),
        actions: [
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Etiket Yazdır',
            onPressed: () =>
                PrintLabelBottomSheet.show(context, part: currentPart),
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Parçayı Düzenle',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => EditPartPage(part: currentPart),
                ),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              currentPart.name,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary(context),
                                letterSpacing: -0.25,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          ErpStatusBadge(
                            label: isOutOfStock
                                ? 'Stok Tükendi'
                                : (isCritical ? 'Kritik Stok' : 'Stokta Var'),
                            color: isOutOfStock
                                ? AppColors.dangerRed
                                : (isCritical
                                    ? AppColors.warningAmber
                                    : AppColors.successGreen),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ErpCodePill(
                            text:
                                'Marka: ${currentPart.brand ?? "Belirtilmemiş"}',
                            icon: Icons.label_outline,
                          ),
                          ErpCodePill(
                            text: 'OEM: ${currentPart.oemCode ?? "-"}',
                            icon: Icons.tag_rounded,
                          ),
                          if (currentPart.barcode != null &&
                              currentPart.barcode!.isNotEmpty)
                            ErpCodePill(
                              text: 'Barkod: ${currentPart.barcode!}',
                              icon: Icons.qr_code_2_rounded,
                            ),
                          if (currentPart.location != null &&
                              currentPart.location!.isNotEmpty)
                            ErpCodePill(
                              text: 'Raf: ${currentPart.location!}',
                              icon: Icons.shelves,
                            ),
                        ],
                      ),
                      if (currentPart.compatibleVehicles.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Divider(color: AppColors.border(context)),
                        const SizedBox(height: 8),
                        Text(
                          'Uyumlu Araçlar: ${currentPart.compatibleVehicles.join(", ")}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _buildMetricCard(
                        context,
                        title: 'Mevcut Stok Miktarı',
                        value: '${currentPart.stockQuantity} Adet',
                        valueColor: isOutOfStock
                            ? AppColors.dangerRed
                            : (isCritical
                                ? AppColors.warningAmber
                                : AppColors.successGreen),
                        icon: Icons.inventory_2_outlined,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildMetricCard(
                        context,
                        title: 'Birim Satış Fiyatı',
                        value: currency.format(currentPart.sellPrice),
                        valueColor: AppColors.textPrimary(context),
                        icon: Icons.sell_outlined,
                      ),
                    ),
                  ],
                ),
                if (isAdmin) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface(context),
                      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                      border: Border.all(color: AppColors.border(context)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.account_balance_wallet_outlined,
                              size: 18,
                              color: AppColors.textSecondary(context),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Geliş (Alış) Fiyatı',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary(context),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          currency.format(currentPart.buyPrice),
                          style: ErpTheme.tabular(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (currentPart.supplierName != null &&
                    currentPart.supplierName!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.local_shipping_outlined,
                        size: 20,
                      ),
                      title: const Text(
                        'Tedarikçi Firma',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      subtitle: Text(
                        currentPart.supplierName!,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppColors.surface(context),
          border: Border(
            top: BorderSide(color: AppColors.border(context), width: 1),
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () =>
                      PrintLabelBottomSheet.show(context, part: currentPart),
                  icon: const Icon(Icons.print_outlined, size: 18),
                  label: const Text('Etiket Bas'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.successGreen,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: currentPart.stockQuantity <= 0
                          ? null
                          : () {
                              final cart = ref.read(cartProvider);
                              final currentQty = cart
                                  .where((i) => i.part.id == currentPart.id)
                                  .fold(0, (sum, i) => sum + i.quantity);
                              if (currentQty >= currentPart.stockQuantity) {
                                AppSnackBar.showWarning(
                                  context,
                                  'Stokta daha fazla ürün yok! (Mevcut: ${currentPart.stockQuantity} Adet)',
                                );
                                return;
                              }
                              ref
                                  .read(cartProvider.notifier)
                                  .addToCart(currentPart);
                              Navigator.push(
                                context,
                                shellPageRoute(
                                  ShellPage.pos,
                                  (context) => const NewSalePage(),
                                ),
                              );
                            },
                      icon: const Icon(
                        Icons.add_shopping_cart_rounded,
                        size: 18,
                      ),
                      label: const Text('Satış Yap (Sepete Ekle)'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricCard(
    BuildContext context, {
    required String title,
    required String value,
    required Color valueColor,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.textTertiary(context), size: 20),
          const SizedBox(height: 8),
          Text(
            title,
            style: TextStyle(
              color: AppColors.textTertiary(context),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: ErpTheme.tabular(
              color: valueColor,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
