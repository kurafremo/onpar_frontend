import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/services/hardware_barcode_service.dart';
import 'package:on_par/core/services/printer_service.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

KeyDownEvent _charKeyDown(String ch, int index) {
  return KeyDownEvent(
    physicalKey: PhysicalKeyboardKey(0x00070004 + (index % 20)),
    logicalKey: LogicalKeyboardKey(0x00000061 + (index % 20)),
    character: ch,
    timeStamp: Duration(milliseconds: index * 15),
  );
}

KeyDownEvent _enterKeyDown() {
  return const KeyDownEvent(
    physicalKey: PhysicalKeyboardKey.enter,
    logicalKey: LogicalKeyboardKey.enter,
    timeStamp: Duration(milliseconds: 250),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'HardwareBarcodeService uses zero-filter 400ms HID capture, supports 3-char & numpad keys, and resets stale buffer after timeout',
      () async {
    final service = HardwareBarcodeService();
    expect(HardwareBarcodeService.defaultScannerInterKeyMs, equals(400));
    expect(HardwareBarcodeService.minBarcodeLength, equals(3));

    service.setInterKeyThresholdMs(120);

    final scanned = <String>[];
    final diagnostics = <BarcodeScanDiagnostic>[];
    final sub = service.onBarcodeScanned.listen(scanned.add);
    final diagSub = service.onScanDiagnostic.listen(diagnostics.add);
    addTearDown(() async {
      service.setInterKeyThresholdMs(
        HardwareBarcodeService.defaultScannerInterKeyMs,
      );
      await sub.cancel();
      await diagSub.cancel();
    });

    // 1. Zaman aşımından (>120ms) yavaş tekil tuş basımları tamponu sıfırlamalı ve barkod tetiklememeli
    for (var i = 0; i < 'BOSCH123'.length; i++) {
      service.debugHandleKeyEvent(_charKeyDown('BOSCH123'[i], i));
      await Future<void>.delayed(const Duration(milliseconds: 145));
    }
    final staleEnterConsumed = service.debugHandleKeyEvent(_enterKeyDown());
    expect(staleEnterConsumed, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(scanned, isEmpty);

    // 2. Varsayılan 400ms zaman aşımı içinde gelen 2D QR kodu (yapay hız/jitter filtresi olmadan) YAKALANMALI!
    service.setInterKeyThresholdMs(400);
    const wirelessQrPayload = 'https://onpar.com/p/0986-494-660';
    for (var i = 0; i < wirelessQrPayload.length; i++) {
      final res =
          service.debugHandleKeyEvent(_charKeyDown(wirelessQrPayload[i], i));
      expect(res, isFalse);
      if (i == 5) {
        await Future<void>.delayed(const Duration(milliseconds: 180));
      } else if (i < 4) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    }
    final scannerEnterConsumed = service.debugHandleKeyEvent(_enterKeyDown());
    expect(scannerEnterConsumed, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(scanned, equals(['0986-494-660']));
    expect(diagnostics, hasLength(1));
    expect(diagnostics.first.is2D, isTrue);
    expect(diagnostics.first.rawPayload, equals(wirelessQrPayload));
    expect(diagnostics.first.cleanCode, equals('0986-494-660'));

    // 3. 3 karakterli kısa barkod + Numpad null-character fallback: YAKALANMALI!
    const numpadEvents = [
      KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.numpad1,
        logicalKey: LogicalKeyboardKey.numpad1,
        character: null,
        timeStamp: Duration(milliseconds: 300),
      ),
      KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.numpad2,
        logicalKey: LogicalKeyboardKey.numpad2,
        character: null,
        timeStamp: Duration(milliseconds: 310),
      ),
      KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.numpad3,
        logicalKey: LogicalKeyboardKey.numpad3,
        character: null,
        timeStamp: Duration(milliseconds: 320),
      ),
    ];
    for (final ev in numpadEvents) {
      service.debugHandleKeyEvent(ev);
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    expect(service.debugHandleKeyEvent(_enterKeyDown()), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(scanned.last, equals('123'));
  });

  test(
      'HardwareBarcodeService normalizes 1D, 2D QR URLs, GS1 DataMatrix, and Turkish-Q keyboard mangling',
      () {
    expect(
      HardwareBarcodeService.normalizeScannedBarcode('  8690009876543 \r\n '),
      equals('8690009876543'),
    );
    expect(
      HardwareBarcodeService.normalizeScannedBarcode(
        'https://b2b.bosch.com/parts/0986494660?ref=qr',
      ),
      equals('0986494660'),
    );
    expect(
      HardwareBarcodeService.normalizeScannedBarcode(
        'httpsŞ..b2bçboschçcom.qr.04E*115*561H',
      ),
      equals('04E-115-561H'),
    );
    expect(
      HardwareBarcodeService.normalizeScannedBarcode(
        '(01)04006381333931(10)LOT99',
      ),
      equals('4006381333931'),
    );
    expect(
      HardwareBarcodeService.normalizeScannedBarcode(
        'OEM: 7700-110-716 | PARTI: 2026',
      ),
      equals('7700-110-716'),
    );
  });

  test(
      'DualPrinterSettings detects PalmX DXP-400 & persists custom mm sizes and 1D/2D symbologies',
      () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        availableSystemPrintersProvider.overrideWith((ref) async => const []),
      ],
    );
    addTearDown(container.dispose);

    for (final name in const [
      'PalmX DXP-400',
      'DXP-400 Thermal',
      '4BARCODE 4B-2074C',
      'Xprinter XP-420B',
      'Argox OS-214',
      'Zebra ZD220',
    ]) {
      expect(
        PrinterService.isThermalPrinterName(name),
        isTrue,
        reason: '$name termal yazıcı olarak algılanmalı',
      );
    }
    expect(PrinterService.isThermalPrinterName('HP LaserJet Pro M404dn'), isFalse);

    final detected = PrinterService.detectThermalPrinter(const [
      Printer(url: 'USB_GENERIC', name: 'Generic Label Printer', isAvailable: true),
      Printer(url: 'USB_PALMX', name: 'PalmX DXP-400', isAvailable: true),
    ]);
    expect(detected?.name, equals('PalmX DXP-400'));

    final notifier = container.read(dualPrinterSettingsProvider.notifier);
    await notifier.setThermalPrinter(
      const Printer(url: 'USB001_PALMX', name: 'PalmX DXP-400'),
    );
    await notifier.setA4Printer(
      const Printer(url: 'WSD_HP_LASERJET', name: 'HP LaserJet Pro M404dn'),
    );
    await notifier.setCustomDimensions(widthMm: 140, heightMm: 35);
    await notifier.setLabelSymbology(LabelSymbology.qr2D);
    await notifier.setThermalConnection(
      shareName: 'PalmX',
      ip: '192.168.1.150',
      port: 9101,
    );

    final state = container.read(dualPrinterSettingsProvider);
    expect(PrinterService.windowsSharedPrinterName, equals('PalmX'));
    expect(state.thermalPrinterName, equals('PalmX DXP-400'));
    expect(state.thermalShareName, equals('PalmX'));
    expect(state.thermalPrinterIp, equals('192.168.1.150'));
    expect(state.thermalPrinterPort, equals(9101));
    expect(state.a4PrinterName, equals('HP LaserJet Pro M404dn'));
    expect(state.labelSize, equals(ThermalLabelSize.custom));
    // PalmX DXP-400 üst sınırı 118 mm olarak sınırlandırılmalı
    expect(state.activeLabelSpec.widthMm, equals(118));
    expect(state.activeLabelSpec.heightMm, equals(35));
    expect(state.activeLabelSpec.symbology, equals(LabelSymbology.qr2D));
  });

  test(
      'PrinterService builds proven raw TSPL commands for 60x40 QR, 100x70 Code128, and custom sizes',
      () {
    final smallTspl = PrinterService.buildTsplBySpec(
      spec: const ThermalLabelSpec(
        widthMm: 60,
        heightMm: 40,
        symbology: LabelSymbology.qr2D,
      ),
      partName: 'Bosch Ön Fren Balatası',
      oemCode: '0986494660',
      barcodeData: '8690001234567',
      quantity: 2,
      brand: 'Bosch',
      compatibleVehicles: 'Renault Megane 4',
      location: 'A-12',
    );
    expect(smallTspl, contains('SIZE 60 mm, 40 mm'));
    expect(smallTspl, contains('GAP 2 mm, 0 mm'));
    expect(smallTspl, contains('TEXT 20,14,"3",0,1,1,"ON-PAR"'));
    expect(smallTspl, contains('Urun: Bosch On Fren Bala'));
    expect(smallTspl, contains('Mrk: Bosch'));
    expect(smallTspl, contains('*A-12*'));
    expect(smallTspl, contains('OEM: 0986494660'));
    expect(smallTspl, contains('QRCODE 300,55,L,4,A,0,"8690001234567"'));
    expect(smallTspl, contains('PRINT 2,1'));
    expect(smallTspl, isNot(contains('Ö')));
    expect(smallTspl, isNot(contains('ı')));

    final largeTspl = PrinterService.buildTsplBySpec(
      spec: const ThermalLabelSpec(
        widthMm: 100,
        heightMm: 70,
        symbology: LabelSymbology.linear1D,
      ),
      partName: 'Valeo Debriyaj Seti',
      oemCode: '826303',
      barcodeData: '3276428263038',
      quantity: 3,
      brand: 'Valeo',
      compatibleVehicles: 'Fiat Egea 1.3',
      location: 'B-04',
    );
    expect(largeTspl, contains('SIZE 100 mm, 70 mm'));
    expect(largeTspl, contains('TEXT 120,42,"3",0,2,2,"ON-PAR OTOMOTIV"'));
    expect(largeTspl, contains('** B-04 **'));

    final generatedCode = PrinterService.generateOnParBarcode(partId: '42');
    expect(generatedCode, matches(RegExp(r'^ONPAR-\d{6}$')));
    expect(largeTspl, contains('BARCODE 120,'));
    expect(largeTspl, contains('"128",100,1,0,2,2,"3276428263038"'));
    expect(largeTspl, contains('PRINT 3,1'));

    final compactTspl = PrinterService.buildTsplBySpec(
      spec: const ThermalLabelSpec(
        widthMm: 40,
        heightMm: 20,
        symbology: LabelSymbology.linear1D,
      ),
      partName: 'Yağ Filtresi',
      oemCode: 'W712/95',
      barcodeData: '4011558017200',
      quantity: 1,
    );
    expect(compactTspl, contains('SIZE 40 mm, 20 mm'));
    expect(compactTspl, contains('BARCODE '));
    expect(compactTspl, contains('PRINT 1,1'));

    // Unicode sembolleri (₺, •, –, ×, akıllı tırnak vb.) saf ASCII'ye temizlenmeli, ascii.encode hata vermemeli
    final unicodeTspl = PrinterService.buildSmallLabelTspl(
      partName: 'Ön Disk • 280×22 mm – “Pro”',
      oemCode: '0986-479-123',
      qrData: '8690001234567',
      quantity: 1,
      brand: 'Brembo™',
      model: 'Golf 7 • 1.6 TDI',
      location: 'Ş-02',
      sellPrice: 2450.50,
    );
    expect(() => ascii.encode(unicodeTspl), returnsNormally);
    expect(unicodeTspl, contains('On Disk - 280x22'));
    expect(unicodeTspl, contains('*S-02*'));
  });

  test(
      'hardwareBarcodeServiceProvider stays listening across barcodeScannerSettingsProvider updates',
      () async {
    SharedPreferences.setMockInitialValues({'pref_scanner_inter_key_ms': 200});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final service = container.read(hardwareBarcodeServiceProvider);
    expect(service.isListening, isTrue);

    // Ayarlar asenkron yüklenip güncellendiğinde dinleyici ASLA durmamalı!
    container.read(barcodeScannerSettingsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await container
        .read(barcodeScannerSettingsProvider.notifier)
        .setInterKeyThresholdMs(180);

    expect(service.isListening, isTrue);
    expect(service.interKeyThresholdMs, equals(180));
  });

  test(
      'PrinterService generates valid 203 DPI PDF bytes for 40x20, 58x40, 80x50, 100x70, and custom specs in 1D & 2D',
      () async {
    expect(PrinterService.isValidEan13('4006381333931'), isTrue);
    expect(PrinterService.isValidEan13('4006381333932'), isFalse);

    final specs = <ThermalLabelSpec>[
      const ThermalLabelSpec(
        widthMm: 40,
        heightMm: 20,
        symbology: LabelSymbology.linear1D,
      ),
      const ThermalLabelSpec(
        widthMm: 40,
        heightMm: 20,
        symbology: LabelSymbology.qr2D,
      ),
      const ThermalLabelSpec(
        widthMm: 58,
        heightMm: 40,
        symbology: LabelSymbology.linear1D,
      ),
      const ThermalLabelSpec(
        widthMm: 80,
        heightMm: 50,
        symbology: LabelSymbology.qr2D,
      ),
      const ThermalLabelSpec(
        widthMm: 100,
        heightMm: 70,
        symbology: LabelSymbology.linear1D,
      ),
      const ThermalLabelSpec(
        widthMm: 75,
        heightMm: 35,
        symbology: LabelSymbology.linear1D,
      ),
    ];

    for (final spec in specs) {
      final bytes = await PrinterService.generateThermalLabelPdf(
        spec: spec,
        partName: 'Bosch Ön Fren Balatası Takımı',
        oemCode: '0986494660',
        barcodeData: '4006381333931',
        brand: 'Bosch',
        compatibleVehicles: 'Renault Megane 4, Clio 5',
        location: 'A-12-04',
        sellPrice: 1450.00,
        showPrice: true,
        quantity: 1,
      );
      expect(bytes.length, greaterThan(500));
      final header = ascii.decode(bytes.sublist(0, 5), allowInvalid: true);
      expect(header, equals('%PDF-'));
    }
  });
}
