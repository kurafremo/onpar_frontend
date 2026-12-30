// lib/features/spare_parts/views/app_drawer.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../agents/views/agent_control_center_page.dart';
import '../providers/auth_provider.dart';
import '../providers/spare_part_provider.dart';

import 'suppliers_page.dart';
import 'add_supplier_page.dart';
import 'ai_report_page.dart';
import 'audit_logs_page.dart';
import 'sales_ledger_page.dart';
import 'part_list_page.dart';
import 'critical_stock_page.dart';
import 'settings_page.dart';
import 'customers_page.dart';
import 'price_approvals_page.dart';
import 'purchase_invoices_page.dart';
import 'sale_price_queue_page.dart';
import '../repositories/sale_price_queue_repository.dart';
import '../../toros/views/new_work_order_page.dart';
import '../../toros/views/toros_customers_page.dart';
import '../../toros/views/toros_vehicles_page.dart';

import '../../../core/navigation/shell_navigation.dart';
import '../../../core/widgets/barcode_action_bottom_sheet.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/widgets/erp_command_palette.dart';

/// Mobil / Dar Ekran Kurumsal Rol Bazlı Yan Menü (RBAC Drawer)
class AppDrawer extends ConsumerWidget {
  const AppDrawer({super.key});

  void _showLogoutDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.logout_rounded, color: AppColors.dangerRed, size: 20),
            SizedBox(width: 8),
            Text('Oturumu Kapat'),
          ],
        ),
        content: const Text(
          'On-Par ERP oturumunuz kapatılacaktır. Onaylıyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('İptal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.pop(context);
              ref.read(authStateProvider.notifier).logout();
              ref.invalidate(salesDataVersionProvider);
            },
            child: const Text('Çıkış Yap'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider);
    final activeModule = ref.watch(activeModuleProvider);

    final isAdmin = user?.isAdmin ?? false;
    final canAccessOnPar = user?.canAccessOnPar ?? false;
    final canAccessToros = user?.canAccessToros ?? false;

    final Color badgeColor = isAdmin
        ? AppColors.energeticOrange
        : (user?.isMechanic ?? false)
            ? AppColors.warningAmber
            : AppColors.successGreen;

    return Drawer(
      backgroundColor: AppColors.surface(context),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.only(
              top: 48,
              bottom: 18,
              left: 18,
              right: 18,
            ),
            decoration: const BoxDecoration(
              color: AppColors.corporateNavy,
              border: Border(
                bottom: BorderSide(color: Color(0xFF1E293B), width: 1),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.energeticOrange.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    border: Border.all(
                      color: AppColors.energeticOrange.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Icon(
                    user?.isMechanic == true
                        ? Icons.handyman_rounded
                        : Icons.person_outline_rounded,
                    color: AppColors.energeticOrange,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.username ?? 'Kullanıcı',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: badgeColor.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          user?.roleBadgeLabel ?? 'PERSONEL',
                          style: TextStyle(
                            color: badgeColor,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Hızlı Arama Butonu
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                ErpCommandPaletteDialog.show(context);
              },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(38),
                alignment: Alignment.centerLeft,
                backgroundColor: AppColors.bg(context),
              ),
              icon: Icon(
                Icons.search_rounded,
                size: 17,
                color: AppColors.textTertiary(context),
              ),
              label: Text(
                'Hızlı Plaka / OEM / Cari Ara',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                if (isAdmin) ...[
                  _buildMenuItem(
                    context,
                    'Patron Yönetim Paneli',
                    Icons.space_dashboard_outlined,
                    () {
                      Navigator.pop(context);
                      ref
                          .read(activeModuleProvider.notifier)
                          .switchModule(ActiveErpModule.executive);
                    },
                    isActive: activeModule == ActiveErpModule.executive,
                  ),
                  Divider(height: 16, color: AppColors.border(context)),
                ],

                if (canAccessToros) ...[
                  _buildSectionTitle(context, 'TOROS TAMİRHANE & SERVİS'),
                  _buildMenuItem(
                    context,
                    'Servis & İş Emirleri Paneli',
                    Icons.car_repair_outlined,
                    () {
                      Navigator.pop(context);
                      if (isAdmin) {
                        ref
                            .read(activeModuleProvider.notifier)
                            .switchModule(ActiveErpModule.toros);
                      }
                    },
                    isActive: activeModule == ActiveErpModule.toros,
                  ),
                  _buildMenuItem(
                    context,
                    'Yeni İş Emri (Araç Kabul)',
                    Icons.add_task_rounded,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const NewWorkOrderPage(),
                        ),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    'Servis Müşterileri (Toros CRM)',
                    Icons.contacts_outlined,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const TorosCustomersPage(),
                        ),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    'Araçlar & Servis Geçmişi',
                    Icons.directions_car_outlined,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const TorosVehiclesPage(),
                        ),
                      );
                    },
                  ),
                  if (canAccessOnPar)
                    Divider(height: 16, color: AppColors.border(context)),
                ],

                if (canAccessOnPar) ...[
                  _buildSectionTitle(context, 'ONPAR YEDEK PARÇA & SATIŞ'),
                  if (isAdmin)
                    _buildMenuItem(
                      context,
                      'OnPar Ana Panel',
                      Icons.dashboard_outlined,
                      () {
                        Navigator.pop(context);
                        ref
                            .read(activeModuleProvider.notifier)
                            .switchModule(ActiveErpModule.onPar);
                        // Son açık sekme (Katalog/POS) değil, ana sayfa gelsin.
                        ref.read(shellNavigationProvider.notifier).popAllToRoot();
                        ref.read(activeBottomTabIndexProvider.notifier).setTab(0);
                      },
                      isActive: activeModule == ActiveErpModule.onPar,
                    ),
                  if (isAdmin)
                    _buildMenuItem(
                      context,
                      'Fatura İçe Aktarma',
                      Icons.receipt_long_outlined,
                      () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const PurchaseInvoicesPage(),
                          ),
                        );
                      },
                    ),
                  if (isAdmin)
                    _buildMenuItem(
                      context,
                      'Fiyat Onay Masası',
                      Icons.verified_outlined,
                      () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const PriceApprovalsPage(),
                          ),
                        );
                      },
                    ),
                  if (isAdmin)
                    _buildMenuItem(
                      context,
                      'Satış Fiyatı Güncelleme',
                      Icons.sell_outlined,
                      () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const SalePriceQueuePage(),
                          ),
                        );
                      },
                      badgeCount: ref.watch(salePriceQueueCountProvider).value ?? 0,
                    ),
                  _buildMenuItem(
                    context,
                    'Yedek Parçalar (Katalog)',
                    Icons.inventory_2_outlined,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const PartsListPage(),
                        ),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    'Kritik Stok Uyarıları',
                    Icons.warning_amber_rounded,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const CriticalStockPage(),
                        ),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    'Satış Defteri / POS',
                    Icons.receipt_long_outlined,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const SalesLedgerPage(),
                        ),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    'Müşterilerim (Veresiye)',
                    Icons.people_outline_rounded,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => CustomersPage(),
                        ),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    'Tedarikçilerim',
                    Icons.local_shipping_outlined,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const SuppliersPage(),
                        ),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    'Yeni Tedarikçi Ekle',
                    Icons.add_business_outlined,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const AddSupplierPage(),
                        ),
                      );
                    },
                  ),
                ],

                Divider(height: 16, color: AppColors.border(context)),

                if (isAdmin) ...[
                  _buildMenuItem(
                    context,
                    'Ajan Kontrol Merkezi',
                    Icons.smart_toy_outlined,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const AgentControlCenterPage(),
                        ),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    'Analitik Raporlar',
                    Icons.insights_rounded,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const AiReportPage(),
                        ),
                      );
                    },
                  ),
                  _buildMenuItem(
                    context,
                    'Personel İşlem Kayıtları',
                    Icons.policy_outlined,
                    () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const AuditLogsPage(),
                        ),
                      );
                    },
                  ),
                ],
                _buildMenuItem(
                  context,
                  'Sistem Ayarları',
                  Icons.settings_outlined,
                  () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const SettingsPage(),
                      ),
                    );
                  },
                ),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 18),
                  secondary: Icon(
                    ref.watch(themeModeProvider) == ThemeMode.dark
                        ? Icons.dark_mode_outlined
                        : Icons.light_mode_outlined,
                    color: AppColors.energeticOrange,
                    size: 20,
                  ),
                  title: Text(
                    'Koyu Tema',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  value: ref.watch(themeModeProvider) == ThemeMode.dark,
                  onChanged: (_) =>
                      ref.read(themeModeProvider.notifier).toggleTheme(),
                ),
              ],
            ),
          ),

          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: AppColors.border(context), width: 1),
              ),
            ),
            child: Column(
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.dangerRed,
                    backgroundColor: AppColors.dangerRed.withValues(alpha: 0.06),
                    minimumSize: const Size.fromHeight(42),
                    side: BorderSide(
                      color: AppColors.dangerRed.withValues(alpha: 0.35),
                    ),
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text(
                    'Oturumu Kapat',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  onPressed: () => _showLogoutDialog(context, ref),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'v$kCurrentAppVersion Enterprise',
                      style: ErpTheme.tabular(
                        color: AppColors.textTertiary(context),
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      'On-Par & Toros ERP',
                      style: TextStyle(
                        color: AppColors.textTertiary(context),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: AppColors.textTertiary(context),
          letterSpacing: 0.7,
        ),
      ),
    );
  }

  Widget _buildMenuItem(
    BuildContext context,
    String title,
    IconData icon,
    VoidCallback onTap, {
    bool isActive = false,
    int badgeCount = 0,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
        ),
        tileColor: isActive
            ? AppColors.energeticOrange.withValues(alpha: 0.10)
            : Colors.transparent,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        leading: Icon(
          icon,
          color: isActive
              ? AppColors.energeticOrange
              : AppColors.textSecondary(context),
          size: 20,
        ),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
            color: AppColors.textPrimary(context),
          ),
        ),
        trailing: badgeCount > 0
            ? Badge(label: Text(badgeCount > 99 ? '99+' : '$badgeCount'), backgroundColor: AppColors.accentBlue)
            : Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textTertiary(context),
                size: 18,
              ),
        onTap: onTap,
      ),
    );
  }
}
