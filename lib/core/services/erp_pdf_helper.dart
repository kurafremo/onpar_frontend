import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../features/spare_parts/models/spare_part_model.dart';
import '../network/dio_client.dart';
import '../utils/snackbar_utils.dart';
import '../widgets/erp_pdf_preview_page.dart';
import 'erp_pdf_fonts.dart';

/// Toros servis formu nüshaları. `name` sunucudaki `variant` değeridir.
enum TorosPdfVariant {
  customer('Müşteri Çıktısı', 'Müşteri Çıktısı (Fiyatsız)', 'TOROS_MUSTERI_'),
  owner('Patron Çıktısı', 'Patron Çıktısı (Maliyet & Tutarlı)', 'TOROS_PATRON_');

  const TorosPdfVariant(this.shortLabel, this.label, this.filePrefix);
  final String shortLabel;
  final String label;
  final String filePrefix;
}

class TorosPdfFile {
  const TorosPdfFile(this.fileName, this.bytes);
  final String fileName;
  final Uint8List bytes;
}

class TorosPdfVariantUnsupported implements Exception {
  const TorosPdfVariantUnsupported();

  @override
  String toString() =>
      'Sunucu bu servis formu nüshasını desteklemiyor. Önce sunucuyu güncelleyin.';
}

/// On-Par & Toros Kurumsal ERP A4 PDF İndirme, Uygulama İçi Önizleme, Kaydetme & Yazdırma Servisi
/// Çift Yazıcı Mimarisi (GÖREV 4):
/// - A4 Belgeleri (Toros Servis Formu, OnPar Satış Fişi, Cari Ekstre, Stok Listesi) -> ErpPdfPreviewPage
/// - 4BARCODE Rulo Etiketler -> PrinterService / PrintLabelBottomSheet
class ErpPdfHelper {
  ErpPdfHelper._();

  static NavigatorState? _resolveNavigator(BuildContext? context) {
    if (context != null && context.mounted) {
      return Navigator.of(context);
    }
    return rootNavigatorKey.currentState;
  }

  /// Toros servis formunun istenen nüshasını indirir (önizleme: TorosServiceFormPage).
  ///
  /// Dosya adı sunucudan alınır ve nüshayla eşleşmesi şarttır: `variant` bilmeyen eski sunucu
  /// fiyatlı formu döner; bu form "fiyatsız müşteri çıktısı" diye gösterilmemelidir.
  static Future<TorosPdfFile> fetchTorosWorkOrderPdf(
    int workOrderId,
    TorosPdfVariant variant,
  ) async {
    final response = await dioClient.get(
      '/api/toros/work-orders/$workOrderId/pdf',
      queryParameters: {'variant': variant.name},
      options: Options(responseType: ResponseType.bytes),
    );
    final disposition = response.headers.value('content-disposition') ?? '';
    final fileName =
        RegExp(r'filename="?([^";]+)"?').firstMatch(disposition)?.group(1) ?? '';
    if (!fileName.startsWith(variant.filePrefix)) {
      throw const TorosPdfVariantUnsupported();
    }
    return TorosPdfFile(fileName, Uint8List.fromList(response.data));
  }

  /// ONPAR YEDEK PARÇA SATIŞ FİŞİ A4 PDF Önizleme
  static Future<void> previewOnParSaleReceiptPdf(
    int primarySaleId, {
    List<int>? basketSaleIds,
    BuildContext? context,
  }) async {
    final nav = _resolveNavigator(context);
    final response = await dioClient.get(
      '/api/sales/$primarySaleId/receipt-pdf',
      queryParameters: {
        if (basketSaleIds != null && basketSaleIds.isNotEmpty)
          'sale_ids': basketSaleIds.join(','),
      },
      options: Options(responseType: ResponseType.bytes),
    );
    final pdfBytes = Uint8List.fromList(response.data);
    if (nav != null && nav.mounted) {
      await nav.push(
        MaterialPageRoute(
          builder: (_) => ErpPdfPreviewPage(
            title: 'On-Par Satış Fişi',
            fileName: 'ONPAR_SATIS_FISI_$primarySaleId.pdf',
            pdfBytes: pdfBytes,
          ),
        ),
      );
      return;
    }
    await Printing.layoutPdf(
      name: 'ONPAR_SATIS_FISI_$primarySaleId.pdf',
      format: PdfPageFormat.a4,
      onLayout: (_) async => pdfBytes,
    );
  }

