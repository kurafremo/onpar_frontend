import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/utils/snackbar_utils.dart';
import 'package:on_par/core/utils/turkish_text.dart';
import 'package:on_par/core/widgets/erp_date_picker.dart';
import 'package:on_par/features/spare_parts/repositories/spare_part_repository.dart';

/// Canlı Windows testlerinde bulunan hataların regresyon testleri:
/// kayıtsız barkod 404, takılı kalan bildirim, Türkçe marka/model, Türkçe tarih seçici.
void main() {
  group('Barkod sorgusu (404 = Kayıtsız Ürün, hata değil)', () {
    test('404 ve 2xx kabul edilir, 500 hata sayılır', () {
      expect(SparePartRepository.isBarcodeLookupStatusAccepted(404), isTrue);
      expect(SparePartRepository.isBarcodeLookupStatusAccepted(200), isTrue);
      expect(SparePartRepository.isBarcodeLookupStatusAccepted(500), isFalse);
      expect(SparePartRepository.isBarcodeLookupStatusAccepted(null), isFalse);
    });

    test('404 yanıtı null (kayıtsız) döner', () {
      expect(
        SparePartRepository.parseBarcodeLookupResponse(404, {
          'detail': 'Yedek parca bulunamadi.',
        }),
        isNull,
      );
      expect(SparePartRepository.parseBarcodeLookupResponse(200, ''), isNull);
    });

    test('200 yanıtı parçaya çözülür', () {
      final part = SparePartRepository.parseBarcodeLookupResponse(200, {
        'id': 7,
        'name': 'Yağ Filtresi',
        'barcode': '8680000000017',
        'stock_quantity': 3,
        'sell_price': 300.0,
        'buy_price': 150.0,
      });
      expect(part, isNotNull);
      expect(part!.name, 'Yağ Filtresi');
    });
  });

  group('Türkçe araç marka/model', () {
    test('renault master ııı -> Renault Master III', () {
      expect(
        TurkishText.vehicleTitle('renault master ııı'),
        'Renault Master III',
      );
    });
    test('Türkçe büyük/küçük harf kuralları', () {
      expect(TurkishText.upper('istanbul ılık'), 'İSTANBUL ILIK');
      expect(TurkishText.lower('İSTANBUL ILIK'), 'istanbul ılık');
      expect(
        TurkishText.vehicleTitle('fiat egea 1.3 multijet'),
        'Fiat Egea 1.3 Multijet',
      );
      expect(TurkishText.vehicleTitle('BMW 320i'), 'BMW 320i');
    });
  });

  group('Türkçe tarih seçici', () {
    test('göreli etiketler', () {
      final now = DateTime(2026, 12, 7, 10);
      expect(
        ErpDatePicker.relativeLabel(DateTime(2026, 12, 7), now: now),
        'Bugün',
      );
      expect(
        ErpDatePicker.relativeLabel(DateTime(2026, 12, 6), now: now),
        'Dün',
      );
      expect(
        ErpDatePicker.relativeLabel(DateTime(2026, 12, 8), now: now),
        'Yarın',
      );
      expect(
        ErpDatePicker.formatLongWithWeekday(DateTime(2026, 12, 7)),
        '7 Aralık 2026 Pazartesi',
      );
    });

    testWidgets('takvim Türkçe açılır ve seçilen günü döndürür', (
      tester,
    ) async {
      DateTime? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  picked = await ErpDatePicker.pickDate(
                    context,
                    initialDate: DateTime(2026, 12, 7),
                    firstDate: DateTime(2026, 1, 1),
                    lastDate: DateTime(2026, 12, 31),
                  );
                },
                child: const Text('aç'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();
      expect(find.text('Aralık 2026'), findsOneWidget);
      expect(find.text('Pzt'), findsOneWidget);
      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tamam'));
      await tester.pumpAndSettle();
      expect(picked, DateTime(2026, 12, 15));
    });
  });

  testWidgets(
    'Bildirim eylem düğmesi olsa da 4 sn sonra kendiliğinden kapanır',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => AppSnackBar.showSuccess(
                  context,
                  'Kaydedildi',
                  actionLabel: 'Geri Al',
                  onAction: () {},
                ),
                child: const Text('göster'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('göster'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Kaydedildi'), findsOneWidget);
      expect(AppSnackBar.isShowing, isTrue);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Kaydedildi'), findsNothing);
      expect(AppSnackBar.isShowing, isFalse);
    },
  );
}
