import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../network/dio_error_handler.dart';
import '../theme/erp_theme.dart';

/// Kurumsal Durum ve Geri Bildirim Görselleştirme Motoru (Fallback UI & Error Boundary)
class StateFeedbackWidget extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final String title;
  final String message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  const StateFeedbackWidget({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    required this.title,
    required this.message,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  factory StateFeedbackWidget.empty({
    Key? key,
    IconData icon = Icons.inbox_outlined,
    String title = 'Kayıt Bulunamadı',
    String message = 'Görüntülenecek herhangi bir veri kaydı bulunmuyor.',
    String? actionLabel,
    IconData? actionIcon,
    VoidCallback? onAction,
  }) {
    return StateFeedbackWidget(
      key: key,
      icon: icon,
      iconColor: AppColors.textMuted,
      iconBgColor: AppColors.textMuted.withValues(alpha: 0.08),
      title: title,
      message: message,
      actionLabel: actionLabel,
      actionIcon: actionIcon,
      onAction: onAction,
    );
  }

  factory StateFeedbackWidget.notFound({
    Key? key,
    String title = 'Sayfa Bulunamadı veya Henüz Yapım Aşamasında',
    String message =
        'İstenen servis uç noktası (404) şu anda sunucuda bulunamadı veya modül henüz yapım aşamasındadır.',
    VoidCallback? onRetry,
  }) {
    return StateFeedbackWidget(
      key: key,
      icon: Icons.construction_rounded,
      iconColor: AppColors.energeticOrange,
      iconBgColor: AppColors.energeticOrange.withValues(alpha: 0.10),
      title: title,
      message: message,
      actionLabel: onRetry != null ? 'Tekrar Dene' : null,
      actionIcon: Icons.refresh_rounded,
      onAction: onRetry,
    );
  }

  factory StateFeedbackWidget.offline({
    Key? key,
    String title = 'Bağlantı Kurulamadı',
    String message =
        'Sunucuya ulaşılamıyor. İnternet bağlantınızı veya ağ durumunu kontrol edin.',
    VoidCallback? onRetry,
  }) {
    return StateFeedbackWidget(
      key: key,
      icon: Icons.wifi_off_rounded,
      iconColor: AppColors.warningAmber,
      iconBgColor: AppColors.warningAmber.withValues(alpha: 0.10),
      title: title,
      message: message,
      actionLabel: onRetry != null ? 'Tekrar Dene' : null,
      actionIcon: Icons.refresh_rounded,
      onAction: onRetry,
    );
  }

  factory StateFeedbackWidget.forbidden({
    Key? key,
    String title = 'Yetkisiz İşlem',
    String message =
        'Bu verileri görüntülemek veya bu işlemi yapmak için yetkiniz bulunmuyor.',
    VoidCallback? onRetry,
  }) {
    return StateFeedbackWidget(
      key: key,
      icon: Icons.lock_outline_rounded,
      iconColor: AppColors.warningAmber,
      iconBgColor: AppColors.warningAmber.withValues(alpha: 0.10),
      title: title,
      message: message,
      actionLabel: onRetry != null ? 'Yenile' : null,
      actionIcon: Icons.refresh_rounded,
      onAction: onRetry,
    );
  }

  factory StateFeedbackWidget.error({
    Key? key,
    required dynamic error,
    VoidCallback? onRetry,
    String? customTitle,
    String? customMessage,
  }) {
    final errorString = error.toString().toLowerCase();

    if (DioErrorHandler.isConnectionError(error)) {
      return StateFeedbackWidget.offline(key: key, onRetry: onRetry);
    }

    if (DioErrorHandler.isServerOutdatedError(error)) {
      return StateFeedbackWidget(
        key: key,
        icon: Icons.system_update_alt_rounded,
        iconColor: AppColors.warningAmber,
        iconBgColor: AppColors.warningAmber.withValues(alpha: 0.10),
        title: customTitle ?? 'Sunucu Güncellemesi Gerekli',
        message: customMessage ?? DioErrorHandler.getErrorMessage(error),
        actionLabel: onRetry != null ? 'Tekrar Dene' : null,
        actionIcon: Icons.refresh_rounded,
        onAction: onRetry,
      );
    }

    if (DioErrorHandler.isNotFoundError(error) ||
        errorString.contains('404') ||
        errorString.contains('not found') ||
        errorString.contains('yapım aşamasında')) {
      return StateFeedbackWidget.notFound(
        key: key,
        title: customTitle ?? 'Sayfa Bulunamadı veya Henüz Yapım Aşamasında',
        message: customMessage ?? DioErrorHandler.getErrorMessage(error),
        onRetry: onRetry,
      );
    }

    if (errorString.contains('403') || errorString.contains('yetki')) {
      return StateFeedbackWidget.forbidden(
        key: key,
        message: customMessage ?? DioErrorHandler.getErrorMessage(error),
        onRetry: onRetry,
      );
    }

    final friendlyMessage =
        customMessage ?? DioErrorHandler.getErrorMessage(error);
    final isServerError = errorString.contains('500') ||
        errorString.contains('502') ||
        errorString.contains('503') ||
        friendlyMessage.toLowerCase().contains('meşgul') ||
        friendlyMessage.toLowerCase().contains('sunucu');

    final IconData displayIcon =
        isServerError ? Icons.dns_outlined : Icons.error_outline_rounded;
    final Color displayColor =
        isServerError ? AppColors.warningAmber : AppColors.dangerRed;
    final Color displayBg = displayColor.withValues(alpha: 0.10);
    final String displayTitle =
        customTitle ?? (isServerError ? 'Sunucu Şu An Meşgul' : 'Bir Sorun Oluştu');

    return StateFeedbackWidget(
      key: key,
      icon: displayIcon,
      iconColor: displayColor,
      iconBgColor: displayBg,
      title: displayTitle,
      message: friendlyMessage,
      actionLabel: onRetry != null ? 'Tekrar Dene' : null,
      actionIcon: Icons.refresh_rounded,
      onAction: onRetry,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: iconBgColor,
                  borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                  border: Border.all(
                    color: iconColor.withValues(alpha: 0.25),
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Icon(
                    icon,
                    size: 26,
                    color: iconColor,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                  letterSpacing: -0.25,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary(context),
                  height: 1.4,
                ),
              ),
              if (onAction != null && actionLabel != null) ...[
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: onAction,
                  icon: Icon(actionIcon ?? Icons.refresh_rounded, size: 16),
                  label: Text(actionLabel!),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
