import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_colors.dart';
import '../services/app_update_service.dart';
import '../theme/erp_theme.dart';
import '../theme/theme_provider.dart';
import '../../features/agents/views/agent_control_center_page.dart';
import '../../features/spare_parts/providers/auth_provider.dart';
import '../../features/spare_parts/providers/price_approvals_provider.dart';
import '../../features/spare_parts/providers/spare_part_provider.dart';
import '../../features/spare_parts/views/add_supplier_page.dart';
import '../../features/spare_parts/views/ai_report_page.dart';
import '../../features/spare_parts/views/audit_logs_page.dart';
import '../../features/spare_parts/views/critical_stock_page.dart';
import '../../features/spare_parts/views/customers_page.dart';
import '../../features/spare_parts/views/price_approvals_page.dart';
import '../../features/spare_parts/views/purchase_invoices_page.dart';
import '../../features/spare_parts/views/sale_price_queue_page.dart';
import '../../features/spare_parts/repositories/sale_price_queue_repository.dart';
import '../../features/spare_parts/views/sales_ledger_page.dart';
import '../../features/spare_parts/views/settings_page.dart';
import '../../features/spare_parts/views/suppliers_page.dart';
import '../../features/toros/views/new_work_order_page.dart';
import '../../features/toros/views/toros_customers_page.dart';
import '../../features/toros/views/toros_vehicles_page.dart';
import 'barcode_action_bottom_sheet.dart';
import 'erp_command_palette.dart';
import 'workspace_toggle_switch.dart';

/// Masaüstü (>= 960px) Kurumsal Otomotiv ERP Kabuğu:
/// - İnce sol şerit göstergeli sade ve ferah sol yan menü (Sidebar)
/// - Tek hizada modül geçişi (Patron Paneli | OnPar | Toros), Ctrl+K arama, tema ve kullanıcı menüsü barındıran Üst Bar
class ErpDesktopShell extends ConsumerWidget {
  final Widget child;

  const ErpDesktopShell({super.key, required this.child});

