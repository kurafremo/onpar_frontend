import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/services/hardware_barcode_service.dart';
import 'package:on_par/features/spare_parts/models/barcode_candidate_model.dart';
import 'package:on_par/features/spare_parts/models/spare_part_model.dart';
import 'package:on_par/features/spare_parts/models/supplier_model.dart';
import 'package:on_par/features/spare_parts/providers/spare_part_provider.dart';
import 'package:on_par/features/spare_parts/providers/supplier_provider.dart';
import 'package:on_par/features/spare_parts/repositories/spare_part_repository.dart';
import 'package:on_par/features/spare_parts/views/add_part_page.dart';
import 'package:on_par/features/spare_parts/views/edit_part_page.dart';
import 'package:on_par/features/spare_parts/views/part_detail_page.dart';

const _ean = '4047024462540';

Map<String, dynamic> _candidate(
  int rank,
  String name, {
  int score = 92,
  List<String> oem = const ['7701208265'],
  String? category = 'Fren',
  List<String> vehicles = const ['Clio 4', 'Duster'],
}) => {
  'rank': rank,
  'confidence_score': score,
  'part_name': name,
  'brand': 'Bosch',
  'manufacturer_code': '0986494621',
  'oem_codes': oem,
  'category': category,
  'compatible_vehicles': vehicles,
  'source_label': 'ornek-parca.com',
  'source_url': 'https://ornek-parca.com/p',
  'match_reason': 'Kod sayfada geçiyor',
};

class _FakeRepo extends SparePartRepository {
  Map<String, dynamic> response = {
    'candidates': [
      _candidate(1, 'Fren Balatası Ön'),
      _candidate(2, 'Fren Diski', score: 74, oem: const [], category: null),
    ],
    'web_searched': true,
  };
  final queries = <(String, bool)>[];
  Completer<void>? gate;
  SparePart? saved;
  Map<String, dynamic>? selection;

  @override
  Future<Map<String, dynamic>> fetchAiSmartBarcode(
    String barcode, {
    String? promptHint,
    bool webSearch = false,
  }) async {
    queries.add((barcode, webSearch));
    final answer = response;
    await gate?.future;
    return answer;
  }

  @override
  Future<SparePart?> getPartByBarcode(
    String barcode, {
    Duration timeout = const Duration(seconds: 3),
  }) async => SparePart(
    id: '7',
    name: 'Mevcut Balata',
    barcode: barcode,
    buyPrice: 10,
    sellPrice: 20,
    stockQuantity: 3,
  );

  @override
  Future<SparePart> addSparePart(
    SparePart part, {
    Map<String, dynamic>? barcodeSelection,
  }) async {
    saved = part;
    selection = barcodeSelection;
    return part.copyWith(id: '99');
  }
}

class _FakeParts extends SparePartsNotifier {
  @override
  Future<List<SparePart>> build() async => [];
}

