import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/core/network/dio_client.dart';
import 'package:on_par/core/widgets/erp_pdf_preview_page.dart';
import 'package:on_par/features/spare_parts/models/sale_record_model.dart';
import 'package:on_par/features/spare_parts/models/sales_history_page_model.dart';
import 'package:on_par/features/spare_parts/providers/auth_provider.dart';
import 'package:on_par/features/spare_parts/providers/sales_ledger_provider.dart';
import 'package:on_par/features/spare_parts/providers/spare_part_provider.dart';
import 'package:on_par/features/spare_parts/repositories/spare_part_repository.dart';
import 'package:on_par/features/spare_parts/views/receipt_detail_page.dart';
import 'package:on_par/features/spare_parts/views/sales_ledger_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _Request = ({SalesHistoryFilter filter, int offset, int limit});

/// Sunucuyu taklit eder: [total] kayıtlık defterden istenen sayfayı döner.
class _FakeRepo extends SparePartRepository {
  int historyCalls = 0;
  int total = 0;
  Object? error;
  int virmanTotal = 0;
  final List<_Request> requests = [];
  Future<void> Function(SalesHistoryFilter filter)? delay;

  @override
  Future<List<SaleRecord>> getSalesHistory({String? plate, int? limit}) async {
    historyCalls++;
    return [];
  }

  @override
  Future<SalesHistoryPage> getSalesHistoryPage(
    SalesHistoryFilter filter, {
    int offset = 0,
    int limit = kLedgerPageSize,
  }) async {
    requests.add((filter: filter, offset: offset, limit: limit));
    await delay?.call(filter);
    if (error != null) throw error!;
    final total = filter.paymentMethod == 'TOROS_VIRMAN' ? virmanTotal : this.total;
    final count = (total - offset).clamp(0, limit);
    return SalesHistoryPage(
      items: [
        for (var i = 0; i < count; i++)
          SaleRecord(
            id: '${total - offset - i}',
            partId: '1',
            partName: filter.search.isEmpty ? 'Parça' : 'Sonuç ${filter.search}',
            quantity: 1,
            unitPrice: 10,
            totalPrice: 10,
            createdAt: DateTime.utc(2026, 12, 10, 9),
            saleType: virmanTotal > 0 ? 'TOROS_VIRMAN' : 'RETAIL',
            workOrderId: virmanTotal > 0 ? 5 : null,
            workOrderNumber: virmanTotal > 0 ? 'WO-5' : null,
          ),
      ],
      total: total,
      limit: limit,
      offset: offset,
      hasMore: offset + count < total,
      summary: SalesHistorySummary(saleCount: total, totalAmount: 98765.43, totalDiscount: 12.5),
    );
  }
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);
  final ResponseBody Function(RequestOptions options) reply;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? _, Future<void>? _) async => reply(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json'],
      },
    );

