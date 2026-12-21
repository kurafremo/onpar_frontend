import 'package:dio/dio.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/supplier_model.dart';
import '../models/supplier_transaction_model.dart';
import '../models/spare_part_model.dart';

/// Kurumsal Tedarikçi Veri Deposu (Cari Hesap, Bakiye, Ekstre ve Parça Yönetimi)
class SupplierRepository {
  SupplierRepository();

  List<Supplier> _parseSuppliersList(dynamic rawData) {
    if (rawData == null) return [];
    final List<dynamic> list;
    if (rawData is List) {
      list = rawData;
    } else if (rawData is Map) {
      list = (rawData['data'] ?? rawData['items'] ?? rawData['suppliers'] ?? []) as List<dynamic>;
    } else {
      return [];
    }
    final suppliers = <Supplier>[];
    for (final item in list) {
      if (item is Map) {
        try {
          final supplier = Supplier.fromJson(Map<String, dynamic>.from(item));
          if (!supplier.isDeleted) {
            suppliers.add(supplier);
          }
        } catch (_) {
          // Bireysel hata tüm listeyi bozmasın
        }
      }
    }
    return suppliers;
  }

  /// Tüm aktif tedarikçileri ve güncel cari bakiyelerini getirir
  Future<List<Supplier>> getSuppliers({String? search}) async {
    try {
      Response response;
      final queryParams = (search != null && search.trim().isNotEmpty)
          ? {'search': search.trim()}
          : null;

      try {
        response = await dioClient.get('/api/suppliers', queryParameters: queryParams);
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 307) {
          response = await dioClient.get('/suppliers', queryParameters: queryParams);
        } else {
          rethrow;
        }
      }
      return _parseSuppliersList(response.data);
    } catch (e) {
      throw Exception('Tedarikçi listesi yüklenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Belirli bir tedarikçinin güncel detayını ve bakiyesini döner
  Future<Supplier> getSupplierById(dynamic id) async {
    try {
      Response response;
      try {
        response = await dioClient.get('/api/suppliers/$id');
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 307) {
          response = await dioClient.get('/suppliers/$id');
        } else {
          rethrow;
        }
      }
      return Supplier.fromJson(Map<String, dynamic>.from(response.data));
    } catch (e) {
      throw Exception('Tedarikçi bilgisi yüklenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Yeni tedarikçi ekler
  Future<Supplier> addSupplier(Supplier supplier) async {
    try {
      Response response;
      try {
        response = await dioClient.post('/api/suppliers', data: supplier.toJson());
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 307) {
          response = await dioClient.post('/suppliers', data: supplier.toJson());
        } else {
          rethrow;
        }
      }
      return Supplier.fromJson(Map<String, dynamic>.from(response.data));
    } on DioException catch (e) {
      throw Exception('Tedarikçi eklenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Ağ hatası: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Tedarikçi bilgilerini günceller
  Future<Supplier> updateSupplier(Supplier supplier) async {
    try {
      if (supplier.id == null) throw Exception("Güncellenecek tedarikçi ID'si eksik!");
      Response response;
      try {
        response = await dioClient.put('/api/suppliers/${supplier.id}', data: supplier.toJson());
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 307) {
          response = await dioClient.put('/suppliers/${supplier.id}', data: supplier.toJson());
        } else {
          rethrow;
        }
      }
      return Supplier.fromJson(Map<String, dynamic>.from(response.data));
    } on DioException catch (e) {
      throw Exception('Güncelleme hatası: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Ağ hatası: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Tedarikçiyi güvenli bir şekilde arşivler/siler (Soft-Delete)
  Future<void> deleteSupplier(dynamic id) async {
    try {
      try {
        await dioClient.delete('/api/suppliers/$id');
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 307) {
          await dioClient.delete('/suppliers/$id');
        } else {
          rethrow;
        }
      }
    } on DioException catch (e) {
      throw Exception('Silme işlemi başarısız: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Ağ hatası: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Tedarikçi Cari Hareketi Ekleme (Ödeme Yap / Tediye, Mal Alımı, İade)
  Future<Map<String, dynamic>> addTransaction({
    required dynamic supplierId,
    required double amount,
    required String transactionType, // 'ODEME', 'MAL_ALIMI', 'IADE', 'DEVIR'
    String paymentMethod = 'Nakit', // 'Havale/EFT', 'Nakit', 'Kredi Kartı', 'Çek/Senet'
    String? documentNo,
    String? description,
  }) async {
    try {
      final payload = {
        'transaction_type': transactionType,
        'amount': amount,
        'payment_method': paymentMethod,
        if (documentNo != null && documentNo.isNotEmpty) 'document_no': documentNo,
        if (description != null && description.isNotEmpty) 'description': description,
      };

      Response response;
      try {
        response = await dioClient.post(
          '/api/suppliers/$supplierId/transaction',
          data: payload,
        );
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 307) {
          response = await dioClient.post(
            '/suppliers/$supplierId/transaction',
            data: payload,
          );
        } else {
          rethrow;
        }
      }
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      throw Exception('Hareket kaydedilemedi: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('İşlem hatası: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Tedarikçi Cari Ekstre ve Hesap Hareketlerini Getirir
  Future<SupplierHistorySummary> getSupplierHistory(dynamic supplierId) async {
    try {
      Response response;
      try {
        response = await dioClient.get('/api/suppliers/$supplierId/history');
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 307) {
          response = await dioClient.get('/suppliers/$supplierId/history');
        } else {
          rethrow;
        }
      }
      return SupplierHistorySummary.fromJson(Map<String, dynamic>.from(response.data));
    } on DioException catch (e) {
      throw Exception('Hesap ekstresi yüklenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Ekstre hatası: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Bu tedarikçiye bağlı yedek parçaları getirir
  Future<List<SparePart>> getSupplierParts(dynamic supplierId) async {
    try {
      Response response;
      try {
        response = await dioClient.get('/api/suppliers/$supplierId/parts');
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 307) {
          response = await dioClient.get('/suppliers/$supplierId/parts');
        } else {
          rethrow;
        }
      }
      final list = (response.data is List) ? response.data as List : [];
      return list.map((e) => SparePart.fromJson(Map<String, dynamic>.from(e))).toList();
    } on DioException catch (e) {
      throw Exception('Tedarikçi parçaları yüklenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Parça sorgulama hatası: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Tedarikçiden Hızlı Mal / Stok Kabulü (Stoğu artırır ve cariye işler)
  Future<Map<String, dynamic>> stockIn({
    required dynamic supplierId,
    required List<Map<String, dynamic>> items,
    String? documentNo,
    String paymentMethod = 'Açık Hesap',
    String? description,
  }) async {
    try {
      final payload = {
        'items': items,
        if (documentNo != null && documentNo.isNotEmpty) 'document_no': documentNo,
        'payment_method': paymentMethod,
        if (description != null && description.isNotEmpty) 'description': description,
      };

      Response response;
      try {
        response = await dioClient.post(
          '/api/suppliers/$supplierId/stock-in',
          data: payload,
        );
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 307) {
          response = await dioClient.post(
            '/suppliers/$supplierId/stock-in',
            data: payload,
          );
        } else {
          rethrow;
        }
      }
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      throw Exception('Mal kabulü kaydedilemedi: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Mal kabul hatası: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }
}
