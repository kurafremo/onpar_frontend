import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../network/dio_client.dart';
import '../network/dio_error_handler.dart';
import '../utils/snackbar_utils.dart';

/// Mevcut uygulama sürümü (pubspec.yaml ile senkronize)
const String kCurrentAppVersion = '4.8.0';

/// Bu istemcinin bildiği en yüksek sunucu sözleşme sürümü (backend: settings.API_VERSION).
const int kSupportedApiVersion = 1;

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

  /// `/api/system/version` yanıtını, eski sunucuda `/api/app/version` yanıtını okur.
  factory AppUpdateInfo.fromServer(
    Map<String, dynamic> data, {
    String currentVersion = kCurrentAppVersion,
  }) {
    String read(String key, String oldKey, String fallback) =>
        (data[key] ?? data[oldKey] ?? fallback).toString().trim();

    final latest = read('latest_client_version', 'latest_version', currentVersion);
    final minSupported = read('min_client_version', 'min_supported_version', '1.0.0');
    final apiVersion = int.tryParse('${data['api_version']}') ?? kSupportedApiVersion;
    return AppUpdateInfo(
      currentVersion: currentVersion,
      latestVersion: latest,
      minSupportedVersion: minSupported,
      releaseNotes: (data['release_notes'] ?? '').toString().trim(),
      downloadUrl: (data['download_url'] ?? '').toString().trim(),
      hasUpdate: isNewerVersion(currentVersion, latest),
      isMandatory: isNewerVersion(currentVersion, minSupported) ||
          apiVersion > kSupportedApiVersion,
    );
  }

  bool get needsUpdate => hasUpdate || isMandatory;

  /// Kurulması gereken sürüm: en yeni ile asgari sürümün büyüğü.
  String get targetVersion =>
      isNewerVersion(latestVersion, minSupportedVersion) ? minSupportedVersion : latestVersion;

  String get bannerMessage {
    if (isMandatory) {
      final target = isNewerVersion(currentVersion, targetVersion) ? ' (v$targetVersion)' : '';
      return 'Güncelleme gerekli: Kurulu sürüm (v$currentVersion) sunucuyla uyumlu değil. '
          'Bazı işlemler hatalı çalışabilir; lütfen yeni sürümü$target kurun.';
    }
    return 'Yeni Sürüm Mevcut (v$latestVersion)${releaseNotes.isNotEmpty ? ' • $releaseNotes' : ''}';
  }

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

/// Yeni sunucuda `/api/system/version`; bu ucu tanımayan eski sunucuda `/api/app/version`.
Future<Response<dynamic>> _requestVersion() async {
  try {
    return await dioClient.get('/api/system/version');
  } on DioException catch (e) {
    if (e.response?.statusCode != 404) rethrow;
    return dioClient.get('/api/app/version');
  }
}

/// Açılışta istemci-sunucu sürüm uyumunu kontrol eder.
/// Hata uygulamayı asla durdurmaz: sunucuya ulaşılamıyorsa uyarı gösterilir ve null döner.
final appUpdateInfoProvider = FutureProvider<AppUpdateInfo?>((ref) async {
  try {
    final resp = await _requestVersion();
    if (resp.data is Map) {
      return AppUpdateInfo.fromServer(Map<String, dynamic>.from(resp.data as Map));
    }
  } catch (e) {
    if (kDebugMode) {
      debugPrint('[UpdateChecker] Sürüm kontrolü atlandı: $e');
    }
    if (DioErrorHandler.isConnectionError(e)) {
      AppSnackBar.showOffline(
        null,
        'Sunucuya ulaşılamıyor. İnternet veya VPN bağlantınızı kontrol edin.',
      );
    }
  }
  return null;
});