// 10 Aralık 2026 23:30 UTC = 11 Aralık 02:30 TSİ: sunucu günü artık 11'idir.
final _now = DateTime.utc(2026, 12, 10, 23, 30);

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  late _FakeRepo repo;
  setUp(() {
    repo = _FakeRepo();
    SharedPreferences.setMockInitialValues({});
  });

  Future<ProviderContainer> open(WidgetTester tester, {String role = 'admin', Size size = const Size(1400, 900)}) async {
    final container = ProviderContainer(retry: (_, _) => null, overrides: [
      sparePartRepositoryProvider.overrideWithValue(repo),
      userRoleProvider.overrideWithValue(AsyncData(role)),
      ledgerClockProvider.overrideWithValue(() => _now),
    ]);
    addTearDown(container.dispose);
    container.listen(dailySalesProvider, (_, _) {}); // ana sayfa kartı
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SalesLedgerPage()),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('açılış tek sayfa isteği atar, eski geçmiş ucunu tekrar çağırmaz', (tester) async {
    final container = await open(tester);
    expect(repo.requests, hasLength(1));
    expect(repo.historyCalls, 1); // yalnız ana sayfa kartının kendi isteği

    await tester.tap(find.byTooltip('Yenile'));
    await tester.pumpAndSettle();
    expect(repo.requests, hasLength(2));
    expect(repo.historyCalls, 1);

    // Başka bir yerde satış yazılınca ikisi de birer kez tazelenir.
    container.invalidate(salesDataVersionProvider);
    await tester.pumpAndSettle();
    expect(repo.requests, hasLength(3));
    expect(repo.historyCalls, 2);
  });

  testWidgets('hızlı tarih seçimleri TSİ gününe göre doğru aralığı ister', (tester) async {
    await open(tester);
    expect(repo.requests.single.filter.startDate, DateTime(2026, 12, 11));
    expect(repo.requests.single.filter.endDate, DateTime(2026, 12, 11));

    final expected = <String, (DateTime?, DateTime?)>{
      'Dün': (DateTime(2026, 12, 10), DateTime(2026, 12, 10)),
      'Son 7 Gün': (DateTime(2026, 12, 5), DateTime(2026, 12, 11)),
      'Bu Ay': (DateTime(2026, 12, 1), DateTime(2026, 12, 11)),
      'Geçen Ay': (DateTime(2026, 11, 1), DateTime(2026, 11, 30)),
      'Tüm Zamanlar': (null, null),
    };
    for (final MapEntry(key: label, value: range) in expected.entries) {
      final before = repo.requests.length;
      await tester.tap(find.widgetWithText(ChoiceChip, label));
      await tester.pumpAndSettle();
      expect(repo.requests, hasLength(before + 1), reason: label);
      expect(repo.requests.last.filter.startDate, range.$1, reason: label);
      expect(repo.requests.last.filter.endDate, range.$2, reason: label);
    }
  });

  testWidgets('özel aralık Türkçe takvimle seçilir', (tester) async {
    await open(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Özel Tarih Aralığı'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aralık 2026'), findsWidgets);
    await tester.tap(find.text('2').last);
    await tester.pump();
    await tester.tap(find.text('4').last);
    await tester.pump();
    await tester.tap(find.text('Uygula'));
    await tester.pumpAndSettle();
    expect(repo.requests.last.filter.startDate, DateTime(2026, 12, 2));
    expect(repo.requests.last.filter.endDate, DateTime(2026, 12, 4));
  });

  testWidgets('sayfalama ve filtre değişince başa dönüş', (tester) async {
    repo.total = 125;
    await open(tester);
    expect(find.text('1–50 / 125 kayıt'), findsOneWidget);

    await tester.tap(find.text('Sonraki'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sonraki'));
    await tester.pumpAndSettle();
    expect(repo.requests.last.offset, 100);
    expect(find.text('101–125 / 125 kayıt'), findsOneWidget);

    // Son sayfada "Sonraki" kapalıdır.
    final count = repo.requests.length;
    await tester.tap(find.text('Sonraki'));
    await tester.pumpAndSettle();
    expect(repo.requests, hasLength(count));

    await tester.tap(find.text('Önceki'));
    await tester.pumpAndSettle();
    expect(find.text('51–100 / 125 kayıt'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Bu Ay'));
    await tester.pumpAndSettle();
    expect(repo.requests.last.offset, 0);
    expect(find.text('1–50 / 125 kayıt'), findsOneWidget);
  });

  testWidgets('son sayfadaki kayıtlar silinirse önceki dolu sayfa gösterilir', (tester) async {
    repo.total = 51;
    await open(tester);
    await tester.tap(find.text('Sonraki'));
    await tester.pumpAndSettle();
    expect(find.text('51–51 / 51 kayıt'), findsOneWidget);
    repo.total = 50;
    await tester.tap(find.byTooltip('Yenile'));
    await tester.pumpAndSettle();
    expect(find.text('1–50 / 50 kayıt'), findsOneWidget);
  });

  testWidgets('özet sunucudan gelir, sayfadaki satırlardan hesaplanmaz', (tester) async {
    repo.total = 125;
    await open(tester);
    expect(find.text('125'), findsOneWidget);
    expect(find.textContaining('98.765,43'), findsOneWidget);
    expect(find.textContaining('12,50'), findsOneWidget);
  });

  testWidgets('arama her harfte istek atmaz', (tester) async {
    await open(tester);
    final field = find.widgetWithText(TextField, 'Müşteri, parça veya satış no');
    for (final text in ['b', 'ba', 'bal']) {
      await tester.enterText(field, text);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(repo.requests, hasLength(1));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(repo.requests, hasLength(2));
    expect(repo.requests.last.filter.search, 'bal');

    await tester.enterText(find.widgetWithText(TextField, 'Plaka'), '34 abc');
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(repo.requests, hasLength(3));
    expect(repo.requests.last.filter.plate, '34ABC');
    expect(repo.requests.last.filter.search, 'bal');
  });

  testWidgets('ödeme yöntemi filtresi', (tester) async {
    await open(tester);
    await tester.tap(find.text('Tüm Ödemeler'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Toros Virman').last);
    await tester.pumpAndSettle();
    expect(repo.requests.last.filter.paymentMethod, 'TOROS_VIRMAN');
  });

  testWidgets('geç gelen eski yanıt yeni filtreyi ezmez', (tester) async {
    repo.total = 1;
    final container = await open(tester);
    final slow = Completer<void>();
    repo.delay = (f) => f.search == 'eski' ? slow.future : Future.value();
    final query = container.read(salesLedgerQueryProvider.notifier);
    query.setText(plate: '', search: 'eski');
    await tester.pump();
    query.setText(plate: '', search: 'yeni');
    await tester.pumpAndSettle();
    expect(find.text('Sonuç yeni'), findsOneWidget);
    slow.complete();
    await tester.pumpAndSettle();
    expect(find.text('Sonuç yeni'), findsOneWidget);
    expect(find.text('Sonuç eski'), findsNothing);
  });

  testWidgets('boş sonuç ve hata durumu', (tester) async {
    await open(tester);
    expect(find.text('Satış Kaydı Yok'), findsOneWidget);
    expect(find.text('0 kayıt'), findsOneWidget);

    repo.error = Exception('Satış geçmişi çekilemedi: test');
    await tester.tap(find.byTooltip('Yenile'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Satış geçmişi çekilemedi'), findsOneWidget);
    expect(repo.requests, hasLength(2)); // kendiliğinden tekrar denenmez
  });

  testWidgets('çalışan yalnız bugünü görür, tutar toplamını görmez', (tester) async {
    repo.total = 3;
    final container = await open(tester, role: 'parts_sales');
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.textContaining('98.765,43'), findsNothing);
    container.read(salesLedgerQueryProvider.notifier).setPreset(LedgerDatePreset.all);
    await tester.pumpAndSettle();
    expect(repo.requests.last.filter.startDate, DateTime(2026, 12, 11));
    expect(repo.requests.last.filter.endDate, DateTime(2026, 12, 11));
  });

  testWidgets('telefon genişliğinde taşma olmaz', (tester) async {
    repo.total = 125;
    await open(tester, size: const Size(360, 640));
    expect(tester.takeException(), isNull);
    expect(find.text('1–50 / 125 kayıt'), findsOneWidget);
  });

  testWidgets('PDF ekrandaki sayfayı değil bütün kayıtları içerir', (tester) async {
    repo.total = 1150; // pdf paketinin varsayılan 20 sayfa sınırını aşar
    await open(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Tüm Zamanlar'));
    await tester.pumpAndSettle();
    repo.requests.clear();
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('A4 PDF Önizle & Yazdır'));
      for (var i = 0; i < 200 && find.byType(ErpPdfPreviewPage).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    expect(repo.requests.map((r) => r.offset), [0, 200, 400, 600, 800, 1000]);
    final preview = tester.widget<ErpPdfPreviewPage>(find.byType(ErpPdfPreviewPage));
    expect(preview.fileName, 'OnPar_Satis_Defteri_Tum_Zamanlar.pdf');
    expect(preview.pdfBytes.length, greaterThan(10000));
  });

  testWidgets('virman fişi sayfa dışında kalan kalemleri de içerir', (tester) async {
    repo.total = 1;
    repo.virmanTotal = 3;
    await open(tester);
    await tester.tap(find.text('Parça'));
    await tester.pumpAndSettle();
    expect(repo.requests.last.filter.paymentMethod, 'TOROS_VIRMAN');
    expect(repo.requests.last.filter.startDate, DateTime(2026, 12, 10));
    expect(tester.widget<ReceiptDetailPage>(find.byType(ReceiptDetailPage)).records, hasLength(3));
  });

  test('dışa aktarma filtredeki bütün sayfaları toplar, çok büyükse yarım liste vermez', () async {
    repo.total = 450;
    final all = await fetchAllLedgerSales(repo, const SalesHistoryFilter(search: 'x'));
    expect(all.items, hasLength(450));
    expect(repo.requests.map((r) => r.offset), [0, 200, 400]);
    expect(all.summary.totalAmount, 98765.43);

    repo.total = kLedgerExportLimit + 1;
    expect(fetchAllLedgerSales(repo, const SalesHistoryFilter()), throwsA(isA<Exception>()));
  });

  test('repository doğru parametreleri yollar ve eski sunucuyu açıklar', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final original = dioClient.httpClientAdapter;
    addTearDown(() => dioClient.httpClientAdapter = original);
    late Uri uri;
    dioClient.httpClientAdapter = _Adapter((o) {
      uri = o.uri;
      return _json({
        'items': [
          {'id': 7, 'spare_part_id': 1, 'part_name': 'Balata', 'quantity': 2, 'unit_price': 5.0, 'total_price': 10.0,
            'sale_date': '2026-12-09T21:30:00Z', 'payment_method': 'Nakit'},
        ],
        'total': 51, 'limit': 50, 'offset': 50, 'has_more': false,
        'summary': {'sale_count': 51, 'total_amount': 510.0, 'total_discount': 1.5},
      });
    });
    final page = await SparePartRepository().getSalesHistoryPage(
      SalesHistoryFilter(startDate: DateTime(2026, 12, 1), endDate: DateTime(2026, 12, 9), plate: '34ABC'),
      offset: 50,
    );
    expect(uri.path, '/api/sales/history/paged');
    expect(uri.queryParameters, {
      'start_date': '2026-12-01', 'end_date': '2026-12-09', 'plate': '34ABC', 'limit': '50', 'offset': '50',
    });
    expect(page.items.single.partName, 'Balata');
    expect((page.total, page.offset, page.hasMore, page.summary.totalDiscount), (51, 50, false, 1.5));

    dioClient.httpClientAdapter = _Adapter((_) => _json({'detail': 'Not Found'}, 404));
    await expectLater(
      SparePartRepository().getSalesHistoryPage(const SalesHistoryFilter()),
      throwsA(predicate((e) => '$e'.contains('Sunucu güncel değil'))),
    );
  });
}
