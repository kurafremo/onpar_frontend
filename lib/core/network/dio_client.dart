import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../constants/constants.dart';
import 'dio_error_handler.dart';
import 'in_flight.dart';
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
  /// Eğer API_BASE_URL (--dart-define) sonuna yanlışlıkla `/api` veya `/` eklenmişse temizler
  /// böylece `/api/api/toros/...` kaynaklı 404 hatalarını kökten engeller.
  static String getEffectiveBaseUrl() {
    String url = ApiConstants.baseUrl;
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

  /// Geçici hatada ikinci denemeden önceki bekleme.
  static const Duration retryDelay = Duration(milliseconds: 700);

  /// `Options(extra: DioClient.silent)`: hata köşe bildirimi basmaz (ekran hatayı kendi gösterir).
  static const Map<String, dynamic> silent = {'silent': true};

  /// Arka planda çalışan, kullanıcının başlatmadığı uçlar.
  static const List<String> _backgroundPaths = [
    '/pricing/agent/status',
    '/app/version',
    '/health',
    '/notifications/register-device',
  ];

  /// Hata için köşe bildirimi gösterilmeli mi? İptaller ve arka plan istekleri sessizdir.
  static bool shouldNotify(DioException e) =>
      e.type != DioExceptionType.cancel &&
      e.requestOptions.extra['silent'] != true &&
      !_backgroundPaths.any(e.requestOptions.path.endsWith);

  /// Geçici hata bir kez yeniden denenebilir mi?
  ///
  /// Kayıt yapan istekler (satış, tahsilat...) yalnız sunucuya hiç işlenmediği kesinse tekrarlanır
  /// (429 veya bağlantı hiç kurulamadı). 502/503 ve yanıt zaman aşımında kayıt oluşmuş olabilir;
  /// tekrar denemek mükerrer satış/tahsilat doğurur.
  static bool shouldRetry(DioException e) {
    final options = e.requestOptions;
    if (options.extra['retried'] == true) return false;

    final status = e.response?.statusCode;
    if (status == 429) {
      final wait = int.tryParse(e.response?.headers.value('retry-after') ?? '');
      return wait == null || wait <= 1;
    }
    if (e.type == DioExceptionType.connectionTimeout) return true;

    final isRepeatable = options.method.toUpperCase() == 'GET' ||
        options.path.endsWith('/login');
    return isRepeatable &&
        (status == 502 ||
            status == 503 ||
            e.type == DioExceptionType.sendTimeout ||
            e.type == DioExceptionType.receiveTimeout ||
            e.type == DioExceptionType.connectionError);
  }

  /// Hata teşhisi (yalnız debug): tam adres, durum kodu ve Dio hata türü.
  static void logFailure(DioException e) {
    if (!kDebugMode) return;
    debugPrint(
      '[DIO HATA] ${e.requestOptions.method} ${e.requestOptions.uri} '
      'statusCode=${e.response?.statusCode} type=${e.type}',
    );
  }

  Future<Response<dynamic>> _resend(RequestOptions options) {
    final data = options.data;
    // Gönderilmiş FormData ikinci kez kullanılamaz
    if (data is FormData) options.data = data.clone();
    return _dio.fetch(options);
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

    // 1. Geçici Hatalar ve Prefix Uyumsuzlukları İçin Yeniden Deneme Interceptor'u
    // Kuyruklu (Queued) sürüm KULLANILMAZ: içeriden atılan ikinci istek de hata alırsa aynı
    // kuyruğu bekler ve hem o istek hem sonraki tüm hatalar sonsuza dek askıda kalır.
    _dio.interceptors.add(
      InterceptorsWrapper(
        onError: (DioException err, handler) async {
          final requestOptions = err.requestOptions;
          logFailure(err);

          // A) 404 Rota Yedekleme (Fallback Prefix Retry):
          // Eğer '/api/...' rotası 404 döndüyse ve henüz fallback denenmediyse '/...' rotasını dene
          final alreadyTriedFallback =
              requestOptions.extra['prefix_fallback_tried'] == true;
          if (err.response?.statusCode == 404 && !alreadyTriedFallback) {
            final currentPath = requestOptions.path;
            requestOptions.extra['prefix_fallback_tried'] = true;
            requestOptions.path = currentPath.startsWith('/api/')
                ? currentPath.substring(4) // '/api/toros/...' -> '/toros/...'
                : '/api$currentPath';
            try {
              return handler.resolve(await _resend(requestOptions));
            } on DioException catch (second) {
              // Alternatif rota da 404 ise ilk yanıtın açıklaması korunur
              requestOptions.path = currentPath;
              if (second.response?.statusCode == 404) return handler.next(err);
              return handler.reject(second);
            }
          }

          // B) Geçici hata: kullanıcıya uyarı göstermeden önce bir kez daha dene
          if (shouldRetry(err)) {
            requestOptions.extra['retried'] = true;
            await Future.delayed(retryDelay);
            try {
              return handler.resolve(await _resend(requestOptions));
            } on DioException catch (second) {
              // İkinci deneme tüm interceptor'lardan geçti (uyarı gösterildi); tekrar gösterme
              return handler.reject(second);
            }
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
        onResponse: (response, handler) {
          _releaseInFlightAfterWrite(response.requestOptions);
          return handler.next(response);
        },
        onError: (DioException e, handler) async {
          _releaseInFlightAfterWrite(e.requestOptions);
          final statusCode = e.response?.statusCode;
          final notify = shouldNotify(e);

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

            if (notify) AppSnackBar.showWarning(null, forbiddenMsg);
            return handler.next(e);
          }

          // 3. 524 / 504 Timeout
          if (statusCode == 524 || statusCode == 504) {
            if (notify) {
              AppSnackBar.showWarning(
                null,
                'Sunucu işlemi zaman aşımına uğradı (Cloudflare 524). Lütfen tekrar deneyin.',
              );
            }
            return handler.next(e);
          }

          // 4. 500+ Sunucu Hatası
          if (statusCode != null && statusCode >= 500) {
            if (notify) {
              AppSnackBar.showWarning(
                null,
                DioErrorHandler.serverErrorMessage(statusCode),
              );
            }
            return handler.next(e);
          }

          // 5. 404 Not Found Hatası - Oturum ASLA kapatılmaz, Fallback UI tetiklenir!
          if (statusCode == 404) {
            return handler.next(e);
          }

          // 6. Çevrimdışı / Ağ Kopması
          if (DioErrorHandler.isConnectionError(e)) {
            if (notify) {
              AppSnackBar.showOffline(
                null,
                'Sunucuya ulaşılamıyor (Ağ/Zaman Aşımı). Çevrimdışı moda geçildi.',
              );
            }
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

  static void _releaseInFlightAfterWrite(RequestOptions options) {
    if (options.method.toUpperCase() != 'GET') InFlightRequests.clear();
  }

  bool _isPublicRoute(RequestOptions options) {
    final path = options.path.toLowerCase().trim();
    if (path.contains('register-device') || path.contains('/notifications/')) {
      return false;
    }
    return path == '/login' ||
        path == '/api/login' ||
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