  void _pushPage(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _confirmLogout(BuildContext context, WidgetRef ref) {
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
          'On-Par & Toros ERP oturumunuz kapatılacaktır. Onaylıyor musunuz?',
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
    final activeTab = ref.watch(activeBottomTabIndexProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;

    final isAdmin = user?.isAdmin ?? false;
    final canAccessOnPar = user?.canAccessOnPar ?? false;
    final canAccessToros = user?.canAccessToros ?? false;

    final criticalCount = canAccessOnPar
        ? (ref.watch(criticalSparePartsProvider).value?.length ?? 0)
        : 0;
    final pendingApprovalsCount = isAdmin
        ? (ref.watch(pendingApprovalsProvider).value?.length ?? 0)
        : 0;

    final salePriceCount = isAdmin ? (ref.watch(salePriceQueueCountProvider).value ?? 0) : 0;

    final Color roleDotColor = isAdmin
        ? AppColors.energeticOrange
        : (user?.isMechanic ?? false)
            ? AppColors.warningAmber
            : AppColors.successGreen;

    return Material(
      color: AppColors.bg(context),
      child: Row(
        children: [
          // ── SADE & FERAH ENDÜSTRİYEL SOL MENÜ (236px) ──────────────────────
          Container(
            width: 236,
            decoration: const BoxDecoration(
              color: AppColors.corporateNavy,
              border: Border(
                right: BorderSide(color: Color(0xFF1E293B), width: 1),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Kurumsal Marka Başlığı (52px Üst Bar ile Tam Hizalı)
                Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Color(0xFF1E293B), width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.asset(
                          'assets/branding/onpar_logo_icon.png',
                          width: 28,
                          height: 28,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: AppColors.energeticOrange,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Icon(
                              Icons.precision_manufacturing_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ON-PAR & TOROS',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                            Text(
                              'Otomotiv ERP Sistemi',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Navigasyon Menüsü
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    children: [
                      if (isAdmin) ...[
                        const _SidebarSectionLabel('YÖNETİM'),
                        _SidebarNavItem(
                          label: 'Patron Paneli',
                          icon: Icons.space_dashboard_outlined,
                          isActive: activeModule == ActiveErpModule.executive,
                          onTap: () {
                            ref
                                .read(activeModuleProvider.notifier)
                                .switchModule(ActiveErpModule.executive);
                          },
                        ),
                        const SizedBox(height: 14),
                      ],

                      if (canAccessOnPar) ...[
                        const _SidebarSectionLabel('ONPAR YEDEK PARÇA'),
                        _SidebarNavItem(
                          label: 'OnPar Ana Panel',
                          icon: Icons.dashboard_outlined,
                          isActive: activeModule == ActiveErpModule.onPar &&
                              activeTab == 0,
                          onTap: () {
                            if (isAdmin) {
                              ref
                                  .read(activeModuleProvider.notifier)
                                  .switchModule(ActiveErpModule.onPar);
                            }
                            ref
                                .read(activeBottomTabIndexProvider.notifier)
                                .setTab(0);
                          },
                        ),
                        _SidebarNavItem(
                          label: 'Stok & Parça Kataloğu',
                          icon: Icons.inventory_2_outlined,
                          isActive: activeModule == ActiveErpModule.onPar &&
                              activeTab == 1,
                          onTap: () {
                            if (isAdmin) {
                              ref
                                  .read(activeModuleProvider.notifier)
                                  .switchModule(ActiveErpModule.onPar);
                            }
                            ref
                                .read(activeBottomTabIndexProvider.notifier)
                                .setTab(1);
                          },
                        ),
                        _SidebarNavItem(
                          label: 'Kritik Stok Uyarıları',
                          icon: Icons.warning_amber_rounded,
                          badgeCount: criticalCount,
                          badgeColor: AppColors.dangerRed,
                          onTap: () =>
                              _pushPage(context, const CriticalStockPage()),
                        ),
                        _SidebarNavItem(
                          label: 'Hızlı Satış / POS',
                          icon: Icons.shopping_cart_checkout_rounded,
                          isActive: activeModule == ActiveErpModule.onPar &&
                              activeTab == 2,
                          onTap: () {
                            if (isAdmin) {
                              ref
                                  .read(activeModuleProvider.notifier)
                                  .switchModule(ActiveErpModule.onPar);
                            }
                            ref
                                .read(activeBottomTabIndexProvider.notifier)
                                .setTab(2);
                          },
                        ),
                        _SidebarNavItem(
                          label: 'Satış Defteri',
                          icon: Icons.receipt_long_outlined,
                          onTap: () => _pushPage(context, const SalesLedgerPage()),
                        ),
                        _SidebarNavItem(
                          label: 'Müşteri Carileri',
                          icon: Icons.people_outline_rounded,
                          onTap: () => _pushPage(context, CustomersPage()),
                        ),
                        _SidebarNavItem(
                          label: 'Tedarikçi Carileri',
                          icon: Icons.local_shipping_outlined,
                          onTap: () => _pushPage(context, const SuppliersPage()),
                        ),
                        _SidebarNavItem(
                          label: 'Yeni Tedarikçi Ekle',
                          icon: Icons.add_business_outlined,
                          onTap: () => _pushPage(context, const AddSupplierPage()),
                        ),
                        if (isAdmin)
                          _SidebarNavItem(
                            label: 'Fatura İçe Aktarma',
                            icon: Icons.receipt_long_outlined,
                            onTap: () => _pushPage(context, const PurchaseInvoicesPage()),
                          ),
                        if (isAdmin)
                          _SidebarNavItem(
                            label: 'Fiyat Onay Masası',
                            icon: Icons.verified_outlined,
                            badgeCount: pendingApprovalsCount,
                            badgeColor: AppColors.energeticOrange,
                            onTap: () =>
                                _pushPage(context, const PriceApprovalsPage()),
                          ),
                        if (isAdmin)
                          _SidebarNavItem(
                            label: 'Satış Fiyatı Güncelleme',
                            icon: Icons.sell_outlined,
                            badgeCount: salePriceCount,
                            badgeColor: AppColors.accentBlue,
                            onTap: () => _pushPage(context, const SalePriceQueuePage()),
                          ),
                        const SizedBox(height: 14),
                      ],

                      if (canAccessToros) ...[
                        const _SidebarSectionLabel('TOROS TAMİRHANE'),
                        _SidebarNavItem(
                          label: 'İş Emirleri Paneli',
                          icon: Icons.car_repair_outlined,
                          isActive: activeModule == ActiveErpModule.toros,
                          onTap: () {
                            if (isAdmin) {
                              ref
                                  .read(activeModuleProvider.notifier)
                                  .switchModule(ActiveErpModule.toros);
                            }
                          },
                        ),
                        _SidebarNavItem(
                          label: 'Yeni Araç Kabul',
                          icon: Icons.add_task_rounded,
                          onTap: () =>
                              _pushPage(context, const NewWorkOrderPage()),
                        ),
                        _SidebarNavItem(
                          label: 'Servis Müşterileri',
                          icon: Icons.contacts_outlined,
                          onTap: () =>
                              _pushPage(context, const TorosCustomersPage()),
                        ),
                        _SidebarNavItem(
                          label: 'Araçlar & Geçmiş',
                          icon: Icons.directions_car_outlined,
                          onTap: () =>
                              _pushPage(context, const TorosVehiclesPage()),
                        ),
                        const SizedBox(height: 14),
                      ],

                      const _SidebarSectionLabel('SİSTEM & DENETİM'),
                      if (isAdmin) ...[
                        _SidebarNavItem(
                          label: 'Ajan Kontrol Merkezi',
                          icon: Icons.smart_toy_outlined,
                          onTap: () => _pushPage(context, const AgentControlCenterPage()),
                        ),
                        _SidebarNavItem(
                          label: 'Analitik Raporlar',
                          icon: Icons.insights_rounded,
                          onTap: () => _pushPage(context, const AiReportPage()),
                        ),
                        _SidebarNavItem(
                          label: 'İşlem Kayıtları',
                          icon: Icons.policy_outlined,
                          onTap: () =>
                              _pushPage(context, const AuditLogsPage()),
                        ),
                      ],
                      _SidebarNavItem(
                        label: 'Sistem Ayarları',
                        icon: Icons.settings_outlined,
                        onTap: () => _pushPage(context, const SettingsPage()),
                      ),
                    ],
                  ),
                ),

                // Alt Durum Bandı
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: Color(0xFF1E293B), width: 1),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'v$kCurrentAppVersion Enterprise',
                        style: ErpTheme.tabular(
                          color: const Color(0xFF64748B),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Text(
                        'Ctrl+K Arama',
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── SAĞ ALAN: TEK HİZALI ÜST BAR + ÇALIŞMA ALANI ───────────────────
          Expanded(
            child: Column(
              children: [
                // ÜST ÇUBUK (52px, sıfır taşma, tek eksen)
                Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    border: Border(
                      bottom: BorderSide(
                        color: AppColors.border(context),
                        width: 1,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      // Sol: Hızlı Arama Tetikleyicisi (Ctrl+K)
                      Flexible(
                        flex: 3,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 340),
                          child: InkWell(
                            onTap: () => ErpCommandPaletteDialog.show(context),
                            borderRadius:
                                BorderRadius.circular(ErpTheme.buttonRadius),
                            child: Container(
                              height: 34,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: AppColors.bg(context),
                                borderRadius: BorderRadius.circular(
                                  ErpTheme.buttonRadius,
                                ),
                                border: Border.all(
                                  color: AppColors.border(context),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.search_rounded,
                                    size: 16,
                                    color: AppColors.textTertiary(context),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Plaka, OEM, parça veya cari ara...',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textTertiary(context),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.surface(context),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: AppColors.borderStrong(context),
                                      ),
                                    ),
                                    child: Text(
                                      'Ctrl+K',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontFamily: 'Consolas',
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textSecondary(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      const Spacer(),

                      // Orta/Sağ: Modül Geçişi (Patron Paneli | OnPar | Toros)
                      if (isAdmin) ...[
                        const WorkspaceToggleSwitch(inline: true),
                        const SizedBox(width: 12),
                        Container(
                          width: 1,
                          height: 22,
                          color: AppColors.border(context),
                        ),
                        const SizedBox(width: 12),
                      ],

                      // Tema Değiştirici
                      Tooltip(
                        message: isDark ? 'Açık Temaya Geç' : 'Koyu Temaya Geç',
                        child: InkWell(
                          onTap: () =>
                              ref.read(themeModeProvider.notifier).toggleTheme(),
                          borderRadius:
                              BorderRadius.circular(ErpTheme.buttonRadius),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: AppColors.bg(context),
                              borderRadius: BorderRadius.circular(
                                ErpTheme.buttonRadius,
                              ),
                              border: Border.all(
                                color: AppColors.border(context),
                                width: 1,
                              ),
                            ),
                            child: Icon(
                              isDark
                                  ? Icons.light_mode_outlined
                                  : Icons.dark_mode_outlined,
                              size: 17,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),

                      // Kullanıcı Menüsü
                      PopupMenuButton<String>(
                        tooltip: 'Kullanıcı Menüsü',
                        offset: const Offset(0, 40),
                        onSelected: (value) {
                          if (value == 'settings') {
                            _pushPage(context, const SettingsPage());
                          } else if (value == 'logout') {
                            _confirmLogout(context, ref);
                          }
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem<String>(
                            enabled: false,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user?.username ?? 'Kullanıcı',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: AppColors.textPrimary(ctx),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  user?.roleBadgeLabel ?? 'PERSONEL',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: roleDotColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          const PopupMenuItem<String>(
                            value: 'settings',
                            child: Row(
                              children: [
                                Icon(Icons.settings_outlined, size: 17),
                                SizedBox(width: 8),
                                Text('Sistem Ayarları', style: TextStyle(fontSize: 13)),
                              ],
                            ),
                          ),
                          const PopupMenuItem<String>(
                            value: 'logout',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.logout_rounded,
                                  size: 17,
                                  color: AppColors.dangerRed,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Oturumu Kapat',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.dangerRed,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        child: Container(
                          height: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: AppColors.bg(context),
                            borderRadius:
                                BorderRadius.circular(ErpTheme.buttonRadius),
                            border: Border.all(
                              color: AppColors.border(context),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: roleDotColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 7),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 120),
                                child: Text(
                                  user?.username ?? 'Kullanıcı',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary(context),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: AppColors.textTertiary(context),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // ANA İÇERİK
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarSectionLabel extends StatelessWidget {
  final String text;
  const _SidebarSectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFF64748B),
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
        ),
      ),
    );
  }
}

/// İnce Sol Şeritli (3px) Kurumsal Yan Menü Satırı
class _SidebarNavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isActive;
  final int badgeCount;
  final Color badgeColor;
  final VoidCallback onTap;

  const _SidebarNavItem({
    required this.label,
    required this.icon,
    required this.onTap,
    this.isActive = false,
    this.badgeCount = 0,
    this.badgeColor = AppColors.energeticOrange,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: isActive
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
          hoverColor: Colors.white.withValues(alpha: 0.05),
          splashColor: Colors.white.withValues(alpha: 0.09),
          child: SizedBox(
            height: 36,
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 3,
                  height: isActive ? 20 : 0,
                  decoration: BoxDecoration(
                    color: AppColors.energeticOrange,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 9),
                Icon(
                  icon,
                  size: 17,
                  color: isActive
                      ? Colors.white
                      : const Color(0xFF94A3B8),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isActive
                          ? Colors.white
                          : const Color(0xFFCBD5E1),
                      fontSize: 12.5,
                      fontWeight:
                          isActive ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (badgeCount > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      style: ErpTheme.tabular(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
