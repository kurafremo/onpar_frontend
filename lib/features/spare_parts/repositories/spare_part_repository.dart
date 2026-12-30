import 'dart:async';

import 'package:dio/dio.dart';
import 'package:on_par/core/network/dio_client.dart';
import '../../../core/offline/local_database_helper.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/network/in_flight.dart';
import '../models/spare_part_model.dart';
import '../models/sale_record_model.dart';
import '../models/sales_history_page_model.dart';
import '../../toros/models/cross_shop_models.dart';

/// Barkod akışı zaman aşımı sabitleri.
class SparePartRepositoryTimeouts {
  SparePartRepositoryTimeouts._();
  static const Duration barcode = Duration(seconds: 3);
  static const Duration search = Duration(seconds: 3);
}

class SparePartRepository {
  SparePartRepository();

  /// [GÖREV 1]: Kebab-Case ve /api/ Uyumlu Parça Ekleme
  ///
  /// [barcodeSelection]: çözümleyici adayı hakkındaki karar (`barcode_selection`); onay hafızasını besler.
  Future<SparePart> addSparePart(SparePart part, {Map<String, dynamic>? barcodeSelection}) async {
    final payload = {...part.toJson(), 'barcode_selection': ?barcodeSelection};
    try {
      final response = await dioClient.post('/api/spare-parts/', data: payload);
      final data = (response.data is Map && response.data['data'] != null)
          ? response.data['data']
          : response.data;
      return SparePart.fromJson(Map<String, dynamic>.from(data as Map));
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        final fallback = await dioClient.post('/spare-parts/', data: payload);
        final data = (fallback.data is Map && fallback.data['data'] != null)
            ? fallback.data['data']
            : fallback.data;
        return SparePart.fromJson(Map<String, dynamic>.from(data as Map));
      }
      throw Exception('API Hatası: Parça eklenemedi - ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  Future<SparePart> addPart(SparePart part) => addSparePart(part);

  /// [GÖREV 1]: Kebab-Case ve /api/ Uyumlu Parça Güncelleme
  Future<void> updateSparePart(SparePart part) async {
    try {
      if (part.id == null) throw Exception("Güncellenecek parçanın ID'si eksik!");
      await dioClient.put('/api/spare-parts/${part.id}', data: part.toJson());
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await dioClient.put('/spare-parts/${part.id}', data: part.toJson());
        return;
      }
      throw Exception('API Hatası: Parça güncellenemedi - ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  Future<void> updatePart(SparePart part) => updateSparePart(part);

  /// [GÖREV 1]: Kebab-Case ve /api/ Uyumlu Parça Silme (Soft-Delete)
  Future<void> deleteSparePart(String partId) async {
    try {
      await dioClient.delete('/api/spare-parts/$partId');
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await dioClient.delete('/spare-parts/$partId');
        return;
      }
      throw Exception('API Hatası: Parça silinemedi - ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// [GÖREV 1]: Kebab-Case ve /api/ Uyumlu Satış Kaydı
  Future<void> recordSale(SaleRecord record) async {
    try {
      await dioClient.post('/api/sales/', data: record.toJson());
    } on DioException catch (e) {
      if (DioErrorHandler.isConnectionError(e)) {
        if (!LocalDatabaseHelper.isSupportedPlatform) {
          throw Exception(DioErrorHandler.saleConnectionFailureMessage(e));
        }
        await OfflineSyncManager().enqueueSale(record);
        return;
      }
      if (e.response?.statusCode == 404) {
        await dioClient.post('/sales/', data: record.toJson());
        return;
      }
      throw Exception('Satış reddedildi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// [GÖREV 1]: Kebab-Case ve /api/ Uyumlu Toplu Satış
  Future<void> recordBulkSale(List<SaleRecord> records) async {
    try {
      final payload = {
        'items': records.map((r) => r.toJson()).toList(),
      };
      await dioClient.post('/api/sales/bulk', data: payload);
    } on DioException catch (e) {
      if (DioErrorHandler.isConnectionError(e)) {
        if (!LocalDatabaseHelper.isSupportedPlatform) {
          throw Exception(DioErrorHandler.saleConnectionFailureMessage(e));
        }
        await OfflineSyncManager().enqueueBulkSale(records);
        return;
      }
      if (e.response?.statusCode == 404) {
        await dioClient.post('/sales/bulk', data: {'items': records.map((r) => r.toJson()).toList()});
        return;
      }
      throw Exception('Toplu satış reddedildi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Büyük/küçük harf duyarsız tam Barkod / OEM sorgusu (`GET /api/spare-parts/{barcode}`).
  /// Barkod sorgusu varsayılan zaman aşımı (okuyucu akışında "aranıyor" asılı kalmasın).
  static const Duration barcodeLookupTimeout = Duration(seconds: 3);

  /// 404 -> null (Kayıtsız Ürün). [timeout] aşılırsa [TimeoutException] fırlatır.
  Future<SparePart?> getPartByBarcode(
    String barcode, {
    Duration timeout = barcodeLookupTimeout,
  }) async {
    final clean = barcode.trim();
    if (clean.isEmpty) return null;
    final encoded = Uri.encodeComponent(clean);
    try {
      final response = await dioClient
          .get(
            '/api/spare-parts/$encoded',
            options: Options(
              sendTimeout: timeout,
              receiveTimeout: timeout,
              // 404 = "Kayıtsız Ürün" iş kuralıdır, hata değildir: DioException fırlatılmaz,
              // böylece hata interceptor'ları (snackbar / prefix-fallback / retry) hiç tetiklenmez.
              validateStatus: isBarcodeLookupStatusAccepted,
              // Backend bu ucu hem /api/... hem /... olarak yayınlar; ikinci tur 404 denemesi
              // 3 sn bütçesini tüketip sahte "zaman aşımı" üretiyordu.
              extra: <String, dynamic>{'prefix_fallback_tried': true},
            ),
          )
          .timeout(timeout);
      return parseBarcodeLookupResponse(response.statusCode, response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  /// 2xx ve 404 "başarılı yanıt" sayılır (404 -> Kayıtsız Ürün).
  static bool isBarcodeLookupStatusAccepted(int? status) =>
      status != null && ((status >= 200 && status < 300) || status == 404);

  /// Barkod sorgu yanıtını çözer: 404 veya boş gövde -> `null` (Kayıtsız Ürün).
  static SparePart? parseBarcodeLookupResponse(int? statusCode, dynamic body) {
    if (statusCode == 404) return null;
    final data = (body is Map && body['data'] != null) ? body['data'] : body;
    if (data is Map && (data['id'] != null || data['name'] != null)) {
      return SparePart.fromJson(Map<String, dynamic>.from(data));
    }
    return null;
  }

  /// [GÖREV 1]: Kebab-Case ve /api/ Uyumlu Parça Listeleme (Parametre: search)
  Future<List<SparePart>> getSpareParts({
    String query = '',
    String? brand,
    int skip = 0,
    int limit = 50,
    bool criticalOnly = false,
  }) {
    return InFlightRequests.run(
      'spare-parts|$query|$brand|$skip|$limit|$criticalOnly',
      () => _fetchSpareParts(
        query: query,
        brand: brand,
        skip: skip,
        limit: limit,
        criticalOnly: criticalOnly,
      ),
    );
  }

  Future<List<SparePart>> _fetchSpareParts({
    required String query,
    required String? brand,
    required int skip,
    required int limit,
    required bool criticalOnly,
  }) async {
    try {
      final response = await dioClient.get(
        '/api/spare-parts/',
        queryParameters: {
          if (query.isNotEmpty) 'search': query,
          if (brand != null && brand.isNotEmpty && brand != 'Diğer / Markasız') 'brand': brand,
          if (criticalOnly) 'critical_only': true,
          'skip': skip,
          'limit': limit,
        },
      );
      final parts = _parseSparePartsList(response.data);

      if (parts.isNotEmpty && !criticalOnly) {
        OfflineSyncManager().cacheSpareParts(parts);
      }
      if (criticalOnly) {
        return parts
            .where((p) => p.stockQuantity <= p.criticalStockLevel)
            .toList();
      }
      return parts;
    } on DioException catch (e) {
      if (DioErrorHandler.isConnectionError(e)) {
        if (criticalOnly) {
          return await OfflineSyncManager().getCachedCriticalParts();
        }
        return await OfflineSyncManager().getCachedSparePartsPaged(
          query: query,
          brand: brand,
          limit: limit,
          offset: skip,
        );
      }
      if (e.response?.statusCode == 404) {
        final fallback = await dioClient.get(
          '/spare-parts/',
          queryParameters: {
            if (query.isNotEmpty) 'search': query,
            if (brand != null && brand.isNotEmpty) 'brand': brand,
            if (criticalOnly) 'critical_only': true,
            'skip': skip,
            'limit': limit,
          },
        );
        final parts = _parseSparePartsList(fallback.data);
        if (parts.isNotEmpty && !criticalOnly) {
          OfflineSyncManager().cacheSpareParts(parts);
        }
        if (criticalOnly) {
          return parts
              .where((p) => p.stockQuantity <= p.criticalStockLevel)
              .toList();
        }
        return parts;
      }
      throw Exception('Parçalar çekilemedi: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Parçalar işlenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Satış Geçmişi (/api/sales/history)
  /// [plate] verilirse sunucu tarafında plaka filtresi (tüm tarihler), [limit] en çok 500.
  Future<List<SaleRecord>> getSalesHistory({String? plate, int? limit}) =>
      InFlightRequests.run('sales-history|$plate|$limit', () => _fetchSalesHistory(plate: plate, limit: limit));

  Future<List<SaleRecord>> _fetchSalesHistory({String? plate, int? limit}) async {
    final params = <String, dynamic>{
      if (plate != null && plate.trim().isNotEmpty) 'plate': plate.trim(),
      'limit': ?limit,
    };
    try {
      final response = await dioClient.get(
        '/api/sales/history',
        queryParameters: params.isEmpty ? null : params,
      );
      return _parseSalesList(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        final fallback = await dioClient.get(
          '/sales/history',
          queryParameters: params.isEmpty ? null : params,
        );
        return _parseSalesList(fallback.data);
      }
      throw Exception('Satış geçmişi çekilemedi: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Satış verisi işlenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Satış defteri sayfası ve sunucu özeti (/api/sales/history/paged). [limit] en çok 200.
  Future<SalesHistoryPage> getSalesHistoryPage(
    SalesHistoryFilter filter, {
    int offset = 0,
    int limit = 50,
  }) async {
    final params = {...filter.toQuery(), 'limit': limit, 'offset': offset};
    try {
      Response<dynamic> response;
      try {
        response = await dioClient.get('/api/sales/history/paged', queryParameters: params);
      } on DioException catch (e) {
        if (e.response?.statusCode != 404) rethrow;
        response = await dioClient.get('/sales/history/paged', queryParameters: params);
      }
      return SalesHistoryPage.fromJson(Map<String, dynamic>.from(response.data as Map));
    } on DioException catch (e) {
      if (const [404, 405].contains(e.response?.statusCode)) {
        throw Exception('Sunucu güncel değil: satış defteri için önce sunucu güncellenmeli.');
      }
      throw Exception('Satış geçmişi çekilemedi: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Satış verisi işlenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Marka Özetleri (/api/brands/summary)
  Future<List<Map<String, dynamic>>> getBrandsSummary() =>
      InFlightRequests.run('brands-summary', _fetchBrandsSummary);

  Future<List<Map<String, dynamic>>> _fetchBrandsSummary() async {
    try {
      final response = await dioClient.get('/api/brands/summary');
      return _parseBrandsList(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        final fallback = await dioClient.get('/brands/summary');
        return _parseBrandsList(fallback.data);
      }
      throw Exception('Marka özeti alınamadı: ${DioErrorHandler.getErrorMessage(e)}');
    } catch (e) {
      throw Exception('Marka verisi işlenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  List<SparePart> _parseSparePartsList(dynamic rawData) {
    if (rawData == null) return [];
    final List<dynamic> list;
    if (rawData is List) {
      list = rawData;
    } else if (rawData is Map) {
      list = (rawData['data'] ?? rawData['items'] ?? rawData['spare_parts'] ?? []) as List<dynamic>;
    } else {
      return [];
    }
    final parts = <SparePart>[];
    for (final item in list) {
      if (item is Map) {
        try {
          final part = SparePart.fromJson(Map<String, dynamic>.from(item));
          if (!part.isDeleted) {
            parts.add(part);
          }
        } catch (_) {
          // Bireysel parse hatasında diğer ürünleri feda etme
        }
      }
    }
    return parts;
  }

  List<SaleRecord> _parseSalesList(dynamic rawData) {
    if (rawData == null) return [];
    final List<dynamic> list;
    if (rawData is List) {
      list = rawData;
    } else if (rawData is Map) {
      list = (rawData['data'] ?? rawData['items'] ?? rawData['sales'] ?? []) as List<dynamic>;
    } else {
      return [];
    }
    final sales = <SaleRecord>[];
    for (final item in list) {
      if (item is Map) {
        try {
          sales.add(SaleRecord.fromJson(Map<String, dynamic>.from(item)));
        } catch (_) {}
      }
    }
    return sales;
  }

  List<Map<String, dynamic>> _parseBrandsList(dynamic rawData) {
    if (rawData == null) return [];
    final List<dynamic> list;
    if (rawData is List) {
      list = rawData;
    } else if (rawData is Map) {
      list = (rawData['data'] ?? rawData['items'] ?? rawData['brands'] ?? []) as List<dynamic>;
    } else {
      return [];
    }
    final brands = <Map<String, dynamic>>[];
    for (final item in list) {
      if (item is Map) {
        try {
          final summary = BrandSummary.fromJson(Map<String, dynamic>.from(item));
          brands.add(summary.toJson());
        } catch (_) {
          final map = Map<String, dynamic>.from(item);
          final rawCount = map['total_items'] ?? map['totalItems'] ?? map['count'] ?? 0;
          final count = int.tryParse(rawCount.toString()) ?? 0;
          map['total_items'] = count;
          map['totalItems'] = count;
          map['count'] = count;
          brands.add(map);
        }
      }
    }
    return brands;
  }

  /// [GÖREV 3]: Gemini AI Akıllı Barkod (/api/ai/smart-barcode)
  ///
  /// Yanıt eski tekli alanlara ek olarak `candidates`, `existing_part`, `barcode_check` taşır
  /// (bkz. `BarcodeResolution`). [webSearch]: yerel/onaylı sonuç olsa da webde ara.
  Future<Map<String, dynamic>> fetchAiSmartBarcode(
    String barcode, {
    String? promptHint,
    bool webSearch = false,
  }) async {
    try {
      final response = await dioClient.post(
        '/api/ai/smart-barcode',
        data: {
          'barcode': barcode.trim(),
          if (promptHint != null && promptHint.trim().isNotEmpty)
            'prompt_hint': promptHint.trim(),
          if (webSearch) 'web_search': true,
        },
        options: Options(
          receiveTimeout: const Duration(seconds: 75),
          sendTimeout: const Duration(seconds: 60),
        ),
      );
      if (response.data is Map && response.data['data'] != null) {
        return Map<String, dynamic>.from(response.data['data']);
      }
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        final fallback = await dioClient.post(
          '/ai/smart-barcode',
          data: {
            'barcode': barcode.trim(),
            if (promptHint != null && promptHint.trim().isNotEmpty)
              'prompt_hint': promptHint.trim(),
            if (webSearch) 'web_search': true,
          },
          options: Options(
            receiveTimeout: const Duration(seconds: 75),
            sendTimeout: const Duration(seconds: 60),
          ),
        );
        if (fallback.data is Map && fallback.data['data'] != null) {
          return Map<String, dynamic>.from(fallback.data['data']);
        }
        return Map<String, dynamic>.from(fallback.data);
      }
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  /// [GÖREV 4]: Mükerrer Kayıtları Temizle (/api/cleanup-duplicates)
  Future<Map<String, dynamic>> cleanupDuplicates() async {
    try {
      final response = await dioClient.post('/api/cleanup-duplicates');
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        final fallback = await dioClient.post('/cleanup-duplicates');
        return Map<String, dynamic>.from(fallback.data);
      }
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  /// [GÖREV 4]: Kayıp Markaları Otomatik Onar (/api/fix-unassigned-brands)
  Future<Map<String, dynamic>> fixUnassignedBrands() async {
    try {
      final response = await dioClient.post('/api/fix-unassigned-brands');
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        final fallback = await dioClient.post('/fix-unassigned-brands');
        return Map<String, dynamic>.from(fallback.data);
      }
      throw Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  /// Satış Silme / İptal (/api/sales/:id)
  Future<void> deleteSale(String saleId, {required String reason}) async {
    final params = {'reason': reason};
    try {
      await dioClient.delete('/api/sales/$saleId', queryParameters: params);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await dioClient.delete('/sales/$saleId', queryParameters: params);
        return;
      }
      throw Exception('Satış silinemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Satış Güncelleme (/api/sales/:id)
  Future<void> updateSale(String saleId, SaleRecord updatedRecord, {required String reason}) async {
    final payload = {
      ...updatedRecord.toJson(),
      // Düzenlemede alanlar ekrandaki haliyle gider: not yeniden birleştirilmez, silinen alan boşaltılır.
      'note': updatedRecord.notes ?? '',
      'vehicle_plate': updatedRecord.vehiclePlate ?? '',
      'buyer_name': updatedRecord.buyerName ?? '',
      'reason': reason,
    };
    try {
      await dioClient.put('/api/sales/$saleId', data: payload);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await dioClient.put('/sales/$saleId', data: payload);
        return;
      }
      throw Exception('Satış güncellenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Marka İsmi Güncelleme
  Future<void> updateBrandName(String oldBrand, String newBrand) async {
    try {
      await dioClient.put(
        '/api/spare-parts/brand',
        data: {'old_brand': oldBrand, 'new_brand': newBrand},
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await dioClient.put(
          '/spare_parts/brand',
          data: {'old_brand': oldBrand, 'new_brand': newBrand},
        );
        return;
      }
      throw Exception('Marka güncellenemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// Marka ve Ürünlerini Silme
  Future<void> deleteBrand(String brandName) async {
    try {
      await dioClient.delete('/api/spare-parts/brand/$brandName');
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await dioClient.delete('/spare_parts/brand/$brandName');
        return;
      }
      throw Exception('Marka silinemedi: ${DioErrorHandler.getErrorMessage(e)}');
    }
  }

  /// POS plaka otomatik tamamlama: geçmiş OnPar satışları + Toros araçları.
  /// Hata/zaman aşımında boş liste döner (yazmayı engellemez).
  Future<List<PlateSuggestion>> getPlateSuggestions(
    String query, {
    int limit = 8,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final response = await dioClient.get(
        '/api/sales/plate-suggestions',
        queryParameters: {'q': q, 'limit': limit},
      ).timeout(timeout);
      final raw = response.data as List<dynamic>? ?? const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(PlateSuggestion.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}