class _FakeSuppliers extends SupplierNotifier {
  @override
  Future<List<Supplier>> build() async => [];
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

String _text(WidgetTester tester, String label) =>
    tester.widget<TextFormField>(_field(label)).controller!.text;

Finder _fillButton(int rank) => find.descendant(
  of: find.byKey(ValueKey('barcode_candidate_$rank')),
  matching: find.text('Bu Bilgilerle Doldur'),
);

const _barcodeLabel = 'Barkod veya OEM Kodu (Opsiyonel)';

Future<_FakeRepo> _open(WidgetTester tester, {_FakeRepo? repo}) async {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = repo ?? _FakeRepo();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sparePartRepositoryProvider.overrideWithValue(fake),
        sparePartsProvider.overrideWith(_FakeParts.new),
        supplierProvider.overrideWith(_FakeSuppliers.new),
      ],
      child: const MaterialApp(home: AddPartPage()),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

/// USB okuyucu: kodu yazar ve Enter gönderir.
Future<void> _scan(WidgetTester tester, String code) async {
  await tester.enterText(_field(_barcodeLabel), code);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Enter adayları listeler, formu kendiliğinden doldurmaz', (tester) async {
    final repo = await _open(tester);
    await _scan(tester, _ean);
    expect(repo.queries, [(_ean, false)]);
    expect(find.text('1. Aday • %92'), findsOneWidget);
    expect(find.text('2. Aday • %74'), findsOneWidget);
    expect(find.text('Kaynak: ornek-parca.com'), findsNWidgets(2));
    expect(_text(tester, 'Parça Adı *'), '');
    expect(_text(tester, 'Marka'), '');
    expect(_text(tester, 'OEM Kodu'), '');
  });

  testWidgets('Doldur / Sıradaki Aday / Geri Al; fiyat, stok ve raf korunur', (tester) async {
    await _open(tester);
    const manual = {
      'Alış Fiyatı (₺) *': '111,50',
      'Satış Fiyatı (₺) *': '222',
      'Kritik Stok Uyarı Seviyesi': '9',
      'Raf Konumu': 'B-07',
    };
    for (final e in manual.entries) {
      await tester.enterText(_field(e.key), e.value);
    }
    await tester.enterText(_field('Parça Adı *'), 'Elle yazdığım ad');
    void expectManual() {
      for (final e in manual.entries) {
        expect(_text(tester, e.key), e.value);
      }
    }

    await _scan(tester, _ean);
    expect(_text(tester, 'Parça Adı *'), 'Elle yazdığım ad');

    await _tap(tester, _fillButton(1));
    expect(_text(tester, 'Parça Adı *'), 'Fren Balatası Ön');
    expect(_text(tester, 'OEM Kodu'), '7701208265');
    expect(_text(tester, 'Kategori'), 'Fren');
    expect(_text(tester, 'Uyumlu Araçlar'), 'Clio 4, Duster');
    expectManual();

    // 2. adayda OEM/kategori yok: 1. adayın değerleri formda kalmamalı.
    await _tap(tester, find.text('Sıradaki Aday'));
    expect(_text(tester, 'Parça Adı *'), 'Fren Diski');
    expect(_text(tester, 'OEM Kodu'), '');
    expect(_text(tester, 'Kategori'), '');
    expectManual();
    expect(
      tester.widget<OutlinedButton>(
        find.ancestor(of: find.text('Sıradaki Aday'), matching: find.bySubtype<OutlinedButton>()),
      ).onPressed,
      isNull,
    );

    await _tap(tester, find.text('Geri Al'));
    expect(_text(tester, 'Parça Adı *'), 'Fren Balatası Ön');
    expect(_text(tester, 'OEM Kodu'), '7701208265');
    await _tap(tester, find.text('Geri Al'));
    expect(_text(tester, 'Parça Adı *'), 'Elle yazdığım ad');
    expect(_text(tester, 'Marka'), '');
    expectManual();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Doldurulan alan kısa süre vurgulanır', (tester) async {
    await _open(tester);
    await _scan(tester, _ean);
    bool lit(String label) {
      final box = tester.widget<AnimatedContainer>(
        find.ancestor(of: _field(label), matching: find.byType(AnimatedContainer)).first,
      );
      return (box.decoration! as BoxDecoration).boxShadow != null;
    }

    await _tap(tester, _fillButton(1));
    expect(lit('Parça Adı *'), isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(lit('Parça Adı *'), isFalse);
  });

  testWidgets('Mükerrer barkod kartı ve Mevcut ürüne git / Stok ekle', (tester) async {
    final repo = _FakeRepo()
      ..response = {
        'candidates': <dynamic>[],
        'existing_part': {
          'id': 7,
          'name': 'Mevcut Balata',
          'barcode': _ean,
          'stock_quantity': 3,
          'location': 'A-1',
        },
        'warning': 'Bu barkod stokta zaten kayıtlı.',
      };
    await _open(tester, repo: repo);
    await _scan(tester, _ean);
    expect(find.text('Bu barkod zaten kayıtlı'), findsOneWidget);
    expect(find.text('Stok: 3 adet • Raf: A-1'), findsOneWidget);
    expect(find.text('Sıradaki Aday'), findsNothing);

    await _tap(tester, find.text('Mevcut ürüne git'));
    expect(find.byType(PartDetailPage), findsOneWidget);
    Navigator.of(tester.element(find.byType(PartDetailPage))).pop();
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Stok ekle'));
    expect(find.byType(EditPartPage), findsOneWidget);
    Navigator.of(tester.element(find.byType(EditPartPage))).pop();
    await tester.pumpAndSettle();
    expect(HardwareBarcodeService().isGlobalModalSuppressed, isTrue);
  });

  Future<void> fillPricesAndSave(WidgetTester tester) async {
    await tester.enterText(_field('Alış Fiyatı (₺) *'), '100');
    await tester.enterText(_field('Satış Fiyatı (₺) *'), '150');
    await _tap(tester, find.text('Parça Kartını Kaydet'));
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('Kayıtta seçilen aday ve düzeltme bilgisi gönderilir', (tester) async {
    final repo = await _open(tester);
    await _scan(tester, _ean);
    await _tap(tester, _fillButton(2));
    await tester.enterText(_field('Parça Adı *'), 'Ön Fren Diski');
    await fillPricesAndSave(tester);
    expect(repo.saved!.name, 'Ön Fren Diski');
    expect(repo.selection!['selected_rank'], 2);
    expect(repo.selection!['resolved_code'], _ean);
    expect(repo.selection!['was_corrected'], isTrue);
    expect((repo.selection!['candidate'] as Map)['part_name'], 'Fren Diski');
  });

  testWidgets('Aday kullanılmadıysa selected_rank null gider', (tester) async {
    final repo = await _open(tester);
    await _scan(tester, _ean);
    await tester.enterText(_field('Parça Adı *'), 'Başka Ürün');
    await fillPricesAndSave(tester);
    expect(repo.selection!['selected_rank'], isNull);
    expect(repo.selection!['was_corrected'], isFalse);
  });

  testWidgets('Barkod değişince eski adaylar düşer, geç gelen yanıt yok sayılır', (tester) async {
    final repo = await _open(tester);
    await _scan(tester, _ean);
    await tester.enterText(_field(_barcodeLabel), '96385074');
    await tester.pumpAndSettle();
    expect(find.text('1. Aday • %92'), findsNothing);

    repo.gate = Completer<void>();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.enterText(_field(_barcodeLabel), '111');
    repo.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('1. Aday • %92'), findsNothing);
  });

  testWidgets('Yerel sonuçta "Webde de ara" web_search ile sorar', (tester) async {
    final repo = _FakeRepo();
    repo.response = {...repo.response, 'web_searched': false};
    await _open(tester, repo: repo);
    await _scan(tester, _ean);
    await _tap(tester, find.text('Webde de ara'));
    expect(repo.queries, [(_ean, false), (_ean, true)]);
  });

  test('En fazla 5 aday, sıra numarasına göre', () {
    final r = BarcodeResolution.fromJson({
      'candidates': [for (var i = 7; i >= 1; i--) _candidate(i, 'P$i')],
      'barcode_check': {'is_valid': false, 'message': 'Kontrol basamağı tutmuyor'},
    });
    expect(r.candidates.map((c) => c.rank), [1, 2, 3, 4, 5]);
    expect(r.barcodeMessage, 'Kontrol basamağı tutmuyor');
  });

  test('Parça kategorisi kayıt ve düzenlemede korunur', () {
    final p = SparePart.fromJson({'id': 1, 'name': 'X', 'category': 'Fren'});
    expect(p.copyWith(name: 'Y').toJson()['category'], 'Fren');
  });
}