  /// ONPAR MÜŞTERİ CARİ EKSTRE A4 PDF Önizleme
  static Future<void> previewCustomerStatementPdf(
    int customerId, {
    String? customerName,
    BuildContext? context,
  }) async {
    final nav = _resolveNavigator(context);
    final response = await dioClient.get(
      '/api/customers/$customerId/statement-pdf',
      options: Options(responseType: ResponseType.bytes),
    );
    final pdfBytes = Uint8List.fromList(response.data);
    if (nav != null && nav.mounted) {
      await nav.push(
        MaterialPageRoute(
          builder: (_) => ErpPdfPreviewPage(
            title: customerName != null
                ? 'Cari Ekstre — $customerName'
                : 'On-Par Cari Ekstre',
            fileName: 'ONPAR_CARI_EKSTRE_$customerId.pdf',
            pdfBytes: pdfBytes,
          ),
        ),
      );
      return;
    }
    await Printing.layoutPdf(
      name: 'ONPAR_CARI_EKSTRE_$customerId.pdf',
      format: PdfPageFormat.a4,
      onLayout: (_) async => pdfBytes,
    );
  }

  /// ONPAR STOK LİSTESİ (KATALOG) STANDART A4 PDF Önizleme & Kaydetme
  static Future<void> previewSparePartsCatalogA4Pdf(
    BuildContext context, {
    required List<SparePart> parts,
    required bool includeBuyPrice,
    String? filterTitle,
  }) async {
    // Paketlenmiş Roboto (assets/fonts): çevrimdışı, İ/ı/Ş/ş/Ğ/ğ/₺ kutucuk basmaz.
    final fonts = await ErpPdfFonts.load();
    final pdf = fonts.newDocument(title: 'On-Par Stok Listesi');
    final fontRegular = fonts.regular;
    final fontBold = fonts.bold;
    final currency = NumberFormat.currency(
      locale: 'tr_TR',
      symbol: '₺',
      decimalDigits: 2,
    );
    final nowStr = DateFormat('dd.MM.yyyy HH:mm').format(DateTime.now());

    final headers = <String>[
      'OEM / Barkod',
      'Parça Adı',
      'Marka',
      'Raf',
      'Stok',
      if (includeBuyPrice) 'Alış (₺)',
      'Satış (₺)',
    ];

    // Sabit genişlikli dar sütunlar: "Raf", "Stok", fiyat başlıkları ve 13 haneli barkodlar
    // tek satıra sığar (eskiden "Ra\nf", "Sto\nk" diye kırılıyordu). Parça Adı kalan alanı alır.
    final columnWidths = <int, pw.TableColumnWidth>{
      0: const pw.FixedColumnWidth(96),
      1: const pw.FlexColumnWidth(),
      2: const pw.FixedColumnWidth(64),
      3: const pw.FixedColumnWidth(44),
      4: const pw.FixedColumnWidth(38),
      if (includeBuyPrice) 5: const pw.FixedColumnWidth(66),
      (includeBuyPrice ? 6 : 5): const pw.FixedColumnWidth(66),
    };
    final cellAlignments = <int, pw.Alignment>{
      3: pw.Alignment.center,
      4: pw.Alignment.centerRight,
      if (includeBuyPrice) 5: pw.Alignment.centerRight,
      (includeBuyPrice ? 6 : 5): pw.Alignment.centerRight,
    };

    final rows = parts.map((p) {
      return <String>[
        p.oemCode?.isNotEmpty == true ? p.oemCode! : (p.barcode ?? '-'),
        p.name,
        p.brand ?? '-',
        p.location ?? '-',
        '${p.stockQuantity}',
        if (includeBuyPrice) currency.format(p.buyPrice),
        currency.format(p.sellPrice),
      ];
    }).toList();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(26),
        header: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'ON-PAR YEDEK PARÇA — STOK LİSTESİ',
                      style: pw.TextStyle(
                        font: fontBold,
                        fontSize: 15,
                        color: PdfColors.blueGrey900,
                      ),
                    ),
                    if (filterTitle != null && filterTitle.isNotEmpty)
                      pw.Text(
                        filterTitle,
                        style: pw.TextStyle(
                          font: fontRegular,
                          fontSize: 10,
                          color: PdfColors.grey700,
                        ),
                      ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Tarih: $nowStr',
                      style: pw.TextStyle(font: fontRegular, fontSize: 9),
                    ),
                    pw.Text(
                      'Toplam Kayıt: ${parts.length} SKU',
                      style: pw.TextStyle(font: fontBold, fontSize: 10),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Divider(thickness: 1.5, color: PdfColors.blueGrey400),
            pw.SizedBox(height: 8),
          ],
        ),
        build: (_) => [
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows,
            headerStyle: pw.TextStyle(
              font: fontBold,
              fontSize: 8.5,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.blueGrey800,
            ),
            cellStyle: pw.TextStyle(font: fontRegular, fontSize: 8),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: cellAlignments,
            headerAlignments: cellAlignments,
            columnWidths: columnWidths,
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 3,
            ),
            headerPadding: const pw.EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 4,
            ),
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
            oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final safeStamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    if (context.mounted) {
      await ErpPdfPreviewPage.show(
        context,
        title: filterTitle ?? 'On-Par Stok Listesi (A4)',
        fileName: 'ONPAR_STOK_LISTESI_$safeStamp.pdf',
        pdfBytes: bytes,
      );
    }
  }
}
