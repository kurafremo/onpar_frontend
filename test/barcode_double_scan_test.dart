import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/core/network/dio_client.dart';
import 'package:on_par/core/services/hardware_barcode_service.dart';
import 'package:on_par/core/utils/snackbar_utils.dart';
import 'package:on_par/core/widgets/barcode_action_bottom_sheet.dart';
import 'package:on_par/features/spare_parts/models/sale_record_model.dart';
import 'package:on_par/features/spare_parts/models/spare_part_model.dart';
import 'package:on_par/features/spare_parts/providers/auth_provider.dart';
import 'package:on_par/features/spare_parts/providers/cart_provider.dart';
import 'package:on_par/features/spare_parts/providers/label_queue_provider.dart';
import 'package:on_par/features/spare_parts/providers/spare_part_provider.dart';
import 'package:on_par/features/spare_parts/repositories/spare_part_repository.dart';
import 'package:on_par/features/spare_parts/views/sales_ledger_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

// "1" ve "6" içerir: açık pencerede kısayol sanılabilecek rakamlar.
const _barcode = '1698123456789';

final _part = SparePart(
  id: '7',
  name: 'Yağ Filtresi',
  barcode: _barcode,
  buyPrice: 60,
  sellPrice: 100,
  stockQuantity: 5,
);

class _FakeAuth extends AuthNotifier {
  @override
  AppUser? build() => AppUser(username: 'tezgah', role: 'parts_sales');
}

class _FakeParts extends SparePartsNotifier {
  @override
  Future<List<SparePart>> build() async => [_part];
}

/// Sunucunun yerine geçer: gelen satışı saklar, satış defterinde aynen geri verir.
class _Server implements HttpClientAdapter {
  final sold = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? _, Future<void>? _) async {
    Object body = [];
    if (options.method == 'POST') {
      final items = (options.data as Map)['items'] as List;
      sold.addAll(items.map((i) => {...(i as Map).cast<String, dynamic>(), 'id': 1}));
    } else if (options.path.contains('/paged')) {
      body = {
        'items': [for (final s in sold) {...s, 'sale_date': DateTime.now().toUtc().toIso8601String()}],
        'total': sold.length,
        'limit': 50,
        'offset': 0,
        'has_more': false,
        'summary': {'sale_count': sold.length, 'total_amount': 200.0, 'total_discount': 0.0},
      };
    }
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      'content-type': ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    // Test çatısı klavye dinleyicilerini her testte siler; servis tekildir.
    HardwareBarcodeService()
      ..stopListening()
      ..startListening();
  });

  Future<ProviderContainer> open(WidgetTester tester, {required int tab}) async {
    final container = ProviderContainer(retry: (_, _) => null, overrides: [
      authStateProvider.overrideWith(_FakeAuth.new),
      sparePartsProvider.overrideWith(_FakeParts.new),
    ]);
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        scaffoldMessengerKey: rootScaffoldMessengerKey,
        builder: (_, child) => GlobalBarcodeListenerWidget(child: child!),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    ));
    await container.read(sparePartsProvider.future);
    container.read(activeBottomTabIndexProvider.notifier).setTab(tab);
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> wait(WidgetTester tester, int ms) =>
      tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

  /// Okuyucu gibi: rakamlar peş peşe, sonda Enter.
  Future<void> scanWithKeys(WidgetTester tester, String code) async {
    for (final digit in code.split('')) {
      await tester.sendKeyEvent(LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + int.parse(digit)));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  int cartQuantity(ProviderContainer c) => c.read(cartProvider).fold(0, (sum, item) => sum + item.quantity);

  testWidgets('POS: 250 ms arayla iki okutma sepette, JSON\'da ve defterde 2 adettir', (tester) async {
    final container = await open(tester, tab: 2);
    HardwareBarcodeService().triggerBarcodeScanned(_barcode);
    await tester.pump();
    await wait(tester, 250); // kasiyerin seri okutması
    HardwareBarcodeService().triggerBarcodeScanned(_barcode);
    await tester.pumpAndSettle();
    expect(cartQuantity(container), 2);

    final server = _Server();
    final previous = dioClient.httpClientAdapter;
    dioClient.httpClientAdapter = server;
    addTearDown(() => dioClient.httpClientAdapter = previous);
    final item = container.read(cartProvider).single;
    await tester.runAsync(() => SparePartRepository().recordBulkSale([
          SaleRecord(
            partId: item.part.id!,
            partName: item.part.name,
            quantity: item.quantity,
            unitPrice: item.unitPrice,
            totalPrice: item.netTotal,
          ),
        ]));
    expect(server.sold.single['quantity'], 2);
    expect(server.sold.single['total_price'], 200);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SalesLedgerPage()),
    ));
    await wait(tester, 100);
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget); // Adet sütunu
    expect(find.text('₺200,00'), findsOneWidget); // Toplam sütunu
  });

  testWidgets('aynı okumanın anlık çift bildirimi tek adet sayılır', (tester) async {
    final container = await open(tester, tab: 2);
    HardwareBarcodeService()
      ..triggerBarcodeScanned(_barcode)
      ..triggerBarcodeScanned(_barcode);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(cartQuantity(container), 1);
  });

  testWidgets('pencere açıkken ikinci okutma adedi 2 yapar, rakamları kısayol sayılmaz', (tester) async {
    final container = await open(tester, tab: 0);
    await scanWithKeys(tester, _barcode);
    expect(find.byType(BarcodeActionBottomSheet), findsOneWidget);
    await wait(tester, 250);
    await scanWithKeys(tester, _barcode);

    expect(find.byType(BarcodeActionBottomSheet), findsOneWidget);
    expect(container.read(labelQueueProvider), isEmpty);
    expect(cartQuantity(container), 0); // seçim yapılmadan sepete girmez
    expect(find.textContaining('2 adet okutuldu'), findsOneWidget);

    await wait(tester, 250);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1); // elle basılan [1] Satış Yap
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(BarcodeActionBottomSheet), findsNothing);
    expect(cartQuantity(container), 2);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
