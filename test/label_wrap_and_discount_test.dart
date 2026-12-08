import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/services/label_layout.dart';
import 'package:on_par/core/services/printer_service.dart';
import 'package:on_par/core/utils/erp_discount.dart';

const _longVehicles =
    'Renault Clio 4, Megane 4, Kangoo 3, Captur, Dacia Duster 1.5 dCi';

void main() {
  group('wrapText', () {
    test('kelimeleri bölmeden sarar ve satır sınırına uyar', () {
      final lines = wrapText('Arac: $_longVehicles', 37, maxLines: 3);
      expect(lines.length, inInclusiveRange(2, 3));
      for (final l in lines) {
        expect(l.length, lessThanOrEqualTo(37));
      }
      // Hiçbir kelime ortadan bölünmez
      expect(lines.join(' '), 'Arac: $_longVehicles');
    });

    test('taşan metin son satırda ... ile biter', () {
      final lines = wrapText(List.filled(30, 'Kelime').join(' '), 20, maxLines: 2);
      expect(lines.length, 2);
      expect(lines.last.endsWith('...'), isTrue);
      expect(lines.last.length, lessThanOrEqualTo(20));
    });

    test('satırdan uzun tek kelime parçalanır', () {
      final lines = wrapText('ABCDEFGHIJKLMNOPQRSTUVWXYZ', 10, maxLines: 3);
      expect(lines, ['ABCDEFGHIJ', 'KLMNOPQRST', 'UVWXYZ']);
    });
  });

  group('100x70 büyük etiket', () {
    test('Araç listesi kesilmeden çok satıra sarılır, X=32, barkod etikete sığar', () {
      final layout = buildLargeLabelLayout(
        partName: 'On Fren Balatasi Takimi Seramik Yuksek Performans Sessiz Seri Pro Max',
        brand: 'BOSCH',
        vehicles: '$_longVehicles, Nissan Qashqai 1.5 dCi, Mercedes Citan 1.5 CDI, Renault Fluence',
        oem: '410608481R',
        barcodeData: 'ONPAR-12345',
        location: 'A-12',
        priceText: '1250.00 TL',
        dateText: '08.12.2026',
      );
      final arac = layout.lines.where((l) => l.y >= 112).map((l) => l.text).toList();
      final aracIdx = arac.indexWhere((t) => t.startsWith('Arac:'));
      expect(aracIdx, isNot(-1));
      final urunLines = layout.lines.where((l) => l.text.startsWith('Urun:')).length;
      expect(urunLines, 1);
      for (final l in layout.lines.where((l) => l.y >= 112)) {
        expect(l.x, 32);
        expect(l.x + l.text.length * l.font.charWidth, lessThanOrEqualTo(800));
      }
      // Satırlar çakışmaz
      final ys = layout.lines.where((l) => l.y >= 112).map((l) => l.y).toList();
      for (var i = 1; i < ys.length; i++) {
        expect(ys[i] - ys[i - 1], greaterThanOrEqualTo(20));
      }
      final c = layout.code;
      expect(c.y, greaterThan(ys.last + 20));
      expect(c.y + c.height + 30, lessThanOrEqualTo(560));
    });

    test('ham TSPL saf ASCII ve tüm araç metnini içerir', () {
      final tspl = PrinterService.buildLargeLabelTspl(
        partName: 'Ön Fren Balatası',
        oemCode: '410608481R',
        barcodeData: 'ONPAR-1',
        quantity: 2,
        brand: 'Bosch',
        model: _longVehicles,
        location: 'Ş-02',
        sellPrice: 1250,
      );
      expect(() => ascii.encode(tspl), returnsNormally);
      expect(tspl, contains('SIZE 100 mm, 70 mm'));
      final aracText = RegExp(r'TEXT 32,\d+,"2",0,1,1,"([^"]*)"')
          .allMatches(tspl)
          .map((m) => m.group(1)!)
          .toList();
      final joined = aracText.join(' ');
      expect(joined, contains('Renault Clio 4, Megane 4, Kangoo 3, Captur, Dacia Duster 1.5 dCi'));
      expect(tspl, contains('PRINT 2,1'));
      expect(tspl, contains('BARCODE 32,'));
    });
  });

  group('60x40 küçük etiket', () {
    test('QR sağ üstte, Araç QR altından tam genişlikte 2-3 satır akar', () {
      final layout = buildSmallLabelLayout(
        partName: 'Ust Motor Takozu Sag',
        brand: 'Renault',
        vehicles: _longVehicles,
        oem: '8200352861',
        qrData: 'ONPAR-12345',
        location: 'B-3',
      );
      final c = layout.code;
      expect(c.isQr, isTrue);
      expect(c.x + c.qrSize, lessThanOrEqualTo(480 - 16));
      final arac = layout.lines.where((l) => l.text.startsWith('Arac:')).toList();
      expect(arac.length, 1);
      final aracY = arac.first.y;
      expect(aracY, greaterThanOrEqualTo(c.y + c.qrSize));
      final aracLines = layout.lines.where((l) => l.y >= aracY).toList();
      expect(aracLines.length, inInclusiveRange(2, 3));
      for (final l in aracLines) {
        expect(l.x, 16);
        expect(l.x + l.text.length * l.font.charWidth, lessThanOrEqualTo(480 - 16));
        expect(l.y + l.height, lessThanOrEqualTo(320));
      }
      // Sol sütun metinleri QR ile çakışmaz
      for (final l in layout.lines.where((l) => l.y < c.y + c.qrSize && l.y > 30)) {
        expect(l.x + l.text.length * l.font.charWidth, lessThanOrEqualTo(c.x));
      }
      expect(aracLines.map((l) => l.text).join(' '), 'Arac: $_longVehicles');
    });

    test('TSPL konum ve QR komutunu korur', () {
      final tspl = PrinterService.buildSmallLabelTspl(
        partName: 'Yağ Filtresi',
        oemCode: 'W712/95',
        qrData: '8690001234567',
        quantity: 1,
        brand: 'Mann',
        model: _longVehicles,
        location: 'Ş-02',
      );
      expect(() => ascii.encode(tspl), returnsNormally);
      expect(tspl, contains('*S-02*'));
      expect(tspl, contains('QRCODE '));
      final texts = RegExp(r'TEXT 16,\d+,"2",0,1,1,"([^"]*)"')
          .allMatches(tspl)
          .map((m) => m.group(1)!)
          .join(' ');
      expect(texts, contains('Arac: $_longVehicles'));
    });
  });

  group('İskonto hesapları (kuruş hassasiyeti)', () {
    test('3 mod genel indirim', () {
      expect(computeDiscount(1000, DiscountMode.percent, 12.5), 125.0);
      expect(computeDiscount(1000, DiscountMode.amount, 99.99), 99.99);
      expect(computeDiscount(1000, DiscountMode.finalTotal, 950), 50.0);
      // Yukarı yuvarlama = ek ücret (negatif indirim)
      expect(computeDiscount(1000, DiscountMode.finalTotal, 1010), -10.0);
      expect(() => computeDiscount(100, DiscountMode.percent, 120), throwsArgumentError);
      expect(() => computeDiscount(100, DiscountMode.amount, 120), throwsArgumentError);
    });

    test('satır toplamı ve float hatası yok', () {
      final lt = computeLineTotal(0.1, 3, DiscountMode.amount, 0.05);
      expect(lt.gross, 0.3);
      expect(lt.net, 0.25);
      final p = computeLineTotal(333.33, 3, DiscountMode.percent, 10);
      expect(p.gross, 999.99);
      expect(p.discount, 100.0);
      expect(p.net, 899.99);
    });

    test('orantılı dağıtım kuruşu kaybetmez', () {
      final parts = allocateProportionally([100, 200, 300], 100);
      expect(parts.fold<int>(0, (a, b) => a + toCents(b)), 10000);
      expect(parts, [16.67, 33.33, 50.0]);
    });

    test('karma / kısmi ödeme bölme', () {
      final r = splitPayment(1000, const [
        PaymentPart('Nakit', 400),
        PaymentPart('Kredi Kartı', 350.5),
        PaymentPart('Açık Hesap', 249.5),
      ]);
      expect(r.paid, 750.5);
      expect(r.remainder, 249.5);
      expect(r.parts.length, 2);
      expect(() => splitPayment(100, const [PaymentPart('Nakit', 100.01)]), throwsArgumentError);
    });

    test('zarar kontrolü ve indirim yüzdesi', () {
      expect(isBelowCost(99.99, 100), isTrue);
      expect(isBelowCost(100, 100), isFalse);
      expect(isBelowCost(10, 0), isFalse);
      expect(discountPercent(200, 150), 25.0);
    });

    test('WhatsApp telefon normalizasyonu', () {
      expect(normalizeWhatsAppPhone('0532 123 45 67'), '905321234567');
      expect(normalizeWhatsAppPhone('5321234567'), '905321234567');
      expect(normalizeWhatsAppPhone('+90 532 123 45 67'), '905321234567');
      expect(normalizeWhatsAppPhone(''), isNull);
    });
  });
}
