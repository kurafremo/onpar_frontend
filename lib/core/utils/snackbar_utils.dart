import 'dart:async';

import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Global ScaffoldMessengerKey: Context bulunmayan yerlerden (Interceptor, Servisler)
/// doğrudan kurumsal bildirim gösterebilmek için kullanılır.
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// Global NavigatorKey: Context bulunmayan yerlerden (Interceptor, Arka Plan Servisleri)
/// doğrudan navigasyon yönlendirmesi yapmak için kullanılır.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// On-Par & Toros Otomotiv Kurumsal Bildirim Motoru — Kompakt Köşe Toast'u
///
/// Neden SnackBar değil: Material 3'te `action` içeren SnackBar varsayılan olarak
/// `persist: true` olur ve süre dolsa bile ekrandan kalkmaz; ayrıca Scaffold'un altına
/// yapıştığı için POS'taki "GENEL TOPLAM / ÖDEME AL" barını örtüyordu.
///
/// Bu motor bildirimi kök Overlay'de **sağ üst köşede** (HUD ve yazıcı rozetinin altında),
/// en fazla 460 px genişlikte gösterir:
/// - Action butonu olsa bile [duration] (varsayılan 4 sn) sonunda **kesinlikle** kapanır.
/// - Üzerinde küçük `X` kapatma ikonu vardır.
/// - Aynı anda tek bildirim: yenisi eskisini anında değiştirir.
/// - Sayfa/sekme değişiminde [dismissStale] ile eski bildirim temizlenir
///   ([AppSnackBarRouteObserver] + sekme değiştiriciler).
class AppSnackBar {
  AppSnackBar._();

  /// Bildirimin varsayılan ve azami ekranda kalma süresi.
  static const Duration defaultDuration = Duration(seconds: 4);
  static const Duration maxDuration = Duration(seconds: 6);
  static const double maxWidth = 460;

  /// Sağ üst köşe konumu (barkod HUD'u top:58 ve yazıcı rozeti top:112'nin altında).
  static const double topOffset = 152;
  static const double rightOffset = 18;

  static OverlayEntry? _entry;
  static DateTime? _shownAt;

  /// Test/teşhis: şu an ekranda bir bildirim var mı?
  static bool get isShowing => _entry != null;

