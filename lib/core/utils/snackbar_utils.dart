import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Global ScaffoldMessengerKey: Context bulunmayan yerlerden (Interceptor, Servisler)
/// doğrudan kurumsal bildirim gösterebilmek için kullanılır.
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// Global NavigatorKey: Context bulunmayan yerlerden (Interceptor, Arka Plan Servisleri)
/// doğrudan navigasyon yönlendirmesi yapmak için kullanılır.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// On-Par & Toros Otomotiv Kurumsal Bildirim Motoru (Keskin 8px Geometri & Sıfır Bulanık Gölge)
class AppSnackBar {
  static void showSuccess(
    BuildContext? context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
    SnackBarBehavior? behavior,
  }) {
    _show(
      context: context,
      message: message,
      accentColor: AppColors.successGreen,
      icon: Icons.check_circle_outline_rounded,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      behavior: behavior,
    );
  }

  static void showError(
    BuildContext? context,
    String message, {
    VoidCallback? onRetry,
    Duration duration = const Duration(seconds: 4),
    SnackBarBehavior? behavior,
  }) {
    _show(
      context: context,
      message: message,
      accentColor: AppColors.dangerRed,
      icon: Icons.error_outline_rounded,
      actionLabel: onRetry != null ? 'Tekrar Dene' : null,
      onAction: onRetry,
      duration: duration,
      behavior: behavior,
    );
  }

  static void showWarning(
    BuildContext? context,
    String message, {
    Duration duration = const Duration(seconds: 3),
    SnackBarBehavior? behavior,
  }) {
    _show(
      context: context,
      message: message,
      accentColor: AppColors.energeticOrange,
      icon: Icons.warning_amber_rounded,
      duration: duration,
      behavior: behavior,
    );
  }

  static void showInfo(
    BuildContext? context,
    String message, {
    Duration duration = const Duration(seconds: 3),
    SnackBarBehavior? behavior,
  }) {
    _show(
      context: context,
      message: message,
      accentColor: AppColors.accentBlue,
      icon: Icons.info_outline_rounded,
      duration: duration,
      behavior: behavior,
    );
  }

  static void showOffline(
    BuildContext? context,
    String message, {
    Duration duration = const Duration(seconds: 4),
    SnackBarBehavior? behavior,
  }) {
    _show(
      context: context,
      message: message,
      accentColor: AppColors.warningAmber,
      icon: Icons.wifi_off_rounded,
      duration: duration,
      behavior: behavior,
    );
  }

  static void _show({
    required BuildContext? context,
    required String message,
    required Color accentColor,
    required IconData icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
    SnackBarBehavior? behavior,
  }) {
    final effectiveBehavior = behavior ??
        (context != null
            ? (Theme.of(context).snackBarTheme.behavior ?? SnackBarBehavior.floating)
            : SnackBarBehavior.floating);
    final isFloating = effectiveBehavior == SnackBarBehavior.floating;

    final snackBar = SnackBar(
      elevation: 0,
      behavior: effectiveBehavior,
      margin: isFloating
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
          : null,
      shape: isFloating
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: accentColor.withValues(alpha: 0.45), width: 1),
            )
          : null,
      backgroundColor: AppColors.corporateNavy,
      duration: duration,
      content: Row(
        children: [
          Icon(icon, color: accentColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w500,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
      action: actionLabel != null
          ? SnackBarAction(
              label: actionLabel,
              textColor: AppColors.energeticOrange,
              onPressed: onAction ?? () {},
            )
          : null,
    );

    if (context != null && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(snackBar);
    } else {
      rootScaffoldMessengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(snackBar);
    }
  }
}

/// Geriye dönük uyumluluk ve takma ad (Alias)
typedef SnackBarUtils = AppSnackBar;
