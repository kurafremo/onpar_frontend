import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/spare_part_model.dart';
import '../repositories/spare_part_repository.dart';
import '../models/sale_record_model.dart';

final sparePartRepositoryProvider = Provider<SparePartRepository>((ref) {
  return SparePartRepository();
});

class SearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';
  void updateQuery(String query) => state = query;
}

final searchQueryProvider = NotifierProvider<SearchQueryNotifier, String>(() {
  return SearchQueryNotifier();
});

class SparePartsNotifier extends AsyncNotifier<List<SparePart>> {
  int _skip = 0;
  final int _limit = 50;
  bool _hasMore = true;
  bool _isFetchingMore = false;

  bool get hasMore => _hasMore;
  bool get isFetchingMore => _isFetchingMore;

  @override
  Future<List<SparePart>> build() async {
    _skip = 0;
    _hasMore = true;
    final query = ref.read(searchQueryProvider);
    final repository = ref.read(sparePartRepositoryProvider);
    
    final initialParts = await repository.getSpareParts(query: query, skip: _skip, limit: _limit);
    if (initialParts.length < _limit) _hasMore = false;
    return initialParts;
  }

  Future<void> search(String query) async {
    ref.read(searchQueryProvider.notifier).updateQuery(query);
    _skip = 0;
    _hasMore = true;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final repository = ref.read(sparePartRepositoryProvider);
      final parts = await repository.getSpareParts(query: query, skip: _skip, limit: _limit);
      if (parts.length < _limit) _hasMore = false;
      return parts;
    });
  }

  Future<void> fetchMore() async {
    if (!_hasMore || _isFetchingMore || state.isLoading || state.hasError) return;

    _isFetchingMore = true;
    _skip += _limit; 

    try {
      final query = ref.read(searchQueryProvider);
      final repository = ref.read(sparePartRepositoryProvider);
      final newParts = await repository.getSpareParts(query: query, skip: _skip, limit: _limit);

      if (newParts.isEmpty || newParts.length < _limit) _hasMore = false;
      if (newParts.isNotEmpty) {
        state = AsyncValue.data([...state.value ?? [], ...newParts]); 
      }
    } catch (e) {
      _skip -= _limit; 
    } finally {
      _isFetchingMore = false;
    }
  }

  Future<SparePart> addPart(
    SparePart newPart, {
    Map<String, dynamic>? barcodeSelection,
  }) async {
    try {
      final repository = ref.read(sparePartRepositoryProvider);
      final createdPart = await repository.addSparePart(
        newPart,
        barcodeSelection: barcodeSelection,
      );

      final currentList = state.value ?? [];
      state = AsyncValue.data([createdPart, ...currentList]);

      ref.invalidate(brandSummaryProvider);
      ref.invalidate(brandPartsProvider);
      ref.invalidate(criticalSparePartsProvider);
      ref.invalidateSelf();
      return createdPart;
    } catch (e) {
      rethrow;
    }
  }

  Future<void> updatePart(SparePart updatedPart) async {
    try {
      final repository = ref.read(sparePartRepositoryProvider);
      await repository.updateSparePart(updatedPart);

      final currentList = state.value ?? [];
      state = AsyncValue.data(
        currentList.map((p) => p.id == updatedPart.id ? updatedPart : p).toList(),
      );

      ref.invalidate(brandSummaryProvider);
      ref.invalidate(brandPartsProvider);
      ref.invalidate(criticalSparePartsProvider);
      ref.invalidateSelf();
    } catch (e) {
      rethrow;
    }
  }

  Future<void> deletePart(String partId) async {
    try {
      final repository = ref.read(sparePartRepositoryProvider);
      await repository.deleteSparePart(partId);

      final currentList = state.value ?? [];
      state = AsyncValue.data(currentList.where((p) => p.id != partId).toList());

      ref.invalidate(brandSummaryProvider);
      ref.invalidate(brandPartsProvider);
      ref.invalidate(criticalSparePartsProvider);
      ref.invalidateSelf();
    } catch (e) {
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  Future<void> recordSale(SaleRecord record) async {
    try {
      final repository = ref.read(sparePartRepositoryProvider);
      await repository.recordSale(record);
      ref.invalidate(offlineQueueCountProvider);
      ref.invalidate(brandSummaryProvider);
      ref.invalidate(brandPartsProvider);
      ref.invalidate(criticalSparePartsProvider);
      ref.invalidate(salesDataVersionProvider);
      ref.invalidateSelf();
    } catch (e) {
      if (DioErrorHandler.isConnectionError(e)) {
        await OfflineSyncManager().enqueueSale(record);
        ref.invalidate(offlineQueueCountProvider);
        return;
      }
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  Future<void> recordBulkSale(List<SaleRecord> records) async {
    try {
      final repository = ref.read(sparePartRepositoryProvider);
      await repository.recordBulkSale(records);
      ref.invalidate(offlineQueueCountProvider);
      ref.invalidate(brandSummaryProvider);
      ref.invalidate(brandPartsProvider);
      ref.invalidate(criticalSparePartsProvider);
      ref.invalidate(salesDataVersionProvider);
      ref.invalidateSelf();
    } catch (e) {
      if (DioErrorHandler.isConnectionError(e)) {
        await OfflineSyncManager().enqueueBulkSale(records);
        ref.invalidate(offlineQueueCountProvider);
        return;
      }
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  Future<Map<String, dynamic>> cleanupDuplicates() async {
    final repository = ref.read(sparePartRepositoryProvider);
    final result = await repository.cleanupDuplicates();
    ref.invalidate(brandSummaryProvider);
    ref.invalidate(brandPartsProvider);
    ref.invalidateSelf();
    return result;
  }

  Future<Map<String, dynamic>> fixUnassignedBrands() async {
    final repository = ref.read(sparePartRepositoryProvider);
    final result = await repository.fixUnassignedBrands();
    ref.invalidate(brandSummaryProvider);
    ref.invalidate(brandPartsProvider);
    ref.invalidateSelf();
    return result;
  }

  Future<void> updateBrandName(String oldBrand, String newBrand) async {
    try {
      final repository = ref.read(sparePartRepositoryProvider);
      await repository.updateBrandName(oldBrand, newBrand);
      ref.invalidate(brandSummaryProvider);
      ref.invalidate(brandPartsProvider);
      ref.invalidateSelf();
    } catch (e) {
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  Future<void> deleteBrand(String brandName) async {
    try {
      final repository = ref.read(sparePartRepositoryProvider);
      await repository.deleteBrand(brandName);
      ref.invalidate(brandSummaryProvider);
      ref.invalidate(brandPartsProvider);
      ref.invalidateSelf();
    } catch (e) {
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  Future<void> deleteSale(SaleRecord record, {required String reason}) async {
    try {
      if (record.id == null) return;
      final repository = ref.read(sparePartRepositoryProvider);
      await repository.deleteSale(record.id!, reason: reason);
      ref.invalidate(salesDataVersionProvider);
      ref.invalidateSelf();
    } catch (e) {
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  Future<void> updateExistingSale(String saleId, SaleRecord updatedRecord, {required String reason}) async {
    try {
      final repository = ref.read(sparePartRepositoryProvider);
      await repository.updateSale(saleId, updatedRecord, reason: reason);
      ref.invalidate(brandSummaryProvider);
      ref.invalidate(brandPartsProvider);
      ref.invalidate(salesDataVersionProvider);
      ref.invalidateSelf();
    } catch (e) {
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }
}

final sparePartsProvider = AsyncNotifierProvider<SparePartsNotifier, List<SparePart>>(() {
  return SparePartsNotifier();
});

class BrandPartsNotifier extends AsyncNotifier<List<SparePart>> {
  final String brand;
  BrandPartsNotifier(this.brand);

  int _skip = 0;
  final int _limit = 50;
  bool _hasMore = true;
  bool _isFetchingMore = false;

  bool get hasMore => _hasMore;
  bool get isFetchingMore => _isFetchingMore;

  @override
  Future<List<SparePart>> build() async {
    _skip = 0;
    _hasMore = true;
    _isFetchingMore = false;
    final repository = ref.read(sparePartRepositoryProvider);
    final initialParts = await repository.getSpareParts(brand: brand, skip: _skip, limit: _limit);
    if (initialParts.length < _limit) _hasMore = false;
    return initialParts;
  }

  Future<void> init([String? brandName]) async {
    _skip = 0;
    _hasMore = true;
    _isFetchingMore = false;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final repository = ref.read(sparePartRepositoryProvider);
      final targetBrand = (brandName != null && brandName.isNotEmpty) ? brandName : brand;
      final initialParts = await repository.getSpareParts(brand: targetBrand, skip: _skip, limit: _limit);
      if (initialParts.length < _limit) _hasMore = false;
      return initialParts;
    });
  }

  Future<void> fetchNextPage() async {
    if (!_hasMore || _isFetchingMore || state.isLoading || state.hasError) return;

    _isFetchingMore = true;
    _skip += _limit;

    try {
      final repository = ref.read(sparePartRepositoryProvider);
      final newParts = await repository.getSpareParts(brand: brand, skip: _skip, limit: _limit);

      if (newParts.isEmpty || newParts.length < _limit) _hasMore = false;
      if (newParts.isNotEmpty) {
        state = AsyncValue.data([...state.value ?? [], ...newParts]);
      }
    } catch (e) {
      _skip -= _limit;
    } finally {
      _isFetchingMore = false;
    }
  }

  Future<void> fetchMoreBrandParts() async {
    await fetchNextPage();
  }
}

final brandPartsProvider = AsyncNotifierProvider.family<BrandPartsNotifier, List<SparePart>, String>(
  (brand) => BrandPartsNotifier(brand),
);

final brandSummaryProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final repo = ref.read(sparePartRepositoryProvider);
  return await repo.getBrandsSummary();
});

/// Veritabanındaki TÜM kritik ve tükenen parçaları (ilk 50 sayfa sınırına takılmadan, arama sorgusundan bağımsız) getirir.
final criticalSparePartsProvider = FutureProvider<List<SparePart>>((ref) async {
  final repo = ref.read(sparePartRepositoryProvider);
  return await repo.getSpareParts(criticalOnly: true, limit: 500);
});

/// Satış verisinin sürümü. Satış yazan her işlemden sonra yalnız BU geçersiz kılınır; ekranda olan satış
/// listeleri (ana sayfa/aylık liste ve satış defteri sayfası) kendiliğinden tazelenir.
final salesDataVersionProvider = Provider<Object>((_) => Object());

/// Son satışların ortak kaynağı (anahtar: normalize plaka, boş = filtresiz): ana sayfa özeti ve aylık liste.
/// Satış defteri bunu kullanmaz, `salesLedgerPageProvider` ile sunucudan sayfa sayfa okur.
final salesHistoryProvider = FutureProvider.autoDispose.family<List<SaleRecord>, String>((ref, plate) {
  ref.watch(salesDataVersionProvider);
  final repository = ref.read(sparePartRepositoryProvider);
  return plate.isEmpty ? repository.getSalesHistory() : repository.getSalesHistory(plate: plate, limit: 500);
});

final dailySalesProvider = FutureProvider<List<SaleRecord>>((ref) async {
  final allSales = await ref.watch(salesHistoryProvider('').future);
  final now = DateTime.now();
  final startOfDay = DateTime(now.year, now.month, now.day);
  final endOfDay = startOfDay.add(const Duration(days: 1));
  return allSales.where((s) {
    if (s.createdAt == null) return false;
    final local = s.createdAt!.toLocal();
    return !local.isBefore(startOfDay) && local.isBefore(endOfDay);
  }).toList();
});

class SelectedMonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }
  void updateMonth(DateTime newMonth) => state = newMonth;
}

final selectedMonthProvider = NotifierProvider<SelectedMonthNotifier, DateTime>(() => SelectedMonthNotifier());

final monthlySalesProvider = FutureProvider.autoDispose<List<SaleRecord>>((ref) async {
  final selectedMonth = ref.watch(selectedMonthProvider);
  final allSales = await ref.watch(salesHistoryProvider('').future);
  final startOfMonth = DateTime(selectedMonth.year, selectedMonth.month, 1);
  final endOfMonth = DateTime(selectedMonth.year, selectedMonth.month + 1, 1);
  final filteredSales = allSales.where((sale) {
    if (sale.createdAt == null) return false;
    final local = sale.createdAt!.toLocal();
    return !local.isBefore(startOfMonth) && local.isBefore(endOfMonth);
  }).toList();
  filteredSales.sort((a, b) => b.createdAt!.compareTo(a.createdAt!));
  return filteredSales;
});