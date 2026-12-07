import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../constants/constants.dart';
import 'dio_error_handler.dart';
import '../utils/snackbar_utils.dart';

/// Zırhlı Kurumsal Dio İstemcisi
/// Base URL Normalizasyonu, /api Prefix Çakışma Koruması, 404 Fallback Retry ve Sessiz Token Rotasyonu
class DioClient {
  late final Dio _dio;
  late final Dio _refreshDio;
  final _storage = const FlutterSecureStorage();

  /// 401 Oturum aşımı anında Riverpod auth state'ini sıfırlayan global callback
  static VoidCallback? onSessionExpired;

  Future<bool>? _refreshFuture;

  /// Dinamik ve Güvenli Base URL Belirleme
  /// Eğer .env içinde yanlışlıkla sonuna `/api` veya `/` eklenmişse temizler
  /// böylece `/api/api/toros/...` kaynaklı 404 hatalarını kökten engeller.
  static String getEffectiveBaseUrl() {
    String url = dotenv.env['BASE_URL'] ?? ApiConstants.baseUrl;
    url = url.trim();
    url = url.replaceAll(RegExp(r'/+$'), '');
    if (url.toLowerCase().endsWith('/api')) {
      url = url.substring(0, url.length - 4);
    }
    return url;
  }

  /// İstek yolunu (path) standartlaştırır; çift slash veya mükerrer /api/api öneklerini onarır.
  static String normalizeEndpointPath(String rawPath) {
    var path = rawPath.trim();
    path = path.replaceAll(RegExp(r'/+'), '/');
    if (!path.startsWith('/')) {
      path = '/$path';
    }
    if (path.startsWith('/api/api/')) {
      path = path.replaceFirst('/api/api/', '/api/');
    }
    // Kök dışındaki sondaki slash'ı kaldır (FastAPI 307 redirect / 404 önlemi)
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  DioClient() {
    final baseUrl = getEffectiveBaseUrl();
    final baseOptions = BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 45),
      sendTimeout: const Duration(seconds: 45),
      receiveTimeout: const Duration(seconds: 60),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) OnParEnterpriseERP/4.7.0',
      },
    );

    _dio = Dio(baseOptions);
    _refreshDio = Dio(baseOptions);

    // 1. Ağ Dalgalanmalarına ve Prefix Uyumsuzluklarına Karşı Akıllı Retry Interceptor
    _dio.interceptors.add(
      QueuedInterceptorsWrapper(
        onError: (DioException err, handler) async {
          final requestOptions = err.requestOptions;

          // A) 404 Rota Yedekleme (Fallback Prefix Retry):
          // Eğer '/api/...' rotası 404 döndüyse ve henüz fallback denenmediyse '/...' rotasını dene
          final statusCode = err.response?.statusCode;
          final alreadyTriedFallback =
              requestOptions.extra['prefix_fallback_tried'] == true;

          if (statusCode == 404 && !alreadyTriedFallback) {
            final currentPath = requestOptions.path;
            String? alternatePath;
            if (currentPath.startsWith('/api/')) {
              alternatePath = currentPath.substring(4); // '/api/toros/...' -> '/toros/...'
            } else if (!currentPath.startsWith('/api/')) {
              alternatePath = '/api$currentPath';
            }

            if (alternatePath != null && alternatePath != currentPath) {
              requestOptions.extra['prefix_fallback_tried'] = true;
              requestOptions.path = alternatePath;
              try {
                final response = await _dio.fetch(requestOptions);
                return handler.resolve(response);
              } catch (_) {
                // Alternatif rota da 404 döndüyse orijinal yola geri al ve devam et
                requestOptions.path = currentPath;
              }
            }
          }

          // B) Ağ Zaman Aşımı / Kopmaları İçin Yeniden Deneme (GET istekleri için azami 2 deneme)
          final retryCount = (requestOptions.extra['retry_count'] as int?) ?? 0;
          final isGetRequest = requestOptions.method.toUpperCase() == 'GET';
          final isNetworkTimeout =
              err.type == DioExceptionType.connectionTimeout ||
                  err.type == DioExceptionType.receiveTimeout ||
                  err.type == DioExceptionType.connectionError;

          if (isGetRequest && isNetworkTimeout && retryCount < 2) {
            requestOptions.extra['retry_count'] = retryCount + 1;
            await Future.delayed(
              Duration(milliseconds: 1000 * (retryCount + 1)),
            );
            try {
              final response = await _dio.fetch(requestOptions);
              return handler.resolve(response);
            } catch (_) {}
          }
          return handler.next(err);
        },
      ),
    );

    // 2. Güvenlik, Rota Normalizasyonu ve Hata Yönetimi Interceptor'u
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          options.baseUrl = getEffectiveBaseUrl();
          options.path = normalizeEndpointPath(options.path);

          if (_isPublicRoute(options)) {
            options.headers.remove('Authorization');
            return handler.next(options);
          }

          final token = await _storage.read(key: 'jwt_token');
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
        onError: (DioException e, handler) async {
          final statusCode = e.response?.statusCode;

          // 1. 401 Unauthorized -> Sessiz Token Yenileme (Sonsuz döngü korumalı)
          if (statusCode == 401) {
            if (_isPublicRoute(e.requestOptions)) {
              return handler.next(e);
            } else {
              final alreadyRetried = e.requestOptions.extra['auth_retried'] == true;
              if (!alreadyRetried) {
                final refreshed = await _refreshToken();
                if (refreshed) {
                  final newToken = await _storage.read(key: 'jwt_token');
                  final requestOptions = e.requestOptions;
                  requestOptions.extra['auth_retried'] = true;
                  requestOptions.headers['Authorization'] = 'Bearer $newToken';

                  try {
                    final retryResponse = await _dio.fetch(requestOptions);
                    return handler.resolve(retryResponse);
                  } catch (_) {
                    return handler.next(e);
                  }
                }
              }

              await _storage.delete(key: 'jwt_token');
              await _storage.delete(key: 'refresh_token');

              AppSnackBar.showWarning(
                null,
                'Oturum süreniz doldu. Güvenliğiniz için lütfen tekrar giriş yapın.',
              );

              // RoleBasedRouteGuard'ı koruyarak kök rotaya dön ve oturumu sıfırla
              onSessionExpired?.call();
              rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);

              return handler.next(e);
            }
          }

          // 2. 403 Forbidden
          if (statusCode == 403) {
            String forbiddenMsg =
                'Bu işlemi yapmak için yetkiniz bulunmuyor.';
            final responseData = e.response?.data;
            if (responseData is Map<String, dynamic> &&
                responseData.containsKey('detail')) {
              forbiddenMsg = responseData['detail'].toString();
            }

            AppSnackBar.showWarning(null, forbiddenMsg);
            return handler.next(e);
          }

          // 3. 524 / 504 Timeout
          if (statusCode == 524 || statusCode == 504) {
            AppSnackBar.showWarning(
              null,
              'Sunucu işlemi zaman aşımına uğradı (Cloudflare 524). Lütfen tekrar deneyin.',
            );
            return handler.next(e);
          }

          // 4. 500+ Sunucu Hatası
          if (statusCode != null && statusCode >= 500) {
            AppSnackBar.showWarning(
              null,
              'Sunucu şu an meşgul, lütfen tekrar deneyin.',
            );
            return handler.next(e);
          }

          // 5. 404 Not Found Hatası - Oturum ASLA kapatılmaz, Fallback UI tetiklenir!
          if (statusCode == 404) {
            return handler.next(e);
          }

          // 6. Çevrimdışı / Ağ Kopması
          if (DioErrorHandler.isConnectionError(e)) {
            AppSnackBar.showOffline(
              null,
              'Sunucuya ulaşılamıyor (Ağ/Zaman Aşımı). Çevrimdışı moda geçildi.',
            );
            return handler.next(e);
          }

          return handler.next(e);
        },
      ),
    );

    // 3. LogInterceptor (Yalnızca Debug modunda aktif; Release paketinde şifre/JWT/PII sızdırmaz!)
    if (kDebugMode) {
      _dio.interceptors.add(
        LogInterceptor(
          request: true,
          requestHeader: false,
          requestBody: false,
          responseHeader: false,
          responseBody: false,
          error: true,
          logPrint: (obj) => debugPrint('[DIO] $obj'),
        ),
      );
    }
  }

  bool _isPublicRoute(RequestOptions options) {
    final path = options.path.toLowerCase().trim();
    if (path.contains('register-device') || path.contains('/notifications/')) {
      return false;
    }
    return path == '/login' ||
        path == '/api/login' ||
        path == '/register' ||
        path == '/api/register' ||
        path.contains('/refresh-token') ||
        path == '/health' ||
        path == '/api/health' ||
        path == '/app/version' ||
        path == '/api/app/version';
  }

  Future<bool> _refreshToken() async {
    if (_refreshFuture != null) {
      return _refreshFuture!;
    }

    _refreshFuture = () async {
      try {
        final refreshToken = await _storage.read(key: 'refresh_token');
        if (refreshToken == null || refreshToken.isEmpty) {
          return false;
        }

        _refreshDio.options.baseUrl = getEffectiveBaseUrl();

        final response = await _refreshDio.post(
          '/api/refresh-token',
          data: {'refresh_token': refreshToken},
        );

        if (response.statusCode == 200 && response.data != null) {
          final newAccessToken = response.data['access_token'];
          final newRefreshToken = response.data['refresh_token'];

          if (newAccessToken != null && newAccessToken.toString().isNotEmpty) {
            await _storage.write(
              key: 'jwt_token',
              value: newAccessToken.toString(),
            );
          }
          if (newRefreshToken != null &&
              newRefreshToken.toString().isNotEmpty) {
            await _storage.write(
              key: 'refresh_token',
              value: newRefreshToken.toString(),
            );
          }
          return true;
        }
        return false;
      } catch (_) {
        return false;
      } finally {
        _refreshFuture = null;
      }
    }();

    return _refreshFuture!;
  }

  Dio get instance => _dio;
}

final dioClient = DioClient().instance;
