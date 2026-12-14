import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/utils/erp_discount.dart';
import '../models/sale_record_model.dart';

/// Arşivdeki (soft-delete) bir kayıt.
class ArchiveItem {
  const ArchiveItem({
    required this.entity,
    required this.id,
    required this.title,
    this.subtitle,
    this.deletedAt,
  });

  final String entity;
  final int id;
  final String title;
  final String? subtitle;
  final DateTime? deletedAt;

  factory ArchiveItem.fromJson(Map<String, dynamic> json) => ArchiveItem(
        entity: json['entity']?.toString() ?? '',
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title']?.toString() ?? '-',
        subtitle: json['subtitle']?.toString(),
        deletedAt: json['deleted_at'] == null
            ? null
            : DateTime.tryParse(json['deleted_at'].toString()),
      );

  String get entityLabel {
    switch (entity) {
      case 'parts':
        return 'Ürün';
      case 'customers':
        return 'OnPar Cari';
      case 'toros_customers':
        return 'Servis Müşterisi';
      case 'vehicles':
        return 'Araç';
      case 'work_orders':
        return 'İş Emri';
      default:
        return entity;
    }
  }
}

/// Personel hesabı (Patron → Personel Yönetimi).
class StaffMember {
  const StaffMember({
    required this.id,
    required this.username,
    required this.role,
    required this.isActive,
  });

  final int id;
  final String username;
  final String role;
  final bool isActive;

  factory StaffMember.fromJson(Map<String, dynamic> json) => StaffMember(
        id: (json['id'] as num).toInt(),
        username: json['username']?.toString() ?? '-',
        role: json['role']?.toString() ?? '',
        isActive: json['is_active'] == true,
      );
}

/// Personel iskonto limiti ve belge iskonto satırı ayarı.
class DiscountPolicySettings {
  const DiscountPolicySettings({
    this.staffMaxDiscountPercent,
    this.showDiscountOnDocuments = true,
  });

  final double? staffMaxDiscountPercent;
  final bool showDiscountOnDocuments;

  factory DiscountPolicySettings.fromJson(Map<String, dynamic> json) =>
      DiscountPolicySettings(
        staffMaxDiscountPercent:
            (json['staff_max_discount_percent'] as num?)?.toDouble(),
        showDiscountOnDocuments:
            json['show_discount_on_documents'] as bool? ?? true,
      );
}

