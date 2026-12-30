import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Dio ve Ağ Hatalarını Yöneten Kurumsal Hata Dönüştürücü
class DioErrorHandler {
  /// 5xx köşe bildirimi: "meşgul" yalnız geçici kodlarda söylenir; 500 gerçek bir sunucu hatasıdır.
  static String serverErrorMessage(int statusCode) => statusCode == 500
      ? 'Sunucuda beklenmeyen bir hata oluştu (HTTP 500). Tekrarlarsa yöneticinize bildirin.'
      : 'Sunucu şu an meşgul, lütfen tekrar deneyin. (HTTP $statusCode)';

  /// Satış gönderilirken bağlantı koptuysa gösterilecek açıklama. İstek sunucuya ulaşmış
  /// olabilecekse "kaydedilmedi" denmez: kasiyer satışı körlemesine tekrar girip ikiye katlamasın.
  static String saleConnectionFailureMessage(DioException e) {
    final cause = '${e.message} ${e.error}'.toLowerCase();
    final neverSent = e.type == DioExceptionType.connectionTimeout ||
        cause.contains('failed host lookup') ||
        cause.contains('connection refused') ||
        cause.contains('network is unreachable');
    return neverSent
        ? 'Sunucuya ulaşılamadı, satış KAYDEDİLMEDİ. İnterneti kontrol edip tekrar deneyin.'
        : 'Sunucudan yanıt alınamadı, satış kaydedilmiş olabilir. '
            'Tekrar denemeden önce Satış Defteri\'ni kontrol edin.';
  }

