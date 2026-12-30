import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'features/spare_parts/views/home_page.dart';
import 'features/spare_parts/views/part_list_page.dart';
import 'features/spare_parts/views/new_sale_page.dart';
import 'features/spare_parts/views/login_page.dart';
import 'features/spare_parts/providers/auth_provider.dart';
import 'core/navigation/shell_navigation.dart';
import 'core/network/dio_client.dart';
import 'core/services/hardware_barcode_service.dart';
import 'core/widgets/offline_status_banner.dart';
import 'core/widgets/app_update_banner.dart';
import 'core/widgets/barcode_action_bottom_sheet.dart';
import 'core/widgets/erp_command_palette.dart';
import 'core/widgets/workspace_toggle_switch.dart';
import 'core/widgets/erp_desktop_shell.dart';
import 'core/widgets/erp_error_boundary.dart';
import 'core/offline/offline_sync_manager.dart';
import 'core/constants/app_colors.dart';
import 'core/theme/erp_theme.dart';
import 'core/theme/theme_provider.dart';
import 'core/utils/snackbar_utils.dart';

import 'features/executive/views/executive_dashboard_page.dart';
import 'features/toros/views/toros_dashboard_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Süreç ömrü boyunca aktif donanım barkod okuyucu dinleyicisini başlat
  HardwareBarcodeService().startListening();
  await initializeDateFormatting('tr_TR', null);

  try {
    OfflineSyncManager().syncPendingSales();
  } catch (e) {
    if (kDebugMode) {
      debugPrint('[Startup] Çevrimdışı senkronizasyon atlandı: $e');
    }
  }

  runApp(const ProviderScope(retry: noProviderRetry, child: OnParApp()));
}

/// Riverpod 3 hata veren sağlayıcıyı varsayılan olarak 10 kez yeniden çağırır; bu, her sunucu
/// hatasını peş peşe isteklere ve uyarılara çeviriyordu. Tek yeniden deneme `DioClient` içindedir.
Duration? noProviderRetry(int retryCount, Object error) => null;

/// Sayfa geçişlerinde bayat bildirimi (toast) temizler.
final AppSnackBarRouteObserver _snackBarRouteObserver = AppSnackBarRouteObserver();

class OnParApp extends ConsumerWidget {
  const OnParApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    DioClient.onSessionExpired = () {
      ref.read(authStateProvider.notifier).logout();
    };

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      navigatorObservers: [_snackBarRouteObserver],
      title: 'On-Par & Toros Otomotiv ERP',
      debugShowCheckedModeBanner: false,
      theme: ErpTheme.lightTheme,
      darkTheme: ErpTheme.darkTheme,
      themeMode: themeMode,
      builder: (context, child) {
        return ErpErrorBoundary(
          child: GlobalBarcodeListenerWidget(
            child: OfflineStatusBanner(
              child: AppUpdateBanner(
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );
      },
      onUnknownRoute: ErpErrorBoundary.onUnknownRoute,
      home: const RoleBasedRouteGuard(),
    );
  }
}

/// Kurumsal ERP Rol Tabanlı Navigation Guard (RBAC Route Guard) + Global Klavye Kısayolları (Ctrl+K)
class RoleBasedRouteGuard extends ConsumerWidget {
  const RoleBasedRouteGuard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authStateProvider);
    if (authState == null) {
      return const LoginPage();
    }

    Widget activeWorkspace;
    if (authState.isPartsSales) {
      activeWorkspace = const MainNavigationScreen(
        key: ValueKey('workspace_onpar_parts_sales'),
      );
    } else if (authState.isMechanic) {
      activeWorkspace = const TorosDashboardPage(
        key: ValueKey('workspace_toros_mechanic'),
      );
    } else {
      final activeModule = ref.watch(activeModuleProvider);
      switch (activeModule) {
        case ActiveErpModule.executive:
          activeWorkspace = const ExecutiveDashboardPage(
            key: ValueKey('workspace_executive_admin'),
          );
          break;
        case ActiveErpModule.toros:
          activeWorkspace = const TorosDashboardPage(
            key: ValueKey('workspace_toros_admin'),
          );
          break;
        case ActiveErpModule.onPar:
          activeWorkspace = const MainNavigationScreen(
            key: ValueKey('workspace_onpar_admin'),
          );
          break;
      }
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            ErpCommandPaletteDialog.show(context),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            ErpCommandPaletteDialog.show(context),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktopLayout = constraints.maxWidth >= 960;

            if (isDesktopLayout) {
              return ErpDesktopShell(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: activeWorkspace,
                ),
              );
            }

