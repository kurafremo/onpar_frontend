import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/features/spare_parts/models/sale_record_model.dart';
import 'package:on_par/features/spare_parts/providers/spare_part_provider.dart';
import 'package:on_par/features/spare_parts/repositories/spare_part_repository.dart';
import 'package:on_par/features/spare_parts/views/sales_ledger_page.dart';

class _CountingRepo extends SparePartRepository {
  int calls = 0;
  bool fail = false;

  @override
  Future<List<SaleRecord>> getSalesHistory({String? plate, int? limit}) async {
    calls++;
    if (fail) throw Exception('Satış geçmişi çekilemedi: test');
    return [];
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  testWidgets('ana sayfa + satış defteri + gün gezme satış geçmişini tekrar tekrar istemez', (tester) async {
    final repo = _CountingRepo();
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [sparePartRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    container.listen(dailySalesProvider, (_, _) {}); // ana sayfa kartı
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SalesLedgerPage()),
    ));
    await tester.pumpAndSettle();
    final day = DateTime.now();
    for (var i = 1; i <= 3; i++) {
      container.read(ledgerDateProvider.notifier).setDate(day.subtract(Duration(days: i)));
      await tester.pumpAndSettle();
    }
    // Ana sayfa 1 + deftere girişte tazeleme 1; gün gezmek istek atmaz (önceden toplam 5'ti).
    expect(repo.calls, 2);

    // Elle yenileme yine sunucuya gider.
    await tester.tap(find.byTooltip('Yenile'));
    await tester.pumpAndSettle();
    expect(repo.calls, 3);

    // Sayfaya yeniden girişte veri bir kez tazelenir.
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SizedBox()),
    ));
    await tester.pumpAndSettle();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SalesLedgerPage()),
    ));
    await tester.pumpAndSettle();
    expect(repo.calls, 4);

    // Hata gizlenmez ve kendiliğinden tekrar denenmez.
    repo.fail = true;
    await tester.tap(find.byTooltip('Yenile'));
    await tester.pumpAndSettle();
    expect(repo.calls, 5);
    expect(container.read(dailyLedgerSalesProvider).error.toString(), contains('Satış geçmişi çekilemedi'));
  });
}
