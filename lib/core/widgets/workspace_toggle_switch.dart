import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/app_colors.dart';
import '../theme/erp_theme.dart';
import '../../features/spare_parts/providers/auth_provider.dart';

/// Kurumsal ERP Çalışma Alanı (Workspace) Geçiş Anahtarı
/// - inline: true -> Masaüstü üst barında tek satır kompakt modül geçişi (Patron Paneli | OnPar | Toros)
/// - inline: false -> Mobil/dar ekran üst barında tam genişlikli geçiş şeridi
class WorkspaceToggleSwitch extends ConsumerWidget {
  final bool isCompact;
  final bool inline;

  const WorkspaceToggleSwitch({
    super.key,
    this.isCompact = false,
    this.inline = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider);
    if (user == null || !user.isAdmin) {
      return const SizedBox.shrink();
    }

    final activeModule = ref.watch(activeModuleProvider);
    final isExecutive = activeModule == ActiveErpModule.executive;
    final isOnPar = activeModule == ActiveErpModule.onPar;
    final isToros = activeModule == ActiveErpModule.toros;

    if (inline) {
      final isDark = AppColors.isDark(context);
      return Container(
        height: 34,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle(context),
          borderRadius: BorderRadius.circular(ErpTheme.buttonRadius + 1),
          border: Border.all(color: AppColors.border(context), width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _InlineSegment(
              title: 'Patron Paneli',
              icon: Icons.space_dashboard_outlined,
              isSelected: isExecutive,
              isDark: isDark,
              onTap: () => ref
                  .read(activeModuleProvider.notifier)
                  .switchModule(ActiveErpModule.executive),
            ),
            _InlineSegment(
              title: 'OnPar',
              icon: Icons.inventory_2_outlined,
              isSelected: isOnPar,
              isDark: isDark,
              onTap: () => ref
                  .read(activeModuleProvider.notifier)
                  .switchModule(ActiveErpModule.onPar),
            ),
            _InlineSegment(
              title: 'Toros',
              icon: Icons.car_repair_outlined,
              isSelected: isToros,
              isDark: isDark,
              onTap: () => ref
                  .read(activeModuleProvider.notifier)
                  .switchModule(ActiveErpModule.toros),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 400;

        return Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            color: AppColors.corporateNavy,
            border: Border(
              bottom: BorderSide(color: Color(0xFF1E293B), width: 1),
            ),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: isNarrow ? 10 : 14,
            vertical: isCompact ? 6 : 8,
          ),
          child: SafeArea(
            bottom: false,
            child: Container(
              height: 34,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(ErpTheme.buttonRadius + 1),
                border: Border.all(
                  color: const Color(0xFF334155),
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _MobileBarSegment(
                      title: isNarrow ? 'Patron' : 'Patron Paneli',
                      icon: Icons.space_dashboard_outlined,
                      isSelected: isExecutive,
                      onTap: () => ref
                          .read(activeModuleProvider.notifier)
                          .switchModule(ActiveErpModule.executive),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: _MobileBarSegment(
                      title: 'OnPar',
                      icon: Icons.inventory_2_outlined,
                      isSelected: isOnPar,
                      onTap: () => ref
                          .read(activeModuleProvider.notifier)
                          .switchModule(ActiveErpModule.onPar),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: _MobileBarSegment(
                      title: 'Toros',
                      icon: Icons.car_repair_outlined,
                      isSelected: isToros,
                      onTap: () => ref
                          .read(activeModuleProvider.notifier)
                          .switchModule(ActiveErpModule.toros),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _InlineSegment extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  const _InlineSegment({
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color selectedBg =
        isDark ? AppColors.energeticOrange : AppColors.corporateNavy;
    final Color fg = isSelected
        ? Colors.white
        : AppColors.textSecondary(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? selectedBg : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                color: fg,
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileBarSegment extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _MobileBarSegment({
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.energeticOrange : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected ? Colors.white : Colors.white70,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.white70,
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