            if (!authState.isAdmin) {
              return activeWorkspace;
            }

            return Column(
              children: [
                const Material(
                  color: AppColors.corporateNavy,
                  child: WorkspaceToggleSwitch(),
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: activeWorkspace,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

typedef RootErpRouter = RoleBasedRouteGuard;

class MainNavigationScreen extends ConsumerStatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  ConsumerState<MainNavigationScreen> createState() =>
      _MainNavigationScreenState();
}

class _MainNavigationScreenState extends ConsumerState<MainNavigationScreen> {
  final List<GlobalKey<NavigatorState>> _navigatorKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  late final List<ShellRouteObserver> _routeObservers =
      ref.read(shellNavigationProvider.notifier).attach(_navigatorKeys.length);

  final List<Widget> _pages = const [
    HomePage(),
    PartsListPage(),
    NewSalePage(),
  ];

  void _selectTab(int index) {
    final currentTab = ref.read(activeBottomTabIndexProvider);
    if (currentTab == index) {
      _navigatorKeys[index].currentState?.popUntil((route) => route.isFirst);
    } else {
      ref.read(activeBottomTabIndexProvider.notifier).setTab(index);
    }
  }

  Widget _buildTabNavigator(int index) {
    return Navigator(
      key: _navigatorKeys[index],
      observers: [_routeObservers[index]],
      onUnknownRoute: ErpErrorBoundary.onUnknownRoute,
      onGenerateRoute: (routeSettings) {
        return MaterialPageRoute(builder: (context) => _pages[index]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = ref.watch(activeBottomTabIndexProvider);
    final isDesktopLayout = MediaQuery.sizeOf(context).width >= 960;
    final isDark = AppColors.isDark(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        final currentTab = ref.read(activeBottomTabIndexProvider);
        final isFirstRouteInCurrentTab = !await (_navigatorKeys[currentTab]
                .currentState
                ?.maybePop() ??
            Future.value(false));

        if (isFirstRouteInCurrentTab) {
          if (currentTab != 0) {
            _selectTab(0);
          } else {
            SystemNavigator.pop();
          }
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: currentIndex,
          children: [
            _buildTabNavigator(0),
            _buildTabNavigator(1),
            _buildTabNavigator(2),
          ],
        ),
        bottomNavigationBar: isDesktopLayout
            ? null
            : Container(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: AppColors.border(context), width: 1),
                  ),
                ),
                child: BottomNavigationBar(
                  currentIndex: currentIndex,
                  selectedItemColor: isDark
                      ? AppColors.energeticOrange
                      : AppColors.corporateNavy,
                  unselectedItemColor: AppColors.textTertiary(context),
                  backgroundColor: AppColors.surface(context),
                  elevation: 0,
                  selectedFontSize: 11.5,
                  unselectedFontSize: 11.5,
                  type: BottomNavigationBarType.fixed,
                  onTap: _selectTab,
                  items: const [
                    BottomNavigationBarItem(
                      icon: Icon(Icons.dashboard_outlined, size: 20),
                      activeIcon: Icon(Icons.dashboard_rounded, size: 20),
                      label: 'OnPar Panel',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.inventory_2_outlined, size: 20),
                      activeIcon: Icon(Icons.inventory_2_rounded, size: 20),
                      label: 'Katalog',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.shopping_cart_checkout_rounded, size: 20),
                      label: 'Sepet / Satış',
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
