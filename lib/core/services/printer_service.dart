// lib/core/services/printer_service.dart

import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class PrinterService {
  static const String printerIp = '192.168.1.100'; 
  static const int printerPort = 9100;
  static const String windowsSharedPrinterName = 'PalmX';

  static String clearTurkishChars(String text) {
    if (text.isEmpty) return text;
    return text
        .replaceAll('Ü', 'U').replaceAll('ü', 'u')
        .replaceAll('Ğ', 'G').replaceAll('ğ', 'g')
        .replaceAll('Ş', 'S').replaceAll('ş', 's')
        .replaceAll('İ', 'I').replaceAll('ı', 'i')
        .replaceAll('Ö', 'O').replaceAll('ö', 'o')
        .replaceAll('Ç', 'C').replaceAll('ç', 'c');
  }

  static Future<bool> _sendTsplCommand(String tsplCommand) async {
    try {
      final socket = await Socket.connect(printerIp, printerPort, timeout: const Duration(seconds: 2));
      socket.add(utf8.encode(tsplCommand));
      await socket.flush();
      await socket.close();
      debugPrint('[PRINTER] Ağ (IP) üzerinden yazdırma kusursuz çalıştı.');
      return true;
    } catch (e) {
      debugPrint('[PRINTER] Ağ yazıcısı bulunamadı veya kablo takılı değil. B Planına geçiliyor...');
    }

    if (!kIsWeb && Platform.isWindows) {
      debugPrint('[PRINTER] Windows tespit edildi. USB portu üzerinden deneniyor...');
      try {
        final tempDir = Directory.systemTemp;
        final file = File('${tempDir.path}\\print_job.tspl');
        await file.writeAsString(tsplCommand);

        final process = await Process.run(
          'cmd', 
          ['/c', 'copy', file.path, '\\\\127.0.0.1\\$windowsSharedPrinterName']
        );

        if (process.exitCode == 0) {
          debugPrint('[PRINTER] Windows USB üzerinden yazdırma başarılı.');
          return true;
        } else {
          debugPrint('[PRINTER] USB CMD Hatası: ${process.stderr}');
          return false;
        }
      } catch (usbError) {
        debugPrint('[PRINTER] USB yazdırma sistemi hatası: $usbError');
        return false;
      }
    }
    debugPrint('[PRINTER] HATA: Yazıcı ağda veya USB üzerinde bulunamadı.');
    return false;
  }

  /// 100x70 Büyük Etiket (Dinamik Satır Kaydırmalı)
  static Future<bool> printLargeLabel({
    required String partName,
    required String oemCode,
    required String barcodeData,
    required int quantity,
    required String brand,
    required String model,
    String? location,
  }) async {
    String safePartName = clearTurkishChars(partName);
    String safeOem = clearTurkishChars(oemCode);
    String safeBrand = clearTurkishChars(brand);
    String safeModel = clearTurkishChars(model);
    String safeLocation = location != null ? clearTurkishChars(location) : '';
    debugPrint('[PRINTER TSPL] 40x58 Etiket Hazirlaniyor: $safeBrand - $safePartName');

    int currentY = 130;
    String tsplCommand = '''
SIZE 100 mm, 70 mm
GAP 2 mm, 0 mm
DIRECTION 1
REFERENCE 0,0
CLS
TEXT 120,50,"3",0,2,2,"ON-PAR OTOMOTIV"
''';

    tsplCommand += 'TEXT 120,$currentY,"2",0,1,1,"Urun: $safePartName"\n';
    currentY += 50;
    tsplCommand += 'TEXT 120,$currentY,"2",0,1,1,"Marka: $safeBrand"\n';
    currentY += 50;
    tsplCommand += 'TEXT 120,$currentY,"2",0,1,1,"Arac: $safeModel"\n';
    currentY += 50;

    if (safeLocation.isNotEmpty) {
      tsplCommand += 'TEXT 120,$currentY,"2",0,1,1,"** $safeLocation **"\n';
      currentY += 50;
    }

    tsplCommand += 'TEXT 120,$currentY,"2",0,1,1,"OEM: $safeOem"\n';
    currentY += 70;
    
    tsplCommand += 'BARCODE 120,$currentY,"128",100,1,0,2,2,"$barcodeData"\n';
    tsplCommand += 'PRINT $quantity,1\n';

    return await _sendTsplCommand(tsplCommand);
  }

  /// 40x58 mm Termal Etiket PDF Belgesi Üretici (Strict / Katı B2B Düzeni)
  ///
  /// Kurallar:
  /// - Üstte ortalı ve bold 'ON-PAR'
  /// - Altında Row:
  ///   - Sol Taraf (Expanded): Parça Adı, OEM Kodu ve Uyumlu Araçlar (maxLines: 2)
  ///   - Sağ Taraf (Sabit 80x80): QR Kod
  /// Bu katı düzen sayesinde metinler ASLA QR kodun üzerine taşmaz.
  static Future<Uint8List> generate40x58LabelPdf({
    required String partName,
    required String oemCode,
    required String compatibleVehicles,
    required String qrData,
    int quantity = 1,
  }) async {
    final pdf = pw.Document();
    
    // 58 mm genişlik x 40 mm yükseklik (40x58 etiket rulosu yatay besleme standardı)
    final pageFormat = PdfPageFormat(
      58 * PdfPageFormat.mm,
      40 * PdfPageFormat.mm,
      marginAll: 2.5 * PdfPageFormat.mm,
    );

    for (int i = 0; i < quantity; i++) {
      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                // 1. Üstte ortalı ve bold 'ON-PAR' yazısı
                pw.Center(
                  child: pw.Text(
                    'ON-PAR',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 9.5,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                pw.SizedBox(height: 2),

                // 2. Altına bir Row koy
                pw.Expanded(
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      // Sol taraf (Expanded): Parça Adı, OEM Kodu, Uyumlu Araçlar
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
                          children: [
                            pw.Text(
                              clearTurkishChars(partName),
                              maxLines: 2,
                              overflow: pw.TextOverflow.clip,
                              style: pw.TextStyle(
                                fontWeight: pw.FontWeight.bold,
                                fontSize: 7.5,
                                height: 1.15,
                              ),
                            ),
                            pw.Text(
                              'OEM: ${clearTurkishChars(oemCode)}',
                              maxLines: 2,
                              overflow: pw.TextOverflow.clip,
                              style: const pw.TextStyle(
                                fontSize: 6.5,
                              ),
                            ),
                            pw.Text(
                              'Arac: ${clearTurkishChars(compatibleVehicles)}',
                              maxLines: 2,
                              overflow: pw.TextOverflow.clip,
                              style: const pw.TextStyle(
                                fontSize: 6.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                      pw.SizedBox(width: 4),

                      // Sağ taraf: Sabit 80x80 boyutunda QR kodu
                      pw.SizedBox(
                        width: 80,
                        height: 80,
                        child: pw.Center(
                          child: pw.BarcodeWidget(
                            barcode: pw.Barcode.qrCode(),
                            data: qrData,
                            width: 78,
                            height: 78,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      );
    }

    return pdf.save();
  }

  /// 40x58 mm Termal Etiketi PDF / Sistem Yazıcı Diyaloğuyla Yazdır
  static Future<bool> printPdf40x58Label({
    required String partName,
    required String oemCode,
    required String compatibleVehicles,
    required String qrData,
    int quantity = 1,
  }) async {
    try {
      final pdfBytes = await generate40x58LabelPdf(
        partName: partName,
        oemCode: oemCode,
        compatibleVehicles: compatibleVehicles,
        qrData: qrData,
        quantity: quantity,
      );
      return await Printing.layoutPdf(
        onLayout: (PdfPageFormat format) async => pdfBytes,
        name: 'ONPAR_40x58_${oemCode.replaceAll('/', '_')}',
      );
    } catch (e) {
      debugPrint('[PRINTER PDF] Yazdırma hatası: $e');
      return false;
    }
  }

  /// 40x58 mm Termal Etiket TSPL Komut Motoru (Strict B2B Düzeni)
  static Future<bool> printSmallLabel({
    required String partName,
    required String oemCode,
    required String qrData,
    required int quantity,
    required String brand,
    required String model,
    String? location,
  }) async {
    String safePartName = clearTurkishChars(partName);
    String safeOem = clearTurkishChars(oemCode);
    String safeBrand = clearTurkishChars(brand);
    String safeModel = clearTurkishChars(model);
    String safeLocation = location != null ? clearTurkishChars(location) : '';
    debugPrint('[PRINTER TSPL] 40x58 Etiket Hazirlaniyor: $safeBrand - $safePartName');

    // TSPL 58mm x 40mm (40x58 rulo standardı)
    // 203 DPI'da 58mm ~ 464 dot, 40mm ~ 320 dot
    // Sağdaki sabit QR Kod: X=280, Y=50 (Boyut: 4, ~80x80 dot)
    // Soldaki metinler: X=20 başlar, satırlar 18 karakterle sınırlanarak
    // QR koda taşması kesinlikle engellenir.
    String line1Name = safePartName;
    String line2Name = '';
    if (safePartName.length > 18) {
      line1Name = safePartName.substring(0, 18);
      line2Name = safePartName.length > 36 
          ? '${safePartName.substring(18, 33)}...' 
          : safePartName.substring(18);
    }
    String safeOemTruncated = safeOem.length > 18 ? '${safeOem.substring(0, 15)}...' : safeOem;
    String safeModelTruncated = safeModel.length > 18 ? '${safeModel.substring(0, 15)}...' : safeModel;

    String tsplCommand = '''
SIZE 58 mm, 40 mm
GAP 2 mm, 0 mm
DIRECTION 1
REFERENCE 0,0
CLS
TEXT 180,15,"3",0,1,1,"ON-PAR"
TEXT 20,55,"1",0,1,1,"$line1Name"
''';
    int curY = 85;
    if (line2Name.isNotEmpty) {
      tsplCommand += 'TEXT 20,$curY,"1",0,1,1,"$line2Name"\n';
      curY += 28;
    }
    tsplCommand += 'TEXT 20,$curY,"1",0,1,1,"OEM: $safeOemTruncated"\n';
    curY += 28;
    tsplCommand += 'TEXT 20,$curY,"1",0,1,1,"Arac: $safeModelTruncated"\n';
    curY += 28;

    if (safeLocation.isNotEmpty) {
      tsplCommand += 'TEXT 20,$curY,"1",0,1,1,"Raf: $safeLocation"\n';
    }

    // Sağ tarafa sabit QR Kod (X=280, Y=50)
    tsplCommand += 'QRCODE 280,50,L,4,A,0,"$qrData"\n';
    tsplCommand += 'PRINT $quantity,1\n';

    return await _sendTsplCommand(tsplCommand);
  }
}
