import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:on_par/core/network/dio_client.dart';
import 'package:on_par/core/services/notification_service.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/network/in_flight.dart';
import '../../../core/utils/snackbar_utils.dart';

const _secureStorage = FlutterSecureStorage();

/// Yönetici/Patron rol adları (backend `api/deps.py::MANAGER_ROLES` ile birebir).
const Set<String> kManagerRoleNames = {
  'admin',
  'patron',
  'owner',
  'yonetici',
  'yönetici',
  'manager',
};

/// Merkezi yetki kontrolü: admin, patron, owner veya yönetici ise `true`.
bool isManagerOrOwner(String? rawRole) =>
    kManagerRoleNames.contains((rawRole ?? '').trim().toLowerCase());

/// Kurumsal ERP Rol Tanımları (RBAC)
enum UserRole {
  admin,
  mechanic,
  partsSales;

  /// JWT veya API'den gelen rol dizgesini standart enum değerine dönüştürür
  static UserRole fromString(String? rawRole) {
    final normalized = (rawRole ?? '').trim().toLowerCase();
    if (isManagerOrOwner(normalized)) return UserRole.admin;
    switch (normalized) {
      case 'mechanic':
      case 'usta':
        return UserRole.mechanic;
      case 'parts_sales':
      case 'çalışan':
      case 'calisan':
      case 'depocu':
      default:
        return UserRole.partsSales;
    }
  }

  String get canonicalName {
    switch (this) {
      case UserRole.admin:
        return 'admin';
      case UserRole.mechanic:
        return 'mechanic';
      case UserRole.partsSales:
        return 'parts_sales';
    }
  }
}

class AppUser {
  final String username;
  final String role;
  final UserRole userRole;

  AppUser({
    required this.username,
    required String role,
  })  : userRole = UserRole.fromString(role),
        role = UserRole.fromString(role).canonicalName;

  bool get isAdmin => userRole == UserRole.admin;

  /// Patron / Yönetici / Owner / Admin tam yetki (bkz. [isManagerOrOwner]).
  bool get isManagerOrOwner => userRole == UserRole.admin;
  bool get isMechanic => userRole == UserRole.mechanic;
  bool get isPartsSales => userRole == UserRole.partsSales;

  /// Modül Erişim Yetkileri (Route Guard Kontrolleri)
  bool get canAccessOnPar => isAdmin || isPartsSales;
  bool get canAccessToros => isAdmin || isMechanic;

  String get roleDisplayTitle {
    switch (userRole) {
      case UserRole.admin:
        return 'Yönetici (Admin)';
      case UserRole.mechanic:
        return 'Toros Servis Ustası (Mechanic)';
      case UserRole.partsSales:
        return 'Yedek Parça Satış (Parts Sales)';
    }
  }

  String get roleBadgeLabel {
    switch (userRole) {
      case UserRole.admin:
        return 'YÖNETİCİ (ADMIN)';
      case UserRole.mechanic:
        return 'TAMİRHANE (MECHANIC)';
      case UserRole.partsSales:
        return 'PARÇA SATIŞ (PARTS SALES)';
    }
  }
}

enum ActiveErpModule { executive, onPar, toros }

/// Aktif Çalışma Alanı (Workspace) Yöneticisi
/// Sadece 'admin' (patron) Patron Ekranı, OnPar ve Toros arasında geçiş yapabilir.
/// Admin giriş yaptığında varsayılan açılış ekranı Patron Ekranı (executive) olur.
/// 'parts_sales' her zaman OnPar'a, 'mechanic' her zaman Toros'a kilitlidir.
class ActiveModuleNotifier extends Notifier<ActiveErpModule> {
  @override
  ActiveErpModule build() {
    final user = ref.watch(authStateProvider);
    if (user == null) {
      return ActiveErpModule.onPar;
    }
    if (user.isAdmin) {
      return ActiveErpModule.executive;
    }
    if (user.isMechanic) {
      return ActiveErpModule.toros;
    }
    return ActiveErpModule.onPar;
  }

  void switchModule(ActiveErpModule module) {
    final user = ref.read(authStateProvider);
    if (user == null) return;

    // RBAC Koruma Kalkanı: Admin olmayan kullanıcılar kendi modülü dışına çıkamaz
    if (!user.isAdmin) {
      state = user.isMechanic ? ActiveErpModule.toros : ActiveErpModule.onPar;
      return;
    }
    if (module != state) AppSnackBar.dismissStale();
    state = module;
  }

