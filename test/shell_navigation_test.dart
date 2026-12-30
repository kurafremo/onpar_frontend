import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/core/constants/app_colors.dart';
import 'package:on_par/core/utils/snackbar_utils.dart';
import 'package:on_par/core/widgets/barcode_action_bottom_sheet.dart';
import 'package:on_par/core/widgets/erp_desktop_shell.dart';
import 'package:on_par/features/spare_parts/models/pending_approval_model.dart';
import 'package:on_par/features/spare_parts/models/sale_record_model.dart';
import 'package:on_par/features/spare_parts/models/sales_history_page_model.dart';
import 'package:on_par/features/spare_parts/models/spare_part_model.dart';
import 'package:on_par/features/spare_parts/providers/auth_provider.dart';
import 'package:on_par/features/spare_parts/providers/price_approvals_provider.dart';
import 'package:on_par/features/spare_parts/providers/spare_part_provider.dart';
import 'package:on_par/features/spare_parts/repositories/sale_price_queue_repository.dart';
import 'package:on_par/features/spare_parts/repositories/spare_part_repository.dart';
import 'package:on_par/features/spare_parts/views/home_page.dart';
import 'package:on_par/features/spare_parts/views/new_sale_page.dart';
import 'package:on_par/features/spare_parts/views/part_list_page.dart';
import 'package:on_par/features/spare_parts/views/sales_ledger_page.dart';
import 'package:on_par/features/spare_parts/views/critical_stock_page.dart';
import 'package:on_par/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuth extends AuthNotifier {
  _FakeAuth(this.role);
  final String role;
  @override
  AppUser? build() => AppUser(username: 'test', role: role);
}

class _FakeApprovals extends PendingApprovalsNotifier {
  @override
  Future<List<PendingPriceApproval>> build() async => [];
}

class _FakeParts extends SparePartsNotifier {
  @override
  Future<List<SparePart>> build() async => [];
}

class _FakeRepo extends SparePartRepository {
  @override
  Future<List<SaleRecord>> getSalesHistory({String? plate, int? limit}) async => [];
  @override
  Future<SalesHistoryPage> getSalesHistoryPage(SalesHistoryFilter filter, {int offset = 0, int limit = 50}) async =>
      SalesHistoryPage(
        items: const [],
        total: 0,
        limit: limit,
        offset: 0,
        hasMore: false,
        summary: const SalesHistorySummary(saleCount: 0, totalAmount: 0, totalDiscount: 0),
      );
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  Future<ProviderContainer> open(WidgetTester tester, String role) async {
    final container = ProviderContainer(retry: (_, _) => null, overrides: [
      authStateProvider.overrideWith(() => _FakeAuth(role)),
      pendingApprovalsProvider.overrideWith(_FakeApprovals.new),
      sparePartsProvider.overrideWith(_FakeParts.new),
      criticalSparePartsProvider.overrideWith((ref) async => []),
      salePriceQueueCountProvider.overrideWith((ref) async => 0),
      sparePartRepositoryProvider.overrideWithValue(_FakeRepo()),
    ]);
    addTearDown(container.dispose);
    if (role == 'admin') container.read(activeModuleProvider.notifier).switchModule(ActiveErpModule.onPar);
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Test yazı tipi gerçek yazı tipinden çok geniş; küçültülmezse sahte taşma hataları çıkar.
    tester.platformDispatcher.textScaleFactorTestValue = 0.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        scaffoldMessengerKey: rootScaffoldMessengerKey,
        home: const RoleBasedRouteGuard(),
      ),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  Finder inMenu(String label) =>
      find.descendant(of: find.byType(ErpDesktopShell), matching: find.widgetWithText(InkWell, label)).first;

  Future<void> menu(WidgetTester tester, String label) async {
    await tester.tap(inMenu(label));
    await tester.pumpAndSettle();
  }

