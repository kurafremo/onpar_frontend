import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/features/spare_parts/models/sale_price_queue_model.dart';
import 'package:on_par/features/spare_parts/repositories/sale_price_queue_repository.dart';
import 'package:on_par/features/spare_parts/views/sale_price_queue_page.dart';

Map<String, dynamic> _json(int id, {double sell = 150, double suggested = 180, double cost = 120, bool vat = true}) => {
      'id': id,
      'name': 'Balata $id',
      'brand': 'Bosch',
      'oem_code': 'OEM$id',
      'source': 'INVOICE',
      'invoice_id': 7,
      'invoice_no': 'FTR-7',
      'old_cost': 100,
      'new_cost': cost,
      'unit_cost': cost,
      'cost_change_percent': 20,
      'recorded_cost': vat ? cost : 100,
      'cost_includes_vat': vat,
      'vat_rate': 20,
      'current_sell_price': sell,
      'current_margin_percent': sell == 0 ? null : 50,
      'suggested_sale_price': suggested,
      'suggestion_mode': 'KEEP_MARGIN',
      'is_zero_price': sell == 0,
      'is_loss_risk': sell > 0 && sell < cost,
      'warnings': const [],
    };

class _FakeRepo extends SalePriceQueueRepository {
  _FakeRepo(this.rows);

  final List<Map<String, dynamic>> rows;
  List<SalePriceChange>? applied;
  bool? allowBelowCost;
  List<int>? dismissed;
  final suggestions = <String>[];

  @override
  Future<SaleQueueData> list({SaleQueueStatus status = SaleQueueStatus.pending, String baseCost = 'LAST'}) async =>
      SaleQueueData.fromJson({'items': rows, 'total': rows.length, 'sale_price_includes_vat': true, 'min_category_samples': 10});

  @override
  Future<List<SaleQueueItem>> suggest({
    required List<int> ids,
    required String baseCost,
    required String mode,
    double? percent,
    int? roundTo,
  }) async {
    suggestions.add('$ids $baseCost $mode $percent $roundTo');
    return [
      for (final id in ids)
        SaleQueueItem.fromJson({
          ..._json(id, cost: baseCost == 'AVG' ? 110 : 120, suggested: baseCost == 'AVG' ? 165 : 168),
          'suggestion_mode': mode,
        }),
    ];
  }

  @override
  Future<String> apply({
    required List<SalePriceChange> changes,
    required String baseCost,
    required bool allowBelowCost,
  }) async {
    applied = changes;
    this.allowBelowCost = allowBelowCost;
    return 'tamam';
  }

  @override
  Future<String> dismiss(List<int> ids) async {
    dismissed = ids;
    return 'çıkarıldı';
  }

  @override
  Future<int> count() async => rows.length;
}

Future<void> _pump(WidgetTester tester, _FakeRepo repo) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [salePriceQueueRepositoryProvider.overrideWithValue(repo)],
    child: const MaterialApp(home: SalePriceQueuePage()),
  ));
  await tester.pumpAndSettle();
}