  void toggle() {
    final user = ref.read(authStateProvider);
    if (user == null || !user.isAdmin) return;
    switch (state) {
      case ActiveErpModule.executive:
        state = ActiveErpModule.onPar;
        break;
      case ActiveErpModule.onPar:
        state = ActiveErpModule.toros;
        break;
      case ActiveErpModule.toros:
        state = ActiveErpModule.executive;
        break;
    }
  }
}

final activeModuleProvider =
    NotifierProvider<ActiveModuleNotifier, ActiveErpModule>(
  ActiveModuleNotifier.new,
);

Map<String, dynamic> _decodeJwt(String token) {
  final parts = token.split('.');
  if (parts.length != 3) throw Exception('Geçersiz Token Formatı');
  final payload = parts[1];
  final normalized = base64Url.normalize(payload);
  final resp = utf8.decode(base64Url.decode(normalized));
  return json.decode(resp);
}

class AuthNotifier extends Notifier<AppUser?> {
  @override
  AppUser? build() {
    _checkSavedToken();
    return null;
  }

  /// Uygulama açılırken kaydedilmiş token'ları kontrol eder ve gerekirse sessizce yeniler
  Future<void> _checkSavedToken() async {
    final token = await _secureStorage.read(key: 'jwt_token');
    final refreshToken = await _secureStorage.read(key: 'refresh_token');

    if (token != null && token.isNotEmpty) {
      try {
        final decodedData = _decodeJwt(token);
        final exp = decodedData['exp'] as int;
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

        if (now < exp) {
          dioClient.options.headers['Authorization'] = 'Bearer $token';

          state = AppUser(
            username: decodedData['sub']?.toString() ?? '',
            role: decodedData['role']?.toString() ?? 'parts_sales',
          );
          try {
            await NotificationService().registerDeviceToken(authToken: token);
          } catch (e) {
            debugPrint('[AUTH] Başlangıç bildirim cihaz kaydı hatası (sessiz): $e');
          }
          return;
        }
      } catch (_) {}
    }

    if (refreshToken != null && refreshToken.isNotEmpty) {
      try {
        final response = await dioClient.post(
          '/api/refresh-token',
          data: {'refresh_token': refreshToken},
        );

        if (response.statusCode == 200 && response.data != null) {
          final newAccessToken = response.data['access_token'];
          final newRefreshToken = response.data['refresh_token'];

          if (newAccessToken != null && newAccessToken.toString().isNotEmpty) {
            final accToken = newAccessToken.toString();
            await _secureStorage.write(key: 'jwt_token', value: accToken);
            dioClient.options.headers['Authorization'] = 'Bearer $accToken';
          }
          if (newRefreshToken != null && newRefreshToken.toString().isNotEmpty) {
            await _secureStorage.write(
              key: 'refresh_token',
              value: newRefreshToken.toString(),
            );
          }

          final decoded = _decodeJwt(newAccessToken.toString());
          state = AppUser(
            username: decoded['sub']?.toString() ?? '',
            role: decoded['role']?.toString() ?? 'parts_sales',
          );
          try {
            await NotificationService().registerDeviceToken(
              authToken: newAccessToken.toString(),
            );
          } catch (e) {
            debugPrint('[AUTH] Refresh sonrası bildirim cihaz kaydı hatası (sessiz): $e');
          }
          return;
        }
      } catch (_) {
        await logout();
      }
    } else {
      await logout();
    }
  }

  Future<void>? _loginInFlight;

  /// OAuth2 Standart Form-Data ile Güvenli Giriş (/api/login)
  /// Giriş sürerken gelen ikinci çağrı (çift Enter/tıklama) yeni istek açmaz, sürene bağlanır.
  Future<void> login(String username, String password) {
    return _loginInFlight ??= _performLogin(username, password)
        .whenComplete(() => _loginInFlight = null);
  }

  Future<void> _performLogin(String username, String password) async {
    try {
      final cleanUsername = username.trim();

      final formData = {
        'username': cleanUsername,
        'password': password,
      };

      Response response;
      try {
        response = await dioClient.post(
          '/api/login',
          data: formData,
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
          ),
        );
      } on DioException catch (dioErr) {
        if (dioErr.response?.statusCode == 404) {
          response = await dioClient.post(
            '/login',
            data: formData,
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
            ),
          );
        } else {
          rethrow;
        }
      }

