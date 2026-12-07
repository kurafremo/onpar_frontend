import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../network/dio_client.dart';

/// Mevcut uygulama sürümü (pubspec.yaml ile senkronize)
const String kCurrentAppVersion = '4.7.0';

class AppUpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String minSupportedVersion;
  final String releaseNotes;
  final String downloadUrl;
  final bool hasUpdate;
  final bool isMandatory;

  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.minSupportedVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.hasUpdate,
    required this.isMandatory,
  });

  /// Semver karşılaştırma: remote > local ise true döner
  static bool isNewerVersion(String local, String remote) {
    final lParts = _parseSemver(local);
    final rParts = _parseSemver(remote);
    for (int i = 0; i < 3; i++) {
      if (rParts[i] > lParts[i]) return true;
      if (rParts[i] < lParts[i]) return false;
    }
    return false;
  }

  static List<int> _parseSemver(String raw) {
    final clean = raw.split('+').first.split('-').first.trim();
    final segs = clean.split('.');
    return List<int>.generate(
      3,
      (i) => i < segs.length ? (int.tryParse(segs[i]) ?? 0) : 0,
    );
  }
}

class AppUpdateDismissedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void dismiss() => state = true;

  void reset() => state = false;
}

final appUpdateDismissedProvider =
    NotifierProvider<AppUpdateDismissedNotifier, bool>(
  AppUpdateDismissedNotifier.new,
);

/// Sunucudaki GET /api/app/version ucunu sessizce kontrol eder.
/// Ağ hatası veya sunucu kapalıysa uygulamayı asla bölmez, null döner.
final appUpdateInfoProvider = FutureProvider<AppUpdateInfo?>((ref) async {
  try {
    final resp = await dioClient.get('/api/app/version');
    if (resp.statusCode == 200 && resp.data is Map) {
      final data = Map<String, dynamic>.from(resp.data as Map);
      final latest = (data['latest_version'] ?? kCurrentAppVersion).toString().trim();
      final minSupported = (data['min_supported_version'] ?? '1.0.0').toString().trim();
      final notes = (data['release_notes'] ?? '').toString().trim();
      final url = (data['download_url'] ?? '').toString().trim();

      final hasUpdate = AppUpdateInfo.isNewerVersion(kCurrentAppVersion, latest);
      final isMandatory = AppUpdateInfo.isNewerVersion(kCurrentAppVersion, minSupported);

      return AppUpdateInfo(
        currentVersion: kCurrentAppVersion,
        latestVersion: latest,
        minSupportedVersion: minSupported,
        releaseNotes: notes,
        downloadUrl: url,
        hasUpdate: hasUpdate,
        isMandatory: isMandatory,
      );
    }
  } catch (e) {
    if (kDebugMode) {
      debugPrint('[UpdateChecker] Sürüm kontrolü atlandı: $e');
    }
  }
  return null;
});
