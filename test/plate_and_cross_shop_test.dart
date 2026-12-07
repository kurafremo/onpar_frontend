import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/services/printer_service.dart';
import 'package:on_par/core/utils/plate_utils.dart';
import 'package:on_par/features/spare_parts/models/spare_part_model.dart';
import 'package:on_par/features/spare_parts/providers/label_queue_provider.dart';
import 'package:on_par/features/toros/models/cross_shop_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlateUtils', () {
    test('normalize: boşluk/küçük harf/Türkçe i -> 34ABC123', () {
      expect(PlateUtils.normalize(' 34 abc 123 '), '34ABC123');
      expect(PlateUtils.normalize('06-ıst-42'), '06IST42');
      expect(PlateUtils.normalize('06 iz 9'), '06IZ9');
      expect(PlateUtils.normalize(null), '');
    });

    test('display: 34ABC123 -> 34 ABC 123', () {
      expect(PlateUtils.display('34ABC123'), '34 ABC 123');
      expect(PlateUtils.display('06a1234'), '06 A 1234');
      expect(PlateUtils.display('XYZ'), 'XYZ');
    });

    test('isValidTurkishPlate: il kodu 01-81', () {
      expect(PlateUtils.isValidTurkishPlate('34 ABC 123'), isTrue);
      expect(PlateUtils.isValidTurkishPlate('99 ABC 123'), isFalse);
      expect(PlateUtils.isValidTurkishPlate('ABC'), isFalse);
    });

    test('PlateTextInputFormatter büyük harf + boşluk ekler', () {
      const f = PlateTextInputFormatter();
      final out = f.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '34abc123'),
      );
      expect(out.text, '34 ABC 123');
      expect(out.selection.baseOffset, out.text.length);
    });
  });

  group('Çapraz dükkân modelleri', () {
    test('PlateSuggestion.fromJson aktif iş emri rozeti', () {
      final s = PlateSuggestion.fromJson({
        'plate': '34ABC123',
        'display_plate': '34 ABC 123',
        'source': 'TOROS_VEHICLE',
        'vehicle_info': 'Fiat Egea',
        'sale_count': 2,
        'has_active_work_order': true,
        'active_work_order_id': 7,
        'active_work_order_number': 'TRS-0007',
      });
      expect(s.isTorosVehicle, isTrue);
      expect(s.hasActiveWorkOrder, isTrue);
      expect(s.activeWorkOrderId, 7);
      expect(s.saleCount, 2);
    });

    test('PartTransferLine.toJson null alanları göndermez', () {
      expect(
        const PartTransferLine(sparePartId: 5, quantity: 2).toJson(),
        {'spare_part_id': 5, 'quantity': 2},
      );
      expect(
        const PartTransferLine(sparePartId: 5, quantity: 1, unitPrice: 700, description: 'Balata')
            .toJson(),
        {'spare_part_id': 5, 'quantity': 1, 'unit_price': 700.0, 'description': 'Balata'},
      );
    });

    test('ActiveByPlateResult boş liste ile güvenli', () {
      final r = ActiveByPlateResult.fromJson({
        'plate': '35ZZ1',
        'vehicle_registered': false,
        'has_active_work_order': false,
      });
      expect(r.primaryOrder, isNull);
      expect(r.displayPlate, '35ZZ1');
    });
  });

  group('Termal bağlantı modu', () {
    test('fromStorage bilinmeyen değerde Otomatik', () {
      expect(ThermalConnectionMode.fromStorage('usb'), ThermalConnectionMode.usbOnly);
      expect(ThermalConnectionMode.fromStorage('ethernet'), ThermalConnectionMode.ethernetOnly);
      expect(ThermalConnectionMode.fromStorage(null), ThermalConnectionMode.auto);
      expect(ThermalConnectionMode.fromStorage('xx'), ThermalConnectionMode.auto);
    });

    test('setConnectionMode kalıcı kaydedilir ve servis modu güncellenir', () async {
      SharedPreferences.setMockInitialValues({'pref_default_thermal_printer_name': 'PalmX'});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(dualPrinterSettingsProvider);
      await container
          .read(dualPrinterSettingsProvider.notifier)
          .setConnectionMode(ThermalConnectionMode.ethernetOnly);
      expect(
        container.read(dualPrinterSettingsProvider).connectionMode,
        ThermalConnectionMode.ethernetOnly,
      );
      expect(PrinterService.activeConnectionMode, ThermalConnectionMode.ethernetOnly);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pref_thermal_connection_mode'), 'ethernet');
      PrinterService.activeConnectionMode = ThermalConnectionMode.auto;
    });

    test('Sadece Ethernet modu yerel 9100 sunucusuna ham TSPL gönderir ve raporlar', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final received = <int>[];
      server.listen((client) => client.listen(received.addAll));

      final ok = await PrinterService.printRawTsplBySpec(
        spec: const ThermalLabelSpec(widthMm: 60, heightMm: 40, symbology: LabelSymbology.qr2D),
        partName: 'Yağ Filtresi Şanzıman',
        oemCode: 'OEM-1',
        barcodeData: '8680000000017',
        quantity: 1,
        printerIpOverride: '127.0.0.1',
        printerPortOverride: server.port,
        connectionMode: ThermalConnectionMode.ethernetOnly,
      );
      expect(ok, isTrue);
      final report = PrinterService.lastPrintReport!;
      expect(report.transportUsed, contains('Ethernet'));
      expect(report.target, '127.0.0.1:${server.port}');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(received, isNotEmpty);
      expect(received.every((b) => b < 128), isTrue, reason: 'TSPL saf ASCII olmalı');
    });

    test('Ağ taraması tercih edilen IP\'yi bulur', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((c) => c.destroy());
      final found = await PrinterService.scanNetworkForThermalPrinters(
        port: server.port,
        preferredIp: '127.0.0.1',
        perHostTimeout: const Duration(milliseconds: 200),
      );
      expect(found.first, '127.0.0.1');
    });
  });

  group('Toplu etiket kuyruğu', () {
    test('aynı parça tekrar eklenince adet artar', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final n = container.read(labelQueueProvider.notifier);
      final part = SparePart(id: '1', name: 'Filtre', barcode: '868', buyPrice: 1, sellPrice: 2);
      final other = SparePart(id: '2', name: 'Balata', buyPrice: 1, sellPrice: 2);
      expect(n.add(part), 1);
      expect(n.add(part), 2);
      n.add(other, quantity: 3);
      final items = container.read(labelQueueProvider);
      expect(items.length, 2);
      expect(items.first.quantity, 2);
      expect(items.last.quantity, 3);
      n.remove(items.first.key);
      expect(container.read(labelQueueProvider).single.part.name, 'Balata');
    });
  });
}