  static void showSuccess(
    BuildContext? context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = defaultDuration,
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
    );
  }

  static void showError(
    BuildContext? context,
    String message, {
    VoidCallback? onRetry,
    Duration duration = defaultDuration,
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
    );
  }

  static void showWarning(
    BuildContext? context,
    String message, {
    Duration duration = defaultDuration,
    SnackBarBehavior? behavior,
  }) {
    _show(
      context: context,
      message: message,
      accentColor: AppColors.energeticOrange,
      icon: Icons.warning_amber_rounded,
      duration: duration,
    );
  }

  static void showInfo(
    BuildContext? context,
    String message, {
    Duration duration = defaultDuration,
    SnackBarBehavior? behavior,
  }) {
    _show(
      context: context,
      message: message,
      accentColor: AppColors.accentBlue,
      icon: Icons.info_outline_rounded,
      duration: duration,
    );
  }

  static void showOffline(
    BuildContext? context,
    String message, {
    Duration duration = defaultDuration,
    SnackBarBehavior? behavior,
  }) {
    _show(
      context: context,
      message: message,
      accentColor: AppColors.warningAmber,
      icon: Icons.wifi_off_rounded,
      duration: duration,
    );
  }

  /// Açık bildirimi hemen kapatır (eski ScaffoldMessenger SnackBar'ları dahil).
  static void dismiss() {
    _shownAt = null;
    final entry = _entry;
    _entry = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
    rootScaffoldMessengerKey.currentState?.clearSnackBars();
  }

  /// Sayfa / sekme değişiminde çağrılır: [minAge]'den uzun süredir açık bildirimi kapatır.
  /// (Hemen önce gösterilen "Kaydedildi" gibi mesajlar `Navigator.pop` ile kaybolmasın.)
  static void dismissStale({
    Duration minAge = const Duration(milliseconds: 700),
  }) {
    final shownAt = _shownAt;
    if (_entry == null || shownAt == null) return;
    if (DateTime.now().difference(shownAt) >= minAge) {
      dismiss();
    }
  }

  static Duration _clampDuration(Duration d) {
    if (d <= Duration.zero) return defaultDuration;
    return d > maxDuration ? maxDuration : d;
  }

  static OverlayState? _resolveOverlay(BuildContext? context) {
    if (context != null && context.mounted) {
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      if (overlay != null) return overlay;
    }
    return rootNavigatorKey.currentState?.overlay;
  }

  static void _show({
    required BuildContext? context,
    required String message,
    required Color accentColor,
    required IconData icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = defaultDuration,
  }) {
    final overlay = _resolveOverlay(context);
    if (overlay == null) {
      _showLegacySnackBar(
        context: context,
        message: message,
        accentColor: accentColor,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      );
      return;
    }

    dismiss();
    final effectiveDuration = _clampDuration(duration);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _ToastLifetime(
        duration: effectiveDuration,
        onExpire: () {
          if (identical(_entry, entry)) dismiss();
        },
        onDisposed: () {
          // Overlay ağacı bildirimle birlikte yok olduysa (sayfa/uygulama kapandı) durumu temizle.
          if (identical(_entry, entry) && !entry.mounted) {
            _entry = null;
            _shownAt = null;
          }
        },
        child: _ErpToast(
          message: message,
          accentColor: accentColor,
          icon: icon,
          actionLabel: actionLabel,
          onAction: onAction == null
              ? null
              : () {
                  if (identical(_entry, entry)) dismiss();
                  onAction();
                },
          onClose: () {
            if (identical(_entry, entry)) dismiss();
          },
        ),
      ),
    );
    _entry = entry;
    _shownAt = DateTime.now();
    overlay.insert(entry);
  }

  /// Overlay bulunamazsa (çok erken açılış) kalıcı olmayan klasik SnackBar.
  static void _showLegacySnackBar({
    required BuildContext? context,
    required String message,
    required Color accentColor,
    required IconData icon,
    String? actionLabel,
    VoidCallback? onAction,
    required Duration duration,
  }) {
    final snackBar = SnackBar(
      elevation: 0,
      behavior: SnackBarBehavior.floating,
      width: maxWidth,
      persist: false,
      showCloseIcon: true,
      closeIconColor: Colors.white70,
      backgroundColor: AppColors.corporateNavy,
      duration: _clampDuration(duration),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: accentColor.withValues(alpha: 0.45), width: 1),
      ),
      content: Row(
        children: [
          Icon(icon, color: accentColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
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

    final messenger = (context != null && context.mounted)
        ? ScaffoldMessenger.maybeOf(context)
        : rootScaffoldMessengerKey.currentState;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(snackBar);
  }
}

/// Sayfa geçişlerinde (push/pop/replace) bayat bildirimi temizleyen gözlemci.
/// `MaterialApp.navigatorObservers` listesine eklenir.
/// Otomatik kapanma sayacı bildirim widget'ına aittir: bildirim ağaçtan kalkınca sayaç da iptal
/// edilir (askıda zamanlayıcı kalmaz; eylem düğmesi olsa bile süre dolunca kapanır).
class _ToastLifetime extends StatefulWidget {
  final Duration duration;
  final VoidCallback onExpire;
  final VoidCallback onDisposed;
  final Widget child;

  const _ToastLifetime({
    required this.duration,
    required this.onExpire,
    required this.onDisposed,
    required this.child,
  });

  @override
  State<_ToastLifetime> createState() => _ToastLifetimeState();
}

class _ToastLifetimeState extends State<_ToastLifetime> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, () {
      _timer = null;
      widget.onExpire();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    widget.onDisposed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class AppSnackBarRouteObserver extends NavigatorObserver {
  void _onChange() {
    // Navigator kilitliyken overlay değiştirilmez; bir sonraki kareye ertele.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => AppSnackBar.dismissStale(),
    );
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) _onChange();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) _onChange();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _onChange();
  }
}

class _ErpToast extends StatelessWidget {
  final String message;
  final Color accentColor;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onClose;

  const _ErpToast({
    required this.message,
    required this.accentColor,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isNarrow = screenWidth < 600;
    final topPadding = MediaQuery.paddingOf(context).top;

    return Positioned(
      top: (isNarrow ? 12 : AppSnackBar.topOffset) + topPadding,
      right: isNarrow ? 12 : AppSnackBar.rightOffset,
      left: isNarrow ? 12 : null,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 160),
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * -8),
            child: child,
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSnackBar.maxWidth),
          child: Material(
            color: AppColors.corporateNavy,
            elevation: 6,
            shadowColor: Colors.black.withValues(alpha: 0.35),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(
                color: accentColor.withValues(alpha: 0.55),
                width: 1,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: accentColor, size: 20),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      message,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                        height: 1.3,
                      ),
                    ),
                  ),
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: onAction,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.energeticOrange,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        actionLabel!,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                  IconButton(
                    onPressed: onClose,
                    tooltip: 'Kapat',
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(
                      width: 30,
                      height: 30,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Geriye dönük uyumluluk ve takma ad (Alias)
typedef SnackBarUtils = AppSnackBar;
