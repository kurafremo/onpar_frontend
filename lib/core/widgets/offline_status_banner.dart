import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/app_colors.dart';
import '../network/network_status_provider.dart';
import '../offline/offline_sync_manager.dart';
import '../theme/erp_theme.dart';

class OfflineStatusBanner extends ConsumerWidget {
  final Widget child;
  const OfflineStatusBanner({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOnline = ref.watch(isOnlineProvider);
    final queueCount = ref.watch(offlineQueueCountProvider);

    ref.listen<bool>(isOnlineProvider, (previous, current) {
      if (previous == false && current == true) {
        ref.read(offlineSyncManagerProvider).syncPendingSales().then((_) {
          ref.read(offlineQueueCountProvider.notifier).refresh();
        });
      }
    });

    final showBanner = !isOnline || queueCount > 0;

    return Column(
      children: [
        if (showBanner)
          Material(
            color: AppColors.corporateNavy,
            child: SafeArea(
              bottom: false,
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Color(0xFF1E293B), width: 1),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isOnline
                          ? Icons.cloud_upload_outlined
                          : Icons.wifi_off_rounded,
                      color: isOnline
                          ? AppColors.energeticOrange
                          : AppColors.warningAmber,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        !isOnline
                            ? (queueCount > 0
                                ? 'Çevrimdışı Mod: $queueCount adet satış kuyrukta bekliyor.'
                                : 'Çevrimdışı Mod: Sunucu bağlantısı yok.')
                            : 'Kuyrukta senkronizasyon bekleyen $queueCount adet çevrimdışı satış var.',
                        style: ErpTheme.tabular(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (queueCount > 0)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: AppColors.energeticOrange,
                        ),
                        onPressed: () {
                          ref
                              .read(offlineSyncManagerProvider)
                              .syncPendingSales()
                              .then((_) {
                            ref
                                .read(offlineQueueCountProvider.notifier)
                                .refresh();
                          });
                        },
                        child: const Text(
                          'Senkronize Et',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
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