  /// Hatayı kullanıcı dostu Türkçe açıklamaya dönüştürür
  static String getErrorMessage(dynamic error) {
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
          return 'Sunucu yanıt vermiyor. Bağlantı zaman aşımına uğradı (Timeout).';
        case DioExceptionType.receiveTimeout:
          return 'Sunucudan veri alma süresi doldu (Receive Timeout).';
        case DioExceptionType.connectionError:
          return 'Sunucuya bağlanılamadı. İnternet bağlantınızı veya VPN/Tünel durumunu kontrol edin.';
        case DioExceptionType.badCertificate:
          return 'Güvenlik sertifikası doğrulanamadı (SSL/TLS Hatası).';
        case DioExceptionType.cancel:
          return 'İstek iptal edildi.';
        case DioExceptionType.badResponse:
          final statusCode = error.response?.statusCode;
          final responseData = error.response?.data;

          String? serverDetail;
          if (responseData is Map<String, dynamic> &&
              responseData.containsKey('detail')) {
            final rawDetail = responseData['detail'];
            if (rawDetail is List && rawDetail.isNotEmpty) {
              final first = rawDetail.first;
              if (first is Map && first['msg'] != null) {
                serverDetail = first['msg'].toString();
              } else {
                serverDetail = first.toString();
              }
            } else if (rawDetail is Map && rawDetail['message'] != null) {
              // Toplu işlem reddi: {"message": ..., "problems": [{"id", "reason"}]}
              final issues = (rawDetail['problems'] ?? rawDetail['conflicts']);
              final reasons = issues is List
                  ? issues
                      .whereType<Map>()
                      .map((p) => p['reason']?.toString())
                      .whereType<String>()
                      .toSet()
                      .take(3)
                      .join('; ')
                  : '';
              serverDetail = reasons.isEmpty
                  ? rawDetail['message'].toString()
                  : '${rawDetail['message']} ($reasons)';
            } else if (rawDetail != null) {
              serverDetail = rawDetail.toString();
            }
          }

          switch (statusCode) {
            case 400:
              return serverDetail ??
                  'Geçersiz istek gönderildi. Lütfen girdiğiniz bilgileri kontrol edin.';
            case 401:
              return serverDetail ??
                  'Oturum süreniz doldu veya yetkisiz işlem. Lütfen tekrar giriş yapın.';
            case 403:
              return serverDetail ??
                  'Bu işlemi yapmak için yetkiniz bulunmuyor.';
            case 404:
              if (serverDetail != null &&
                  serverDetail.toLowerCase() != 'not found') {
                return serverDetail;
              }
              return 'Aranan kayıt veya sayfa bulunamadı (HTTP 404).';
            case 409:
              return serverDetail ??
                  'Çakışma hatası: Bu kayıt sistemde zaten mevcut olabilir.';
            case 422:
              return serverDetail ??
                  'Doğrulama hatası: Gönderilen form veya sayısal değerler geçersiz.';
            case 429:
              return serverDetail ??
                  'Çok fazla istek gönderildi. Lütfen biraz bekleyip tekrar deneyin.';
            case 502:
              return serverDetail ??
                  'Geçit hatası (Bad Gateway 502): Sunucu servisleri yeniden başlıyor olabilir.';
            case 503:
              return serverDetail ??
                  'Sunucu şu an bakımda veya aşırı yüklü (503). Lütfen tekrar deneyin.';
            case 504:
            case 524:
              return serverDetail ??
                  'İşlem zaman aşımına uğradı (Cloudflare 524). Sunucu işlemi tamamlayamadı.';
            case 522:
              return serverDetail ??
                  'Cloudflare tünel bağlantısı kurulamadı (522). Sunucu açık olmayabilir.';
            case 500:
              return serverDetail ??
                  'Sunucu iç hatası (500). Lütfen sistem yöneticisine bildirin.';
            default:
              return serverDetail ?? 'Sunucu hatası: HTTP $statusCode';
          }
        case DioExceptionType.unknown:
        default:
          final msg = error.message?.toLowerCase() ?? '';
          if (msg.contains('socket') ||
              msg.contains('failed host lookup') ||
              msg.contains('connection closed')) {
            return 'Ağ bağlantısı koptu. İnternetinizi veya VPN durumunu kontrol edin.';
          }
          return 'Beklenmeyen bir ağ hatası oluştu. Lütfen tekrar deneyin.';
      }
    }

    if (error is FormatException) {
      return 'Veri formatı hatalı işlendi.';
    }

    String msg = error.toString();
    final technical = _technicalMessage(error, msg);
    if (technical != null) {
      if (kDebugMode) debugPrint('[HATA] $msg');
      return technical;
    }
    msg = msg.replaceAll(RegExp(r'^Exception:\s*'), '');
    msg = msg.replaceAll(RegExp(r'^API Hatası:\s*'), '');
    if (msg.contains('DioException') || msg.contains('bad response')) {
      if (msg.contains('524') || msg.contains('504')) {
        return 'İşlem zaman aşımına uğradı (Cloudflare 524).';
      }
      if (msg.contains('500') || msg.contains('502') || msg.contains('503')) {
        return 'Sunucu şu an meşgul, lütfen tekrar deneyin.';
      }
      if (msg.contains('404')) {
        return 'Sayfa Bulunamadı veya Henüz Yapım Aşamasında (HTTP 404).';
      }
      return 'Sunucuyla iletişim kurulurken bir hata oluştu.';
    }
    return msg.trim();
  }

  /// Dart/işletim sistemi kaynaklı İngilizce hata metninin Türkçe karşılığı; kullanıcıya yönelik
  /// yazılmış mesajlarda (Exception('...') vb.) null döner.
  static String? _technicalMessage(dynamic error, String text) {
    if (text.contains('SocketException') || text.contains('HandshakeException')) {
      return 'Ağ bağlantısı koptu. İnternetinizi veya VPN durumunu kontrol edin.';
    }
    if (text.contains('TimeoutException')) {
      return 'Sunucu zamanında yanıt vermedi. Lütfen tekrar deneyin.';
    }
    if (error is TypeError ||
        error is NoSuchMethodError ||
        error is RangeError ||
        text.contains('is not a subtype of') ||
        text.contains('NoSuchMethodError')) {
      return 'Sunucudan gelen veri işlenemedi. Tekrarlarsa yöneticinize bildirin.';
    }
    return null;
  }

  /// Sunucu bu ekranın ihtiyaç duyduğu ucu henüz tanımıyor (istemci sunucudan yeni).
  static bool isServerOutdatedError(dynamic error) =>
      error.toString().toLowerCase().contains('sunucu güncel değil');

  /// Hatanın HTTP 404 Not Found kaynaklı olup olmadığını tespit eder
  static bool isNotFoundError(dynamic error) {
    if (error is DioException) {
      return error.response?.statusCode == 404;
    }
    final str = error.toString().toLowerCase();
    return str.contains('404') ||
        str.contains('not found') ||
        str.contains('sayfa bulunamadı');
  }

  /// Hatayı analiz ederek bağlantı kopukluğu (offline) durumu olup olmadığını belirler
  static bool isConnectionError(dynamic error) {
    if (error is DioException) {
      if (error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout) {
        return true;
      }
      if (error.type == DioExceptionType.unknown) {
        final msg = (error.message ?? error.error?.toString() ?? '').toLowerCase();
        return msg.contains('socketexception') ||
            msg.contains('failed host lookup') ||
            msg.contains('connection refused') ||
            msg.contains('network is unreachable');
      }
      return false;
    }
    final str = error.toString().toLowerCase();
    return str.contains('socketexception') ||
        str.contains('connection refused') ||
        str.contains('failed host lookup') ||
        str.contains('network is unreachable') ||
        str.contains('timed out');
  }
}