      final token = response.data['access_token'];
      final refreshToken = response.data['refresh_token'];

      if (token == null || token.toString().isEmpty) {
        throw Exception('Sunucudan geçerli bir kimlik doğrulama anahtarı alınamadı.');
      }

      final tokenStr = token.toString();

      await _secureStorage.write(key: 'jwt_token', value: tokenStr);
      dioClient.options.headers['Authorization'] = 'Bearer $tokenStr';

      if (refreshToken != null && refreshToken.toString().isNotEmpty) {
        await _secureStorage.write(key: 'refresh_token', value: refreshToken.toString());
      }

      String? extractedRole;
      if (response.data is Map) {
        final data = response.data as Map;
        if (data['user_info'] is Map && data['user_info']['role'] != null) {
          extractedRole = data['user_info']['role'].toString();
        } else if (data['role'] != null) {
          extractedRole = data['role'].toString();
        }
      }

      if (extractedRole == null || extractedRole.isEmpty) {
        try {
          final decodedData = _decodeJwt(tokenStr);
          extractedRole = decodedData['role']?.toString();
        } catch (_) {}
      }

      state = AppUser(
        username: cleanUsername,
        role: extractedRole ?? 'parts_sales',
      );

      try {
        await NotificationService().registerDeviceToken(authToken: tokenStr);
      } catch (notifErr) {
        debugPrint('[AUTH] Cihaz bildirim kaydı hatası (login akışı bozulmadı): $notifErr');
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401 || e.response?.statusCode == 400) {
        final serverDetail =
            e.response?.data is Map && e.response?.data['detail'] != null
                ? e.response?.data['detail']
                : 'Hatalı Kullanıcı Adı veya Şifre!';
        throw Exception(serverDetail);
      } else if (e.response?.statusCode == 429) {
        final detail = e.response?.data is Map
            ? e.response?.data['detail']
            : 'Çok fazla deneme yapıldı. Lütfen bekleyin.';
        throw Exception(detail);
      } else {
        throw Exception(DioErrorHandler.getErrorMessage(e));
      }
    }
  }

  /// Yeni personel hesabı (/api/register) — sunucu yalnız Patron/Yönetici oturumundan kabul eder.
  /// Güvenlik (Faz 7): Yönetici yetkisi asla istemcide verilmez; master_key sunucuda doğrulanır.
  Future<void> register(
    String username,
    String password, {
    String? masterKey,
    String selectedRole = 'parts_sales',
  }) async {
    try {
      final cleanUsername = username.trim();
      final cleanMasterKey = masterKey?.trim();
      final requestedRole = (cleanMasterKey != null && cleanMasterKey.isNotEmpty)
          ? 'patron'
          : UserRole.fromString(selectedRole).canonicalName;

      final payload = <String, dynamic>{
        'username': cleanUsername,
        'password': password,
        'role': requestedRole,
        if (cleanMasterKey != null && cleanMasterKey.isNotEmpty)
          'master_key': cleanMasterKey,
      };

      try {
        await dioClient.post(
          '/api/register',
          data: payload,
        );
      } on DioException catch (dioErr) {
        if (dioErr.response?.statusCode == 404) {
          await dioClient.post('/register', data: payload);
        } else {
          rethrow;
        }
      }
    } on DioException catch (e) {
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final payload = {
      'current_password': currentPassword,
      'new_password': newPassword,
    };
    try {
      try {
        await dioClient.post('/api/auth/change-password', data: payload);
      } on DioException catch (dioErr) {
        if (dioErr.response?.statusCode == 404) {
          await dioClient.post('/auth/change-password', data: payload);
        } else {
          rethrow;
        }
      }
    } on DioException catch (e) {
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  Future<void> logout() async {
    await _secureStorage.delete(key: 'jwt_token');
    await _secureStorage.delete(key: 'refresh_token');
    dioClient.options.headers.remove('Authorization');
    // Süren istekler eski kullanıcıya aittir; sonraki oturum onlara bağlanmasın
    InFlightRequests.clear();
    state = null;
    rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
  }
}

final authStateProvider = NotifierProvider<AuthNotifier, AppUser?>(() {
  return AuthNotifier();
});

final userRoleProvider = Provider<AsyncValue<String>>((ref) {
  final user = ref.watch(authStateProvider);
  if (user == null) {
    return const AsyncData('parts_sales');
  }
  return AsyncData(user.role);
});
