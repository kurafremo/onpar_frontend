import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/spare_parts/models/sale_record_model.dart';
import '../../features/spare_parts/models/spare_part_model.dart';
import '../network/dio_client.dart';
import '../utils/snackbar_utils.dart';
import 'local_database_helper.dart';

/// Çevrimdışı Kuyruk ve Senkronizasyon Yöneticisi (Enterprise Offline Sync Engine - SQLite Powered)
/// Bellek şişmesini (RAM leak/OOM) önlemek için SQLite disk tabanlı mimari kullanır.
class OfflineSyncManager {
  static final OfflineSyncManager _instance = OfflineSyncManager._internal();
  factory OfflineSyncManager() => _instance;
  OfflineSyncManager._internal();

  final LocalDatabaseHelper _dbHelper = LocalDatabaseHelper();
  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  /// Bekleyen satış sayısını döner (Disk üzerinden COUNT)
  Future<int> getPendingQueueCount() async {
    if (!LocalDatabaseHelper.isSupportedPlatform) return 0;
    try {
      return await _dbHelper.getQueueCount();
    } catch (_) {
      return 0;
    }
  }

  /// Satışı yerel SQLite kuyruğuna ekler (FIFO)
  Future<void> enqueueSale(SaleRecord record) async {
    if (!LocalDatabaseHelper.isSupportedPlatform) {
      AppSnackBar.showError(
        null,
        'Sunucuya ulaşılamıyor. Lütfen internet bağlantınızı kontrol edip satışı tekrar deneyin.',
      );
      return;
    }
    await _dbHelper.enqueueSale(record);

    AppSnackBar.showOffline(
      null,
      'İnternet yok: Satış SQLite disk kuyruğuna kaydedildi. Bağlantı kurulduğunda sunucuya aktarılacak.',
    );
  }

  /// Toplu satışları yerel SQLite kuyruğuna ekler
  Future<void> enqueueBulkSale(List<SaleRecord> records) async {
    if (!LocalDatabaseHelper.isSupportedPlatform) {
      AppSnackBar.showError(
        null,
        'Sunucuya ulaşılamıyor. Lütfen internet bağlantınızı kontrol edip satışı tekrar deneyin.',
      );
      return;
    }
    await _dbHelper.enqueueBulkSale(records);

    AppSnackBar.showOffline(
      null,
      '${records.length} parça SQLite kuyruğuna alındı. Ağ açıldığında otomatik senkronize edilecek.',
    );
  }

  /// Ağ geri geldiğinde bekleyen kuyruktaki tüm satışları sırayla sunucuya gönderir (FIFO)
  Future<int> syncPendingSales() async {
    if (!LocalDatabaseHelper.isSupportedPlatform) return 0;
    if (_isSyncing) return 0;
    _isSyncing = true;

    try {
      final pendingQueue = await _dbHelper.getPendingSalesQueue();
      if (pendingQueue.isEmpty) {
        _isSyncing = false;
        return 0;
      }

      int successCount = 0;

      for (final row in pendingQueue) {
        final queueId = row['id'] as int;
        try {
          final parsedPartId = int.tryParse(row['part_id']?.toString() ?? '');
          if (parsedPartId == null) {
            await _dbHelper.removeSaleFromQueue(queueId);
            continue;
          }
          final payload = {
            'spare_part_id': parsedPartId,
            'quantity': row['quantity'],
            'unit_price': row['unit_price'],
            'payment_method': row['payment_method'] ?? 'Nakit',
            if (row['customer_id'] != null) 'customer_id': row['customer_id'],
            if (row['notes'] != null) 'note': row['notes'],
          };

          await dioClient.post('/api/sales', data: payload);
          await _dbHelper.removeSaleFromQueue(queueId);
          successCount++;
        } catch (e) {
          if (kDebugMode) {
            debugPrint('SQLite kuyruğundaki satış ($queueId) senkronize edilemedi: $e');
          }
        }
      }

      if (successCount > 0) {
        AppSnackBar.showSuccess(
          null,
          'Senkronizasyon Başarılı: $successCount adet çevrimdışı satış sunucuya aktarıldı!',
        );
      }

      return successCount;
    } finally {
      _isSyncing = false;
    }
  }

  /// Stok kataloğunu SQLite tablosuna batch olarak yazar (RAM şişmez, diske saklanır)
  Future<void> cacheSpareParts(List<SparePart> parts) async {
    if (!LocalDatabaseHelper.isSupportedPlatform) return;
    try {
      await _dbHelper.upsertSpareParts(parts);
    } catch (e) {
      debugPrint('SQLite stok önbelleğe alma hatası: $e');
    }
  }

  /// Çevrimdışı durumdayken diskten 50'şerli (LIMIT/OFFSET) sayfalama ile okur
  Future<List<SparePart>> getCachedSparePartsPaged({
    String query = '',
    String? brand,
    int limit = 50,
    int offset = 0,
  }) async {
    if (!LocalDatabaseHelper.isSupportedPlatform) return [];
    try {
      return await _dbHelper.getSparePartsPaged(
        query: query,
        brand: brand,
        limit: limit,
        offset: offset,
      );
    } catch (e) {
      debugPrint('SQLite önbellek okuma hatası: $e');
      return [];
    }
  }

  /// Çevrimdışı durumdayken kritik stok listesini diskten okur
  Future<List<SparePart>> getCachedCriticalParts() async {
    if (!LocalDatabaseHelper.isSupportedPlatform) return [];
    try {
      return await _dbHelper.getCriticalStockParts();
    } catch (e) {
      debugPrint('SQLite kritik stok okuma hatası: $e');
      return [];
    }
  }
}

/// Riverpod Sağlayıcısı
final offlineSyncManagerProvider = Provider<OfflineSyncManager>((ref) {
  return OfflineSyncManager();
});

/// Bekleyen kuyruktaki satış adedini dinleyen Notifier
class OfflineQueueCountNotifier extends Notifier<int> {
  @override
  int build() {
    _loadCount();
    return 0;
  }

  Future<void> _loadCount() async {
    final count = await OfflineSyncManager().getPendingQueueCount();
    state = count;
  }

  Future<void> refresh() async {
    await _loadCount();
  }
}

final offlineQueueCountProvider =
    NotifierProvider<OfflineQueueCountNotifier, int>(() {
  return OfflineQueueCountNotifier();
});