/// Sunucunun 409 "Zararına Satış Uyarısı" yanıtı.
class BelowCostWarning implements Exception {
  BelowCostWarning(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Patron/Yönetici uçları: arşiv, iskonto politikası, sonradan düzeltme, cari bakiye ayarı,
/// esnek POS satışı ve canlı fiyat araştırması.
class ErpAdminRepository {
  static Exception _wrap(DioException e) {
    if (e.response?.statusCode == 409) {
      return BelowCostWarning(DioErrorHandler.getErrorMessage(e));
    }
    return Exception(DioErrorHandler.getErrorMessage(e));
  }

  Future<List<StaffMember>> getStaff() async {
    try {
      final res = await dioClient.get('/api/users');
      return (res.data as List)
          .map((e) => StaffMember.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<void> setStaffActive(int userId, bool isActive) async {
    try {
      await dioClient.put('/api/users/$userId/status', data: {'is_active': isActive});
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<List<ArchiveItem>> getArchive({String entity = 'all'}) async {
    try {
      final res = await dioClient.get(
        '/api/archive',
        queryParameters: {'entity': entity},
      );
      final data = res.data;
      final rows = data is Map ? (data['items'] as List? ?? []) : (data as List? ?? []);
      return rows
          .map((e) => ArchiveItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<void> restoreArchived(String entity, int id) async {
    try {
      await dioClient.post('/api/archive/$entity/$id/restore');
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<DiscountPolicySettings> getDiscountPolicy() async {
    try {
      final res = await dioClient.get('/api/settings/discount-policy');
      return DiscountPolicySettings.fromJson(
          Map<String, dynamic>.from(res.data as Map));
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const DiscountPolicySettings();
      throw _wrap(e);
    }
  }

  Future<DiscountPolicySettings> updateDiscountPolicy({
    double? staffMaxDiscountPercent,
    bool clearStaffLimit = false,
    bool? showDiscountOnDocuments,
  }) async {
    try {
      final res = await dioClient.put(
        '/api/settings/discount-policy',
        data: {
          if (staffMaxDiscountPercent != null)
            'staff_max_discount_percent': staffMaxDiscountPercent
          else if (clearStaffLimit)
            'staff_max_discount_percent': null,
          'show_discount_on_documents': ?showDiscountOnDocuments,
        },
      );
      return DiscountPolicySettings.fromJson(
          Map<String, dynamic>.from(res.data as Map));
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  /// Patron: tamamlanmış satışın tutarını sonradan düzeltir (kasa/cari senkron + audit).
  Future<void> adjustSale(int saleId, {required double newTotal, required String note}) async {
    try {
      await dioClient.post(
        '/api/sales/$saleId/adjust',
        data: {'new_total': round2(newTotal), 'note': note},
      );
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  /// Patron: OnPar cari bakiyesini doğrudan ayarlar (yeni bakiye veya fark + zorunlu not).
  Future<void> adjustCustomerBalance(
    int customerId, {
    double? newBalance,
    double? delta,
    required String note,
  }) async {
    try {
      await dioClient.post(
        '/api/customers/$customerId/balance-adjust',
        data: {
          if (newBalance != null) 'new_balance': round2(newBalance),
          if (delta != null) 'delta': round2(delta),
          'note': note,
        },
      );
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  /// Esnek POS sepeti: satır fiyat/iskonto, 3 modlu genel indirim, karma/kısmi ödeme.
  Future<void> recordFlexibleBulkSale(
    List<SaleRecord> records, {
    DiscountMode? discountMode,
    double? discountValue,
    List<PaymentPart>? payments,
    int? customerId,
    bool allowBelowCost = false,
  }) async {
    try {
      await dioClient.post(
        '/api/sales/bulk',
        data: {
          'items': records.map((r) => r.toJson()).toList(),
          if (discountMode != null && discountValue != null) ...{
            'discount_mode': discountMode.apiValue,
            'discount_value': round2(discountValue),
          },
          if (payments != null) 'payments': payments.map((p) => p.toJson()).toList(),
          'customer_id': ?customerId,
          if (allowBelowCost) 'allow_below_cost': true,
        },
      );
    } on DioException catch (e) {
      if (DioErrorHandler.isConnectionError(e)) {
        throw Exception(DioErrorHandler.saleConnectionFailureMessage(e));
      }
      throw _wrap(e);
    }
  }

  /// "Şimdi Fiyat Tara": 3 katmanlı ajanla canlı Min/Medyan/Max + kaynak raporu.
  Future<Map<String, dynamic>> researchPrice({
    int? sparePartId,
    String? oemCode,
    String? brand,
    String? partName,
    bool forceRefresh = false,
  }) async {
    try {
      final res = await dioClient.post(
        '/api/pricing/research',
        data: {
          'spare_part_id': ?sparePartId,
          'oem_code': ?oemCode,
          'brand': ?brand,
          'part_name': ?partName,
          'force_refresh': forceRefresh,
        },
        options: Options(
          receiveTimeout: const Duration(seconds: 120),
          sendTimeout: const Duration(seconds: 30),
        ),
      );
      return Map<String, dynamic>.from(res.data as Map);
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  /// Toptancı Excel/CSV fiyat listesi. [preview] true: yalnız eşleşme raporu;
  /// false: satırlar kaydedilir ve fiyatı farklı ürünler Fiyat Onay Masası'na önerilir.
  Future<Map<String, dynamic>> importSupplierPriceList({
    required List<int> bytes,
    required String filename,
    String? supplierName,
    double? discountPercent,
    String? oemColumn,
    String? priceColumn,
    String? brandColumn,
    bool preview = true,
  }) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
      'preview': preview.toString(),
      if (supplierName != null && supplierName.isNotEmpty) 'supplier_name': supplierName,
      if (discountPercent != null && discountPercent > 0) 'discount_percent': discountPercent.toString(),
      if (oemColumn != null && oemColumn.isNotEmpty) 'oem_column': oemColumn,
      if (priceColumn != null && priceColumn.isNotEmpty) 'price_column': priceColumn,
      if (brandColumn != null && brandColumn.isNotEmpty) 'brand_column': brandColumn,
    });
    try {
      final res = await dioClient.post(
        '/api/pricing/import-supplier-list',
        data: form,
        options: Options(
          receiveTimeout: const Duration(seconds: 120),
          sendTimeout: const Duration(seconds: 120),
        ),
      );
      return Map<String, dynamic>.from(res.data as Map);
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  /// "Parçayı Düzenle (OEM Ekle)" için parçayı kimliğiyle bulur (arama + id eşleşmesi).
  Future<Map<String, dynamic>?> findSparePartJson(int id, {String? hint}) async {
    try {
      final res = await dioClient.get(
        '/api/spare-parts/',
        queryParameters: {
          if (hint != null && hint.trim().isNotEmpty) 'search': hint.trim(),
          'limit': 500,
        },
      );
      final list = res.data is List ? res.data as List : const [];
      for (final e in list) {
        if (e is Map && '${e['id']}' == '$id') return Map<String, dynamic>.from(e);
      }
      return null;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }
}

final erpAdminRepositoryProvider = Provider<ErpAdminRepository>((ref) => ErpAdminRepository());

final discountPolicyProvider = FutureProvider<DiscountPolicySettings>((ref) async {
  try {
    return await ref.read(erpAdminRepositoryProvider).getDiscountPolicy();
  } catch (_) {
    return const DiscountPolicySettings();
  }
});
