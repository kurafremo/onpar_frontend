import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/features/spare_parts/models/purchase_invoice_model.dart';
import 'package:on_par/features/spare_parts/models/supplier_model.dart';
import 'package:on_par/features/spare_parts/providers/supplier_provider.dart';
import 'package:on_par/features/spare_parts/repositories/purchase_invoice_repository.dart';
import 'package:on_par/features/spare_parts/views/purchase_invoice_detail_page.dart';

Map<String, dynamic> _json({List<Map<String, dynamic>> warnings = const [], String? action = 'LINK'}) => {
      'id': 7,
      'status': 'DRAFT',
      'source_type': 'XML',
      'supplier_id': 3,
      'supplier_name': 'Başbuğ',
      'invoice_no': 'ABC1',
      'invoice_date': '2026-12-10',
      'subtotal': 2052.0,
      'payable_total': 2462.4,
      'cost_includes_vat': true,
      'warnings': <Map<String, dynamic>>[],
      'problems': <String>[],
      'items': [
        {
          'id': 11,
          'line_no': 1,
          'raw_name': "Yağ Filtresi 12'li",
          'quantity': 2.0,
          'unit': 'KOLİ',
          'pack_multiplier': 12,
          'unit_price': 1200.0,
          'discount_rates': '10+5',
          'vat_rate': 20.0,
          'line_total': 2052.0,
          'action': action,
          'spare_part_id': action == 'LINK' ? 42 : null,
          'part_name': action == 'LINK' ? 'Yağ Filtresi' : null,
          'match_method': action == 'LINK' ? 'ALIAS' : null,
          'candidates': [
            {'part_id': 42, 'name': 'Yağ Filtresi', 'brand': 'Bosch', 'score': 0.6},
          ],
          'warnings': warnings,
          'problems': action == null ? ['Ürün eşleşmedi'] : <String>[],
        },
      ],
    };

class _FakeRepo extends PurchaseInvoiceRepository {
  _FakeRepo(this.invoice);

  PurchaseInvoice invoice;
  Map<String, dynamic>? saved;
  Map<String, Object?>? approved;

  @override
  Future<PurchaseInvoice> get(int id) async => invoice;

  @override
  Future<PurchaseInvoice> update(int id, Map<String, dynamic> body) async {
    saved = body;
    return invoice = PurchaseInvoice.fromJson(_json());
  }

  @override
  Future<String> approve(
    int id, {
    required bool confirmWarnings,
    required bool registerDebt,
    required bool costIncludesVat,
    DateTime? dueDate,
  }) async {
    approved = {'warnings': confirmWarnings, 'debt': registerDebt, 'vat': costIncludesVat};
    return 'Fatura işlendi';
  }
}

class _FakeSuppliers extends SupplierNotifier {
  @override
  Future<List<Supplier>> build() async => [Supplier(id: '3', name: 'Başbuğ')];
}

Future<void> _pump(WidgetTester tester, _FakeRepo repo) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      purchaseInvoiceRepositoryProvider.overrideWithValue(repo),
      supplierProvider.overrideWith(_FakeSuppliers.new),
    ],
    child: const MaterialApp(home: PurchaseInvoiceDetailPage(invoiceId: 7)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('Türkçe sayı ve kademeli iskonto girişi', () {
    expect(parseTrNumber('1.234,56'), 1234.56);
    expect(parseTrNumber('12.5'), 12.5);
    expect(parseTrNumber('-3'), isNull);
    expect(parseTrNumber('NaN'), isNull);
    expect(parseDiscounts('%10 + %5'), [10, 5]);
    expect(parseDiscounts(''), isEmpty);
    expect(parseDiscounts('120'), isNull);
    expect(
      previewNetUnitCost(unitPrice: 1200, discounts: [10, 5], packMultiplier: 12),
      closeTo(85.5, 0.0001),
    );
  });

  test('satır düzenlemesi sunucu gövdesine çevrilir, geçersiz giriş reddedilir', () {
    final line = InvoiceLineEditor(PurchaseInvoice.fromJson(_json()).items.single);
    addTearDown(line.dispose);
    line.pack.text = '24';
    line.discount.text = '10+2,5';
    final patch = line.toPatch();
    expect(patch['pack_multiplier'], 24);
    expect(patch['discount_rates'], '10+2.5');
    expect((patch['action'], patch['spare_part_id']), ('LINK', 42));
    line.pack.text = '0';
    expect(line.toPatch, throwsFormatException);
  });

  test('mükerrer ve eksi stok yanıtları tanınır', () {
    final dup = DuplicateInvoiceException.tryParse({
      'detail': {'code': 'DUPLICATE_INVOICE', 'message': 'Mükerrer', 'existing_id': 5},
    });
    expect(dup?.existingId, 5);
    expect(DuplicateInvoiceException.tryParse({'detail': 'başka'}), isNull);
    final neg = NegativeStockException.tryParse({
      'detail': {
        'code': 'NEGATIVE_STOCK',
        'message': 'm',
        'conflicts': [
          {'reason': 'Balata: stokta 3'},
        ],
      },
    });
    expect(neg?.parts, ['Balata: stokta 3']);
  });

  testWidgets('onay: uyarı teyit edilmeden gönderilmez, cari borç varsayılan kapalı', (tester) async {
    final repo = _FakeRepo(PurchaseInvoice.fromJson(_json(warnings: [
      {'code': 'LINE_MISMATCH', 'message': 'Tutarsız satır'},
    ])));
    await _pump(tester, repo);
    expect(find.text('Tutarsız satır'), findsOneWidget);
    await tester.tap(find.text('Onayla ve Stoğa İşle'));
    await tester.pumpAndSettle();
    final confirm = find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.text('1 uyarıyı kontrol ettim'));
    await tester.pump();
    await tester.tap(confirm);
    await tester.pump(const Duration(milliseconds: 500));
    expect(repo.approved, {'warnings': true, 'debt': false, 'vat': true});
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('eşleşmeyen satır: adaydan seçim kaydedilir', (tester) async {
    final repo = _FakeRepo(PurchaseInvoice.fromJson(_json(action: null)));
    await _pump(tester, repo);
    expect(find.text('Ürün eşleşmedi'), findsOneWidget);
    await tester.tap(find.text('Yağ Filtresi • Bosch'));
    await tester.pump();
    await tester.tap(find.text('Kaydet ve Kontrol Et'));
    await tester.pumpAndSettle();
    final item = (repo.saved!['items'] as List).single as Map;
    expect((item['action'], item['spare_part_id']), ('LINK', 42));
    expect(find.text('Ürün eşleşmedi'), findsNothing);
  });
}
