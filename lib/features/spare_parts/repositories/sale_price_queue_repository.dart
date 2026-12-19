import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/sale_price_queue_model.dart';
import '../providers/auth_provider.dart';

/// Satış Fiyatı Güncelleme uçları (yalnız Patron/Yönetici).
class SalePriceQueueRepository {
  static const _base = '/api/sale-price-queue';

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  static Map<String, dynamic> _map(Object? v) => Map<String, dynamic>.from(v as Map);

  Future<SaleQueueData> list({SaleQueueStatus status = SaleQueueStatus.pending, String baseCost = 'LAST'}) =>
      _guard(() async {
        final res = await dioClient.get(
          _base,
          queryParameters: {'status': status.code, 'base_cost': baseCost, 'limit': 1000},
        );
        return SaleQueueData.fromJson(_map(res.data));
      });

  Future<int> count() => _guard(() async {
        final res = await dioClient.get('$_base/count');
        return (_map(res.data)['pending'] as num?)?.toInt() ?? 0;
      });

  /// Öneriyi yeniden hesaplar; sunucuda hiçbir şey kaydedilmez.
  Future<List<SaleQueueItem>> suggest({
    required List<int> ids,
    required String baseCost,
    required String mode,
    double? percent,
    int? roundTo,
  }) =>
      _guard(() async {
        final res = await dioClient.post('$_base/suggest', data: {
          'ids': ids,
          'base_cost': baseCost,
          'mode': mode,
          'percent': ?percent,
          'round_to': ?roundTo,
        });
        return [for (final e in _map(res.data)['items'] as List) SaleQueueItem.fromJson(_map(e))];
      });

  Future<String> apply({
    required List<SalePriceChange> changes,
    required String baseCost,
    required bool allowBelowCost,
  }) =>
      _guard(() async {
        final res = await dioClient.post('$_base/apply', data: {
          'items': [for (final c in changes) c.toJson()],
          'base_cost': baseCost,
          'allow_below_cost': allowBelowCost,
        });
        return '${_map(res.data)['message'] ?? 'Satış fiyatları onaylandı.'}';
      });

  Future<String> dismiss(List<int> ids) => _guard(() async {
        final res = await dioClient.post('$_base/dismiss', data: {'ids': ids});
        return '${_map(res.data)['message'] ?? 'Kuyruktan çıkarıldı.'}';
      });

  Future<String> add(int partId) => _guard(() async {
        final res = await dioClient.post(_base, data: {'spare_part_id': partId});
        return '${_map(res.data)['message'] ?? 'Ürün kuyruğa eklendi.'}';
      });
}

final salePriceQueueRepositoryProvider =
    Provider<SalePriceQueueRepository>((ref) => SalePriceQueueRepository());

/// Menü rozeti: satış fiyatı bekleyen ürün sayısı.
final salePriceQueueCountProvider = FutureProvider<int>(
  (ref) async {
    if (!(ref.watch(authStateProvider)?.isAdmin ?? false)) return 0;
    return ref.read(salePriceQueueRepositoryProvider).count();
  },
  retry: (_, _) => null, // eski sunucuda uç yoktur; rozet görünmez
);
