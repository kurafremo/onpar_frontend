import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/supplier_model.dart';
import '../models/supplier_transaction_model.dart';
import '../models/spare_part_model.dart';
import '../repositories/supplier_repository.dart';

final supplierRepositoryProvider = Provider<SupplierRepository>((ref) {
  return SupplierRepository();
});

class SupplierNotifier extends AsyncNotifier<List<Supplier>> {
  @override
  Future<List<Supplier>> build() async {
    final repo = ref.read(supplierRepositoryProvider);
    return await repo.getSuppliers();
  }

  /// Yeni Tedarikçi Ekleme
  Future<Supplier> addSupplier(Supplier supplier) async {
    try {
      final repo = ref.read(supplierRepositoryProvider);
      final created = await repo.addSupplier(supplier);
      ref.invalidateSelf();
      return created;
    } catch (e) {
      rethrow;
    }
  }

  /// Tedarikçi Bilgilerini Güncelleme
  Future<Supplier> updateSupplier(Supplier supplier) async {
    if (supplier.id == null) {
      throw Exception('Güncellenecek tedarikçinin ID bilgisi eksik!');
    }

    try {
      final repo = ref.read(supplierRepositoryProvider);
      final updated = await repo.updateSupplier(supplier);
      ref.invalidateSelf();
      ref.invalidate(supplierHistoryProvider(supplier.id!));
      return updated;
    } catch (e) {
      rethrow;
    }
  }

  /// Tedarikçi Silme (Soft-Delete)
  Future<void> deleteSupplier(dynamic id) async {
    try {
      final repo = ref.read(supplierRepositoryProvider);
      await repo.deleteSupplier(id);
      ref.invalidateSelf();
    } catch (e) {
      rethrow;
    }
  }

  /// Tedarikçi Cari Hareketi Ekleme (Ödeme Yap / Tediye, Mal Alımı, İade)
  Future<void> addTransaction({
    required dynamic supplierId,
    required double amount,
    required String transactionType, // 'ODEME', 'MAL_ALIMI', 'IADE', 'DEVIR'
    String paymentMethod = 'Nakit',
    String? documentNo,
    String? description,
  }) async {
    try {
      final repo = ref.read(supplierRepositoryProvider);
      await repo.addTransaction(
        supplierId: supplierId,
        amount: amount,
        transactionType: transactionType,
        paymentMethod: paymentMethod,
        documentNo: documentNo,
        description: description,
      );
      // Tedarikçi listesini ve açık ekstreyi yenile
      ref.invalidateSelf();
      ref.invalidate(supplierHistoryProvider(supplierId.toString()));
    } catch (e) {
      rethrow;
    }
  }

  /// Tedarikçiden Hızlı Mal / Stok Girişi
  Future<Map<String, dynamic>> stockIn({
    required dynamic supplierId,
    required List<Map<String, dynamic>> items,
    String? documentNo,
    String paymentMethod = 'Açık Hesap',
    String? description,
  }) async {
    try {
      final repo = ref.read(supplierRepositoryProvider);
      final result = await repo.stockIn(
        supplierId: supplierId,
        items: items,
        documentNo: documentNo,
        paymentMethod: paymentMethod,
        description: description,
      );
      ref.invalidateSelf();
      ref.invalidate(supplierHistoryProvider(supplierId.toString()));
      ref.invalidate(supplierPartsProvider(supplierId.toString()));
      return result;
    } catch (e) {
      rethrow;
    }
  }
}

final supplierProvider =
    AsyncNotifierProvider<SupplierNotifier, List<Supplier>>(
      SupplierNotifier.new,
    );

class SupplierSearchNotifier extends Notifier<String> {
  @override
  String build() => '';
  void updateQuery(String query) => state = query;
}

final supplierSearchQueryProvider =
    NotifierProvider<SupplierSearchNotifier, String>(
      SupplierSearchNotifier.new,
    );

/// Tedarikçi Ekstre ve Hesap Geçmişi İçin AutoDispose FutureProvider
final supplierHistoryProvider =
    FutureProvider.family.autoDispose<SupplierHistorySummary, String>((ref, supplierId) async {
  final repo = ref.read(supplierRepositoryProvider);
  return await repo.getSupplierHistory(supplierId);
});

/// Tedarikçiye Ait Yedek Parçaları Listeleyen AutoDispose FutureProvider
final supplierPartsProvider =
    FutureProvider.family.autoDispose<List<SparePart>, String>((ref, supplierId) async {
  final repo = ref.read(supplierRepositoryProvider);
  return await repo.getSupplierParts(supplierId);
});

/// Arama ve Filtreleme Sağlayıcısı
final filteredSuppliersProvider = Provider<AsyncValue<List<Supplier>>>((ref) {
  final query = ref.watch(supplierSearchQueryProvider).trim().toLowerCase();
  final suppliersAsync = ref.watch(supplierProvider);

  return suppliersAsync.whenData((suppliers) {
    if (query.isEmpty) return suppliers;
    return suppliers.where((s) {
      final nameMatch = s.name.toLowerCase().contains(query);
      final personMatch = s.contactPerson?.toLowerCase().contains(query) ?? false;
      final phoneMatch = s.phone?.contains(query) ?? false;
      final taxMatch = s.taxNumber?.contains(query) ?? false;
      final ibanMatch = s.iban?.toLowerCase().contains(query) ?? false;
      return nameMatch || personMatch || phoneMatch || taxMatch || ibanMatch;
    }).toList();
  });
});
