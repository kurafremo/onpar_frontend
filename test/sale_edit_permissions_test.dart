import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/core/widgets/state_feedback_widget.dart';
import 'package:on_par/features/spare_parts/models/sale_record_model.dart';
import 'package:on_par/features/spare_parts/models/sales_history_page_model.dart';
import 'package:on_par/features/spare_parts/models/spare_part_model.dart';
import 'package:on_par/features/spare_parts/providers/auth_provider.dart';
import 'package:on_par/features/spare_parts/providers/sales_ledger_provider.dart';
import 'package:on_par/features/spare_parts/providers/spare_part_provider.dart';
import 'package:on_par/features/spare_parts/repositories/spare_part_repository.dart';
import 'package:on_par/features/spare_parts/views/sales_ledger_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeParts extends SparePartsNotifier {
  @override
  Future<List<SparePart>> build() async => [];
}

class _FakeRepo extends SparePartRepository {
  SaleRecord sale = _sale();
  Object? error;
  final deletes = <(String, String)>[];
  final updates = <(String, SaleRecord, String)>[];

  @override
  Future<SalesHistoryPage> getSalesHistoryPage(SalesHistoryFilter filter, {int offset = 0, int limit = 50}) async {
    if (error != null) throw error!;
    return SalesHistoryPage(
      items: [sale],
      total: 1,
      limit: limit,
      offset: 0,
      hasMore: false,
      summary: const SalesHistorySummary(saleCount: 1, totalAmount: 200, totalDiscount: 0),
    );
  }

  @override
  Future<void> deleteSale(String saleId, {required String reason}) async => deletes.add((saleId, reason));

  @override
  Future<void> updateSale(String saleId, SaleRecord updatedRecord, {required String reason}) async =>
      updates.add((saleId, updatedRecord, reason));
}

SaleRecord _sale({DateTime? at, String type = 'RETAIL', double? cost}) => SaleRecord(
      id: '12',
      partId: '7',
      partName: 'Yağ Filtresi',
      quantity: 2,
      unitPrice: 100,
      totalPrice: 200,
      saleType: type,
      unitBuyPrice: cost,
      createdAt: at ?? DateTime.utc(2026, 12, 11, 9),
    );

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));
  late _FakeRepo repo;
  setUp(() {
    repo = _FakeRepo();
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> open(WidgetTester tester, String role, {Size size = const Size(1400, 900)}) async {
    await tester.pumpWidget(const SizedBox()); // aynı testte yeniden açılınca önceki ekran kapansın
    await tester.pump();
    final container = ProviderContainer(retry: (_, _) => null, overrides: [
      sparePartRepositoryProvider.overrideWithValue(repo),
      sparePartsProvider.overrideWith(_FakeParts.new),
      userRoleProvider.overrideWithValue(AsyncData(role)),
      ledgerClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 11, 12)),
    ]);
    addTearDown(container.dispose);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SalesLedgerPage()),
    ));
    await tester.pumpAndSettle();
  }

  final edit = find.byTooltip('Düzenle');
  final remove = find.byTooltip('İptal Et / İade Al');
  final adjust = find.byTooltip('Tutar / İskonto Düzelt (Patron)');
  Finder field(String label) => find.widgetWithText(TextField, label);

  for (final (role, size) in const [
    ('admin', Size(1400, 900)),
    ('patron', Size(1400, 900)),
    ('parts_sales', Size(1400, 900)),
    ('parts_sales', Size(400, 800)),
  ]) {
    testWidgets('$role (${size.width.toInt()} px) düzenle ve sil düğmelerini görür', (tester) async {
      await open(tester, role, size: size);
      expect(edit, findsOneWidget);
      expect(remove, findsOneWidget);
      expect(adjust, role == 'parts_sales' ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('personel geçmiş günde, usta hiçbir zaman, kimse virmanda düğme görmez', (tester) async {
    repo.sale = _sale(at: DateTime.utc(2026, 12, 10, 20, 59)); // TSİ 23:59, dün
    await open(tester, 'parts_sales');
    expect(edit, findsNothing);
    expect(remove, findsNothing);
    await open(tester, 'patron');
    expect(edit, findsOneWidget);

    repo.sale = _sale();
    await open(tester, 'mechanic');
    expect(edit, findsNothing);

    repo.sale = _sale(type: 'TOROS_VIRMAN');
    for (final role in ['parts_sales', 'patron']) {
      await open(tester, role);
      expect(edit, findsNothing);
      expect(remove, findsNothing);
    }
  });

  testWidgets('silme nedeni yazılmadan onaylanamaz, neden sunucuya gider', (tester) async {
    await open(tester, 'parts_sales');
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Evet, İptal Et'));
    await tester.pumpAndSettle();
    expect(find.text('Neden en az 3 karakter olmalı.'), findsOneWidget);
    expect(repo.deletes, isEmpty);

    await tester.enterText(field('Silme nedeni *'), ' Müşteri iade etti ');
    await tester.tap(find.text('Evet, İptal Et'));
    await tester.pumpAndSettle();
    expect(repo.deletes, [('12', 'Müşteri iade etti')]);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('düzenlemede neden zorunlu; personel maliyet görmez', (tester) async {
    await open(tester, 'parts_sales');
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.textContaining('aliyet'), findsNothing);
    expect(find.textContaining('Alış'), findsNothing);
    await tester.enterText(field('Adet'), '1');
    await tester.tap(find.text('KAYDET'));
    await tester.pumpAndSettle();
    expect(find.text('Neden en az 3 karakter olmalı.'), findsOneWidget);
    expect(repo.updates, isEmpty);

    await tester.enterText(field('Değişiklik nedeni *'), 'Yanlış adet');
    await tester.tap(find.text('KAYDET'));
    await tester.pumpAndSettle();
    final (id, record, reason) = repo.updates.single;
    expect((id, record.quantity, record.totalPrice, reason), ('12', 1, 100, 'Yanlış adet'));
    expect(record.allowBelowCost, isFalse);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('patron maliyetin altına inerken uyarı görür ve onayı gönderilir', (tester) async {
    repo.sale = _sale(cost: 60);
    await open(tester, 'patron');
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.textContaining('Zararına satış'), findsNothing);
    await tester.enterText(field('Birim Fiyat (₺)'), '50');
    await tester.enterText(field('Değişiklik nedeni *'), 'Anlaşma');
    await tester.pumpAndSettle();
    expect(find.textContaining('Zararına satış'), findsOneWidget);
    await tester.tap(find.text('KAYDET'));
    await tester.pumpAndSettle();
    expect(repo.updates.single.$2.allowBelowCost, isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('eski sunucu "meşgul" değil "güncelleme gerekli" başlığı gösterir', (tester) async {
    repo.error = Exception('Sunucu güncel değil: satış defteri için önce sunucu güncellenmeli.');
    await open(tester, 'admin');
    expect(find.text('Sunucu Güncellemesi Gerekli'), findsOneWidget);
    expect(find.text('Sunucu Şu An Meşgul'), findsNothing);

    // Gerçek geçici hata eski başlığını korur.
    await tester.pumpWidget(MaterialApp(home: StateFeedbackWidget.error(error: Exception('HTTP 503'))));
    expect(find.text('Sunucu Şu An Meşgul'), findsOneWidget);
  });
}