Finder _field(int id) => find.byKey(ValueKey('price-$id'));
String _text(WidgetTester tester, int id) => tester.widget<TextField>(_field(id)).controller!.text;
Finder _rowBox(int id) => find.descendant(of: find.byKey(ValueKey(id)), matching: find.byType(Checkbox));

Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  test('fiyat girişi: binlik nokta, virgül, 0 reddi', () {
    expect(parsePriceInput('1.250'), 1250);
    expect(parsePriceInput('1.234,50 ₺'), 1234.5);
    expect(parsePriceInput('12.5'), 12.5);
    for (final bad in ['', '0', '0,00', '-5', 'abc', '0,001']) {
      expect(parsePriceInput(bad), isNull, reason: bad);
    }
  });

  test('yuvarlama maliyetin altına indirmez', () {
    expect(roundToStep(172.5, 5, 100), 175);
    expect(roundToStep(172.83, 10, 100), 170);
    expect(roundToStep(123.45, 10, 123.45), 130);
    expect(roundToStep(2, 10, null), 10);
  });

  testWidgets('elle yazılan fiyatta marj ve zarar uyarısı canlı değişir', (tester) async {
    await _pump(tester, _FakeRepo([_json(1)]));
    expect(_text(tester, 1), '180,00');
    expect(find.textContaining('Marj %50 • Kâr'), findsOneWidget);
    await tester.enterText(_field(1), '150');
    await tester.pump();
    expect(find.textContaining('Marj %25 • Kâr'), findsOneWidget);
    expect(find.textContaining('ZARARINA SATIŞ'), findsNothing);
    await tester.enterText(_field(1), '119,99');
    await tester.pump();
    expect(find.textContaining('ZARARINA SATIŞ'), findsOneWidget);
  });

  testWidgets('zararına satış işaretlenmeden gönderilmez; 0 TL hiç gönderilmez', (tester) async {
    final repo = _FakeRepo([_json(1), _json(2)]);
    await _pump(tester, repo);
    await tester.tap(_rowBox(1));
    await tester.enterText(_field(1), '0');
    await tester.pump();
    final approve = find.textContaining('Seçilen Satış Fiyatlarını Onayla');
    await tester.tap(approve);
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    await _drain(tester);

    await tester.enterText(_field(1), '100');
    await tester.pump();
    await tester.tap(approve);
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Fiyatları Güncelle');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.text('Zararına satışı onaylıyorum'));
    await tester.pump();
    await tester.tap(confirm);
    await tester.pump(const Duration(milliseconds: 500));
    expect(repo.allowBelowCost, isTrue);
    expect(repo.applied!.single.toJson(), {
      'id': 1,
      'new_sale_price': '100.00',
      'suggested_sale_price': '180.00',
      'suggestion_mode': 'KEEP_MARGIN',
    });
    await _drain(tester);
    expect(_field(1), findsNothing);
    expect(_field(2), findsOneWidget);
  });

  testWidgets('araç çubuğu yalnız seçili satırı değiştirir; ortalama elle yazılanı korur', (tester) async {
    final repo = _FakeRepo([_json(1), _json(2)]);
    await _pump(tester, repo);
    await tester.tap(_rowBox(1));
    await tester.pump();
    await tester.tap(find.text('Oranı Uygula'));
    await tester.pumpAndSettle();
    expect(repo.suggestions, ['[1] LAST FIXED 30.0 null']);
    expect((_text(tester, 1), _text(tester, 2)), ('168,00', '180,00'));

    await tester.enterText(_field(2), '199');
    await tester.tap(find.text('Ortalama'));
    await tester.pumpAndSettle();
    expect((_text(tester, 1), _text(tester, 2)), ('165,00', '199'));

    await tester.tap(_rowBox(2));
    await tester.pump();
    await tester.tap(find.text("5 TL'ye Yuvarla"));
    await tester.pumpAndSettle();
    expect(repo.suggestions.last, '[1] AVG FIXED 30.0 5');
    expect(_text(tester, 2), '200,00');
  });

  testWidgets('filtreler, 0 TL etiketi, KDV notu ve gizli satırın işleme girmemesi', (tester) async {
    final repo = _FakeRepo([_json(1, sell: 0), _json(2, sell: 110), _json(3, vat: false)]);
    await _pump(tester, repo);
    expect(find.text('Yeni Ürün (0 TL)'), findsOneWidget);
    expect(find.textContaining('KDV DAHİL'), findsOneWidget);
    expect(find.textContaining('KDV hariç, %20'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first); // tümünü seç
    await tester.pump();
    await tester.tap(find.text('Zararına Risk (1)'));
    await tester.pumpAndSettle();
    expect((_field(1).evaluate().length, _field(2).evaluate().length), (0, 1));
    await tester.tap(find.text('Kuyruktan Çıkar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fiyatı Koru, Çıkar'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(repo.dismissed, [2]);
    await _drain(tester);
  });

  testWidgets('dar ekranda taşma olmaz', (tester) async {
    await _pump(tester, _FakeRepo([_json(1)]));
    tester.view.physicalSize = const Size(380, 800);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
