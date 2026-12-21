// lib/features/spare_parts/views/ai_report_page.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/erp_pdf_fonts.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../providers/ai_report_provider.dart';

class AiReportPage extends ConsumerStatefulWidget {
  const AiReportPage({super.key});

  @override
  ConsumerState<AiReportPage> createState() => _AiReportPageState();
}

class _AiReportPageState extends ConsumerState<AiReportPage> {
  bool _isGeneratingPdf = false;

  Future<void> _shareViaWhatsApp(String reportText) async {
    final String welcomeMessage =
        "*ON-PAR YAPAY ZEKA RAPORU*\n\n$reportText\n\n_Bu rapor On-Par ERP Sistemi tarafından otomatik oluşturulmuştur._";
    final Uri whatsappUri = Uri.parse(
      "whatsapp://send?text=${Uri.encodeComponent(welcomeMessage)}",
    );

    try {
      if (await canLaunchUrl(whatsappUri)) {
        await launchUrl(whatsappUri);
      } else {
        if (mounted) {
          AppSnackBar.showWarning(
            context,
            'WhatsApp cihazınızda yüklü değil veya erişilemiyor!',
          );
        }
      }
    } catch (e) {
      debugPrint("WhatsApp açılırken hata: $e");
    }
  }

  Future<void> _handlePdfAction(
    String reportText, {
    required bool isShare,
  }) async {
    setState(() => _isGeneratingPdf = true);

    AppSnackBar.showInfo(
      context,
      isShare ? 'Paylaşım penceresi hazırlanıyor...' : 'PDF İndiriliyor...',
    );

    try {
      final erpFonts = await ErpPdfFonts.load();
      final pdf = erpFonts.newDocument();
      final fontRegular = erpFonts.regular;
      final fontBold = erpFonts.bold;

      final List<pw.Widget> pdfContent = [];
      final lines = reportText.split('\n');
      List<List<String>> currentTable = [];

      void flushTable() {
        if (currentTable.isNotEmpty) {
          pdfContent.add(
            pw.TableHelper.fromTextArray(
              context: null,
              data: currentTable,
              headerStyle: pw.TextStyle(
                font: fontBold,
                fontSize: 10,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.blueGrey800,
              ),
              cellStyle: pw.TextStyle(font: fontRegular, fontSize: 10),
              cellAlignment: pw.Alignment.centerLeft,
              border: pw.TableBorder.all(color: PdfColors.grey300),
              oddRowDecoration: const pw.BoxDecoration(
                color: PdfColors.grey100,
              ),
            ),
          );
          pdfContent.add(pw.SizedBox(height: 12));
          currentTable.clear();
        }
      }

      for (var line in lines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) {
          pdfContent.add(pw.SizedBox(height: 6));
          continue;
        }

        if (trimmed.startsWith('|')) {
          final cells = trimmed.split('|').map((e) => e.trim()).toList();
          if (cells.isNotEmpty && cells.first.isEmpty) cells.removeAt(0);
          if (cells.isNotEmpty && cells.last.isEmpty) cells.removeLast();

          if (!cells.every((c) => c.replaceAll('-', '').isEmpty)) {
            currentTable.add(cells);
          }
        } else {
          flushTable();
          final cleanLine = trimmed.replaceAll('**', '');

          if (cleanLine.startsWith('# ')) {
            pdfContent.add(
              pw.Text(
                cleanLine.substring(2),
                style: pw.TextStyle(
                  font: fontBold,
                  fontSize: 18,
                  color: PdfColors.blueGrey900,
                ),
              ),
            );
            pdfContent.add(pw.SizedBox(height: 8));
          } else if (cleanLine.startsWith('## ')) {
            pdfContent.add(
              pw.Text(
                cleanLine.substring(3),
                style: pw.TextStyle(
                  font: fontBold,
                  fontSize: 16,
                  color: PdfColors.blueGrey800,
                ),
              ),
            );
            pdfContent.add(pw.SizedBox(height: 6));
          } else if (cleanLine.startsWith('### ')) {
            pdfContent.add(
              pw.Text(
                cleanLine.substring(4),
                style: pw.TextStyle(
                  font: fontBold,
                  fontSize: 14,
                  color: PdfColors.blueGrey700,
                ),
              ),
            );
            pdfContent.add(pw.SizedBox(height: 4));
          } else if (cleanLine.startsWith('- ') || cleanLine.startsWith('* ')) {
            pdfContent.add(
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(right: 6, top: 1),
                    child: pw.Text(
                      '•',
                      style: pw.TextStyle(font: fontBold, fontSize: 12),
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Text(
                      cleanLine.substring(2),
                      style: pw.TextStyle(
                        font: fontRegular,
                        fontSize: 11,
                        lineSpacing: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            );
          } else {
            final numberedMatch = RegExp(
              r'^(\d+)\.\s(.*)',
            ).firstMatch(cleanLine);
            if (numberedMatch != null) {
              pdfContent.add(
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(right: 6),
                      child: pw.Text(
                        '${numberedMatch.group(1)}.',
                        style: pw.TextStyle(font: fontBold, fontSize: 11),
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Text(
                        numberedMatch.group(2)!,
                        style: pw.TextStyle(
                          font: fontRegular,
                          fontSize: 11,
                          lineSpacing: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            } else {
              pdfContent.add(
                pw.Text(
                  cleanLine,
                  style: pw.TextStyle(
                    font: fontRegular,
                    fontSize: 11,
                    lineSpacing: 1.5,
                  ),
                  textAlign: pw.TextAlign.justify,
                ),
              );
            }
          }
          pdfContent.add(pw.SizedBox(height: 4));
        }
      }
      flushTable();

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(40),
          header: (pw.Context context) {
            return pw.Column(
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'ON-PAR OTOMOTİV',
                          style: pw.TextStyle(
                            font: fontBold,
                            fontSize: 24,
                            color: PdfColors.blueGrey800,
                          ),
                        ),
                        pw.Text(
                          'Yapay Zeka Strateji ve Analiz Raporu',
                          style: pw.TextStyle(
                            font: fontRegular,
                            fontSize: 12,
                            color: PdfColors.grey700,
                          ),
                        ),
                      ],
                    ),
                    pw.Text(
                      'Tarih: ${DateTime.now().day}.${DateTime.now().month}.${DateTime.now().year}',
                      style: pw.TextStyle(
                        font: fontBold,
                        fontSize: 10,
                        color: PdfColors.grey800,
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 10),
                pw.Divider(thickness: 2, color: PdfColors.blueGrey300),
                pw.SizedBox(height: 20),
              ],
            );
          },
          footer: (pw.Context context) {
            return pw.Column(
              children: [
                pw.Divider(thickness: 1, color: PdfColors.grey300),
                pw.SizedBox(height: 5),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'On-Par Otomotiv ERP Sistemi - AI Raporu',
                      style: pw.TextStyle(
                        font: fontRegular,
                        fontSize: 8,
                        color: PdfColors.grey500,
                      ),
                    ),
                    pw.Text(
                      'Sayfa ${context.pageNumber} / ${context.pagesCount}',
                      style: pw.TextStyle(
                        font: fontRegular,
                        fontSize: 8,
                        color: PdfColors.grey500,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
          build: (pw.Context context) => pdfContent,
        ),
      );

      final bytes = await pdf.save();
      const fileName = 'On-Par_Yapay_Zeka_Raporu.pdf';

      if (isShare) {
        await Printing.sharePdf(bytes: bytes, filename: fileName);
      } else {
        Directory? directory;
        if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
          directory = await getDownloadsDirectory();
        } else {
          directory = await getApplicationDocumentsDirectory();
        }

        if (directory != null) {
          final file = File('${directory.path}/$fileName');
          await file.writeAsBytes(bytes);
          if (mounted) {
            AppSnackBar.showSuccess(
              context,
              'PDF Başarıyla İndirildi: ${file.path}',
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Hata oluştu: ${DioErrorHandler.getErrorMessage(e)}');
      }
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final aiReportAsync = ref.watch(aiReportProvider);
    final telemetry = ref.watch(aiJobTelemetryProvider);

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Stratejik Veri & Stok Analizi'),
        actions: [
          aiReportAsync.maybeWhen(
            data: (text) => text != null
                ? Row(
                    children: [
                      IconButton(
                        icon: _isGeneratingPdf
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.download_rounded),
                        tooltip: 'Cihaza İndir (PDF)',
                        onPressed: _isGeneratingPdf
                            ? null
                            : () => _handlePdfAction(text, isShare: false),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.share_outlined,
                          color: AppColors.energeticOrange,
                        ),
                        tooltip: 'Dosyayı Paylaş',
                        onPressed: _isGeneratingPdf
                            ? null
                            : () => _handlePdfAction(text, isShare: true),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: aiReportAsync.when(
        data: (reportText) {
          if (reportText == null) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Container(
                  margin: const EdgeInsets.all(20),
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle(context),
                          borderRadius:
                              BorderRadius.circular(ErpTheme.cardRadius),
                          border: Border.all(color: AppColors.border(context)),
                        ),
                        child: Icon(
                          Icons.analytics_outlined,
                          size: 28,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Operasyonel & Finansal Röntgen Analizi',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Tüm stok devir hızlarını, tedarikçi maliyetlerini ve satış trendlerini asenkron olarak analiz ederek yönetici raporu üretir.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: AppColors.textSecondary(context),
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        height: 44,
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () => ref
                              .read(aiReportProvider.notifier)
                              .generateShopReport(),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Analizi Başlat'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                children: [
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius:
                            BorderRadius.circular(ErpTheme.cardRadius),
                        border: Border.all(color: AppColors.border(context)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle(context),
                              border: Border(
                                bottom: BorderSide(
                                  color: AppColors.border(context),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.insights_rounded,
                                  color: AppColors.energeticOrange,
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'On-Par Otomotiv Yönetici Analiz Raporu',
                                  style: TextStyle(
                                    color: AppColors.textPrimary(context),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Markdown(
                              data: reportText,
                              padding: const EdgeInsets.all(20),
                              styleSheet: MarkdownStyleSheet(
                                h1: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                                h2: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                ),
                                h3: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                                p: TextStyle(
                                  fontSize: 14,
                                  height: 1.5,
                                  color: AppColors.textSecondary(context),
                                ),
                                listBullet: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => ref
                                .read(aiReportProvider.notifier)
                                .generateShopReport(),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Raporu Yenile'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => _shareViaWhatsApp(reportText),
                            icon: const Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 18,
                            ),
                            label: const Text('WhatsApp ile Gönder'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.successGreen,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
        loading: () => _AiAnalysisLoadingView(telemetry: telemetry),
        error: (err, stack) => StateFeedbackWidget.error(
          error: err,
          customTitle: 'Analiz Raporu Hazırlanamadı',
          onRetry: () =>
              ref.read(aiReportProvider.notifier).generateShopReport(),
        ),
      ),
    );
  }
}

class _AiAnalysisLoadingView extends StatelessWidget {
  final AiJobTelemetry telemetry;

  const _AiAnalysisLoadingView({required this.telemetry});

  @override
  Widget build(BuildContext context) {
    final statusUpper = telemetry.status.toUpperCase();
    final isProcessing = telemetry.status == 'processing';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 44,
                height: 44,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: AppColors.energeticOrange,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Veriler Analiz Ediliyor...',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isProcessing
                    ? 'Stok, satış ve tedarikçi verileriniz arka planda işleniyor...'
                    : 'Analiz görevi kuyruğa alındı, işçi servisi başlatılıyor...',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  ErpStatusBadge(
                    label: 'DURUM: $statusUpper',
                    color: isProcessing
                        ? AppColors.energeticOrange
                        : AppColors.warningAmber,
                  ),
                  if (telemetry.elapsedSeconds > 0)
                    ErpCodePill(text: '${telemetry.elapsedSeconds} SN'),
                  if (telemetry.jobId != null)
                    ErpCodePill(
                      text: 'ID: ${telemetry.jobId!.substring(0, 8)}',
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
