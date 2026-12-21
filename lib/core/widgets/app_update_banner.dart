import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../constants/app_colors.dart';
import '../services/app_update_service.dart';
import '../theme/erp_theme.dart';
import '../utils/snackbar_utils.dart';

class AppUpdateBanner extends ConsumerWidget {
  final Widget child;

  const AppUpdateBanner({super.key, required this.child});

  Future<void> _launchDownload(BuildContext context, String url) async {
    if (url.isEmpty) {
      AppSnackBar.showInfo(
        context,
        'Güncelleme indirme bağlantısı henüz tanımlanmadı.',
      );
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (context.mounted) {
      AppSnackBar.showError(
        context,
        'İndirme bağlantısı açılamadı: $url',
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updateAsync = ref.watch(appUpdateInfoProvider);
    final dismissed = ref.watch(appUpdateDismissedProvider);
    final info = updateAsync.value;

    // Zorunlu güncelleme uyarısı kapatılamaz; isteğe bağlı olan "Daha Sonra" ile gizlenir.
    final showBanner =
        info != null && (info.isMandatory || (info.hasUpdate && !dismissed));

    return Column(
      children: [
        if (showBanner)
          Material(
            color: info.isMandatory ? AppColors.dangerRed : AppColors.corporateNavy,
            child: SafeArea(
              bottom: false,
              child: Container(
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Color(0xFF1E293B), width: 1),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      info.isMandatory
                          ? Icons.warning_amber_rounded
                          : Icons.system_update_alt_rounded,
                      color: info.isMandatory ? Colors.white : AppColors.energeticOrange,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        info.bannerMessage,
                        maxLines: info.isMandatory ? 3 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: ErpTheme.tabular(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.energeticOrange,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                        ),
                      ),
                      onPressed: () =>
                          _launchDownload(context, info.downloadUrl),
                      child: const Text(
                        'İndir',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!info.isMandatory)
                      IconButton(
                        tooltip: 'Daha Sonra',
                        padding: const EdgeInsets.only(left: 6),
                        constraints: const BoxConstraints(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white70,
                          size: 16,
                        ),
                        onPressed: () => ref
                            .read(appUpdateDismissedProvider.notifier)
                            .dismiss(),
                      ),
                  ],
                ),
              ),
            ),
          ),
        Expanded(child: child),
      ],
    );
  }
}
