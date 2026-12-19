import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/purchase_invoice_model.dart';

/// Alış faturası içe aktarma uçları (yalnız Patron/Yönetici).
class PurchaseInvoiceRepository {
  static const _base = '/api/purchase-invoices';

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      final body = e.response?.data;
      final known = DuplicateInvoiceException.tryParse(body) ?? NegativeStockException.tryParse(body);
      throw known ?? Exception(DioErrorHandler.getErrorMessage(e));
    }
  }

  static Map<String, dynamic> _map(Object? v) => Map<String, dynamic>.from(v as Map);

  Future<List<PurchaseInvoice>> list() => _guard(() async {
        final res = await dioClient.get(_base);
        return [for (final e in res.data as List) PurchaseInvoice.fromJson(_map(e))];
      });

  Future<PurchaseInvoice> get(int id) => _guard(() async {
        final res = await dioClient.get('$_base/$id');
        return PurchaseInvoice.fromJson(_map(res.data));
      });

  /// Faturayı okutur ve taslak oluşturur; stok ve alış değişmez.
  Future<PurchaseInvoice> upload({
    required List<int> bytes,
    required String filename,
    int? supplierId,
  }) =>
      _guard(() async {
        final res = await dioClient.post(
          '$_base/upload',
          data: FormData.fromMap({
            'file': MultipartFile.fromBytes(bytes, filename: filename),
            if (supplierId != null) 'supplier_id': '$supplierId',
          }),
          // Fotoğraf okuma yapay zekada uzun sürebilir
          options: Options(
            receiveTimeout: const Duration(seconds: 180),
            sendTimeout: const Duration(seconds: 120),
          ),
        );
        return PurchaseInvoice.fromJson(_map(res.data));
      });

  Future<PurchaseInvoice> update(int id, Map<String, dynamic> body) => _guard(() async {
        final res = await dioClient.put('$_base/$id', data: body);
        return PurchaseInvoice.fromJson(_map(res.data));
      });

  /// Sunucunun sonuç mesajını döndürür.
  Future<String> approve(
    int id, {
    required bool confirmWarnings,
    required bool registerDebt,
    required bool costIncludesVat,
    DateTime? dueDate,
  }) =>
      _guard(() async {
        final res = await dioClient.post('$_base/$id/approve', data: {
          'confirm_warnings': confirmWarnings,
          'register_debt': registerDebt,
          'cost_includes_vat': costIncludesVat,
          if (dueDate != null) 'due_date': formatApiDate(dueDate),
        });
        return '${_map(res.data)['message'] ?? 'Fatura stoğa işlendi.'}';
      });

  Future<void> reject(int id, {String? note}) =>
      _guard(() => dioClient.post('$_base/$id/reject', data: {'note': note}));

  Future<String> revert(int id, {String? note, bool force = false}) => _guard(() async {
        final res = await dioClient.post('$_base/$id/revert', data: {'note': note, 'force': force});
        return '${_map(res.data)['message'] ?? 'Fatura geri alındı.'}';
      });
}

final purchaseInvoiceRepositoryProvider =
    Provider<PurchaseInvoiceRepository>((ref) => PurchaseInvoiceRepository());

final purchaseInvoicesProvider = FutureProvider.autoDispose<List<PurchaseInvoice>>(
  (ref) => ref.read(purchaseInvoiceRepositoryProvider).list(),
);
