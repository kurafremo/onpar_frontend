// Masaüstünde yerel satış kuyruğu yoktur: bağlantı koparsa satış "tamamlandı" sayılmamalı.
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/network/dio_client.dart';
import 'package:on_par/features/spare_parts/models/sale_record_model.dart';
import 'package:on_par/features/spare_parts/providers/spare_part_provider.dart';
import 'package:on_par/features/spare_parts/repositories/erp_admin_repository.dart';

class _FailingAdapter implements HttpClientAdapter {
  _FailingAdapter(this.type);
  final DioExceptionType type;
  int posts = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'POST') posts++;
    throw DioException(requestOptions: options, type: type);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  final sale = SaleRecord(
    partId: '1',
    partName: 'Yağ Filtresi',
    quantity: 1,
    unitPrice: 100,
    totalPrice: 100,
  );

  Future<String> failureOf(DioExceptionType type, Future<void> Function(ProviderContainer) save) async {
    dioClient.httpClientAdapter = _FailingAdapter(type);
    final container = ProviderContainer(retry: (_, _) => null);
    addTearDown(container.dispose);
    try {
      await save(container);
    } catch (e) {
      return e.toString();
    }
    return 'BAŞARILI';
  }

  final paths = <String, Future<void> Function(ProviderContainer)>{
    'toplu satış': (c) => c.read(sparePartsProvider.notifier).recordBulkSale([sale]),
    'tekli satış': (c) => c.read(sparePartsProvider.notifier).recordSale(sale),
    'esnek fiyatlı satış': (_) => ErpAdminRepository().recordFlexibleBulkSale([sale]),
  };

  for (final MapEntry(key: name, value: save) in paths.entries) {
    test('$name: bağlantı hiç kurulamazsa kaydedilmediği söylenir', () async {
      expect(await failureOf(DioExceptionType.connectionTimeout, save), contains('KAYDEDİLMEDİ'));
    });

    test('$name: yanıt gelmezse satış defteri kontrolü istenir, tekrar gönderilmez', () async {
      for (final type in [DioExceptionType.receiveTimeout, DioExceptionType.connectionError]) {
        expect(await failureOf(type, save), contains('Satış Defteri'), reason: '$type');
        expect((dioClient.httpClientAdapter as _FailingAdapter).posts, 1, reason: '$type');
      }
    });
  }
}