  /// Turuncu şeridi yanan menü satırları.
  List<String> highlighted(WidgetTester tester) {
    final strips = find.byWidgetPredicate((w) =>
        w is AnimatedContainer &&
        w.constraints?.maxWidth == 3 &&
        w.constraints?.maxHeight == 20 &&
        (w.decoration as BoxDecoration?)?.color == AppColors.energeticOrange);
    return [
      for (final strip in strips.evaluate())
        tester
            .widget<Text>(find
                .descendant(
                  of: find.ancestor(of: find.byWidget(strip.widget), matching: find.byType(Row)).first,
                  matching: find.byType(Text),
                )
                .first)
            .data!,
    ];
  }

  /// Ana sayfadaki hızlı işlem kartı (menüdeki aynı adlı satır değil).
  Future<void> openLedgerFromCard(WidgetTester tester) async {
    final card = find.descendant(of: find.byType(HomePage), matching: find.text('Satış Defteri'));
    await tester.ensureVisible(card.first);
    await tester.tap(card.first);
    await tester.pumpAndSettle();
    expect(find.byType(SalesLedgerPage), findsOneWidget);
  }

  for (final role in ['admin', 'parts_sales']) {
    testWidgets('$role: karttan açılan sayfadan Ana Panel düğmesi ana sayfaya döner', (tester) async {
      await open(tester, role);
      expect(highlighted(tester), ['OnPar Ana Panel']);

      await openLedgerFromCard(tester);
      expect(highlighted(tester), ['Satış Defteri']); // vurgu ekrandaki sayfayı izler

      await menu(tester, 'OnPar Ana Panel');
      expect(find.byType(SalesLedgerPage), findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
      expect(highlighted(tester), ['OnPar Ana Panel']);
    });
  }

  testWidgets('itilmiş sayfadan başka sekmeye geçilir, geri dönünce eski sayfa kalmaz', (tester) async {
    await open(tester, 'admin');
    await openLedgerFromCard(tester);
    await menu(tester, 'Stok & Parça Kataloğu');
    expect(find.byType(PartsListPage), findsOneWidget);
    expect(highlighted(tester), ['Stok & Parça Kataloğu']);

    await menu(tester, 'OnPar Ana Panel');
    expect(find.byType(HomePage), findsOneWidget);
    expect(find.byType(SalesLedgerPage, skipOffstage: false), findsNothing);

    await menu(tester, 'Hızlı Satış / POS');
    expect(find.byType(NewSalePage), findsOneWidget);
    expect(highlighted(tester), ['Hızlı Satış / POS']);
  });

  testWidgets('itilmiş sayfadan menü sayfası açılır, geri tuşu ana sayfaya çıkar', (tester) async {
    await open(tester, 'parts_sales');
    await openLedgerFromCard(tester);
    await menu(tester, 'Kritik Stok Uyarıları');
    expect(find.byType(CriticalStockPage), findsOneWidget);
    rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(SalesLedgerPage), findsNothing);
    expect(find.byType(HomePage), findsOneWidget);
    expect(highlighted(tester), ['OnPar Ana Panel']);
  });

  testWidgets('itilmiş sayfa kendi geri düğmesiyle kapanınca vurgu geri gelir', (tester) async {
    await open(tester, 'admin');
    await openLedgerFromCard(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(highlighted(tester), ['OnPar Ana Panel']);
  });

  testWidgets('modül değişip dönünce eski sayfanın vurgusu kalmaz', (tester) async {
    final container = await open(tester, 'admin');
    await openLedgerFromCard(tester);
    final module = container.read(activeModuleProvider.notifier);
    await tester.pumpWidget(const SizedBox()); // OnPar çalışma alanı kapanır
    await tester.pump();
    module.switchModule(ActiveErpModule.onPar);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(navigatorKey: rootNavigatorKey, home: const RoleBasedRouteGuard()),
    ));
    await tester.pumpAndSettle();
    expect(container.read(activeBottomTabIndexProvider), 0);
    expect(find.byType(HomePage), findsOneWidget);
    expect(highlighted(tester), ['OnPar Ana Panel']);
  });
}
