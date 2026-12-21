import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_colors.dart';
import '../services/printer_service.dart';
import '../theme/erp_theme.dart';
import '../utils/snackbar_utils.dart';

/// Kurumsal Çift Yazıcı Uyumlu Uygulama İçi A4 PDF Önizleme Ekranı
/// Termal barkod yazıcısı (4BARCODE) ile A4 belge yazıcısını tamamen ayırır:
///  1. Uygulama içi canlı A4 PDF önizleme sunar
///  2. Kayıtlı "Varsayılan A4 Belge Yazıcısı" varsa doğrudan A4 yazdırır veya yazıcı seçtirir
///  3. "PDF Olarak Kaydet" (Windows'ta Masaüstü/İndirilenler'e, mobilde Belgeler'e)
///  4. "Paylaş" (Mobilde sistem paylaşım menüsü, Windows'ta PDF görüntüleyici/Explorer)
class ErpPdfPreviewPage extends ConsumerStatefulWidget {
  final String title;
  final String fileName;
  final Uint8List pdfBytes;

  /// Araç çubuğunun üstünde gösterilen isteğe bağlı alan (ör. nüsha seçimi).
  final Widget? header;

  const ErpPdfPreviewPage({
    super.key,
    required this.title,
    required this.fileName,
    required this.pdfBytes,
    this.header,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String fileName,
    required Uint8List pdfBytes,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ErpPdfPreviewPage(
          title: title,
          fileName: fileName.endsWith('.pdf') ? fileName : '$fileName.pdf',
          pdfBytes: pdfBytes,
        ),
      ),
    );
  }

  @override
  ConsumerState<ErpPdfPreviewPage> createState() => _ErpPdfPreviewPageState();
}

class _ErpPdfPreviewPageState extends ConsumerState<ErpPdfPreviewPage> {
  bool _isBusy = false;

  bool get _isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  Future<Directory?> _resolveExportDirectory({bool preferDesktop = false}) async {
    if (!kIsWeb && Platform.isWindows && preferDesktop) {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null && userProfile.isNotEmpty) {
        final desktopDir = Directory('$userProfile\\Desktop');
        if (await desktopDir.exists()) return desktopDir;
      }
    }
    if (_isDesktop) {
      return await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
    }
    return await getApplicationDocumentsDirectory();
  }

  Future<File?> _savePdfToDisk({bool askLocationOnDesktop = true}) async {
    String targetFileName =
        widget.fileName.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    bool saveToDesktop = true;

    if (_isDesktop && askLocationOnDesktop && mounted) {
      final nameCtrl = TextEditingController(text: targetFileName);
      final choice = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dCtx) {
          bool toDesktop = true;
          return StatefulBuilder(
            builder: (ctx, setDlgState) => AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.save_as_rounded, color: AppColors.corporateNavy),
                  SizedBox(width: 8),
                  Text('PDF Olarak Kaydet'),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Dosya Adı',
                        prefixIcon: Icon(Icons.description_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Kayıt Konumu',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Masaüstü (Desktop)'),
                          selected: toDesktop,
                          onSelected: (_) =>
                              setDlgState(() => toDesktop = true),
                        ),
                        ChoiceChip(
                          label: const Text('İndirilenler (Downloads)'),
                          selected: !toDesktop,
                          onSelected: (_) =>
                              setDlgState(() => toDesktop = false),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dCtx),
                  child: const Text('Vazgeç'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.corporateNavy,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    var fn = nameCtrl.text.trim();
                    if (fn.isEmpty) fn = widget.fileName;
                    if (!fn.toLowerCase().endsWith('.pdf')) fn = '$fn.pdf';
                    Navigator.pop(
                      dCtx,
                      {'fileName': fn, 'toDesktop': toDesktop},
                    );
                  },
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Kaydet'),
                ),
              ],
            ),
          );
        },
      );
      nameCtrl.dispose();
      if (choice == null) return null;
      targetFileName = (choice['fileName'] as String)
          .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
      saveToDesktop = choice['toDesktop'] as bool;
    }

    final dir = await _resolveExportDirectory(preferDesktop: saveToDesktop);
    if (dir == null) return null;
    final sep = Platform.pathSeparator;
    final file = File('${dir.path}$sep$targetFileName');
    await file.writeAsBytes(widget.pdfBytes, flush: true);
    return file;
  }

  Future<void> _openInExplorer(File file) async {
    if (!kIsWeb && Platform.isWindows) {
      await Process.run('explorer.exe', ['/select,${file.path}']);
    } else {
      final uri = Uri.file(file.path);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    }
  }

  Future<void> _handlePrintA4({required bool directToDefault}) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final prefs = ref.read(dualPrinterSettingsProvider);
      final printed = await PrinterService.printA4Document(
        pdfBytes: widget.pdfBytes,
        fileName: widget.fileName,
        settings: prefs,
        directToDefaultA4: directToDefault,
      );
      if (printed && directToDefault && mounted) {
        AppSnackBar.showSuccess(
          context,
          'Belge A4 yazıcısına gönderildi: ${prefs.a4PrinterName}',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'A4 yazdırma başlatılamadı: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleSavePdf() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final file = await _savePdfToDisk(askLocationOnDesktop: true);
      if (file != null && mounted) {
        AppSnackBar.showSuccess(
          context,
          'PDF kaydedildi: ${file.path}',
          actionLabel: _isDesktop ? 'Klasörde Göster' : null,
          onAction: _isDesktop ? () => _openInExplorer(file) : null,
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'PDF kaydedilemedi: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleSharePdf() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      if (_isDesktop) {
        final file = await _savePdfToDisk(askLocationOnDesktop: false);
        if (file != null) {
          final uri = Uri.file(file.path);
          if (await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          } else {
            await _openInExplorer(file);
          }
          if (mounted) {
            AppSnackBar.showSuccess(
              context,
              'PDF paylaşıma hazır ve açıldı: ${file.path}',
              actionLabel: 'Klasörü Aç',
              onAction: () => _openInExplorer(file),
            );
          }
        }
      } else {
        await Printing.sharePdf(
          bytes: widget.pdfBytes,
          filename: widget.fileName,
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Paylaşım başlatılamadı: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final printerPrefs = ref.watch(dualPrinterSettingsProvider);
    final printersAsync = ref.watch(availableSystemPrintersProvider);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            Text(
              'A4 Kurumsal Belge Önizleme • ${widget.fileName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white60 : Colors.grey.shade600,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (widget.header != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              color: AppColors.surface(context),
              child: widget.header,
            ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              border: Border(
                bottom: BorderSide(color: AppColors.border(context)),
              ),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_isDesktop)
                  printersAsync.maybeWhen(
                    data: (printers) {
                      if (printers.isEmpty) return const SizedBox.shrink();
                      final nonThermal = printers
                          .where(
                            (p) => !PrinterService.isThermalPrinterName(p.name),
                          )
                          .toList();
                      final candidates =
                          nonThermal.isNotEmpty ? nonThermal : printers;
                      final matched = PrinterService.matchSavedPrinter(
                        candidates,
                        url: printerPrefs.a4PrinterUrl,
                        name: printerPrefs.a4PrinterName,
                      );

                      return Container(
                        height: 36,
                        constraints: const BoxConstraints(maxWidth: 260),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: AppColors.bg(context),
                          borderRadius:
                              BorderRadius.circular(ErpTheme.buttonRadius),
                          border: Border.all(color: AppColors.border(context)),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String?>(
                            isExpanded: true,
                            isDense: true,
                            value: matched?.url,
                            hint: Text(
                              'Varsayılan A4 Yazıcı Seçin',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary(context),
                              ),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text(
                                  'Her Seferinde Sor (Pencere)',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                              ...candidates.map(
                                (p) => DropdownMenuItem<String?>(
                                  value: p.url,
                                  child: Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (val) {
                              if (val == null) {
                                ref
                                    .read(dualPrinterSettingsProvider.notifier)
                                    .setA4Printer(null);
                              } else {
                                final chosen = candidates
                                    .where((p) => p.url == val)
                                    .firstOrNull;
                                if (chosen != null) {
                                  ref
                                      .read(
                                          dualPrinterSettingsProvider.notifier)
                                      .setA4Printer(chosen);
                                }
                              }
                            },
                          ),
                        ),
                      );
                    },
                    orElse: () => const SizedBox.shrink(),
                  ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.corporateNavy,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isBusy
                      ? null
                      : () => _handlePrintA4(
                            directToDefault: printerPrefs.hasA4Printer,
                          ),
                  icon: const Icon(Icons.print_rounded, size: 18),
                  label: Text(
                    printerPrefs.hasA4Printer
                        ? 'A4 Yazdır (${printerPrefs.a4PrinterName})'
                        : 'A4 Yazdır (Yazıcı Seç)',
                  ),
                ),
                if (printerPrefs.hasA4Printer)
                  OutlinedButton.icon(
                    onPressed: _isBusy
                        ? null
                        : () => _handlePrintA4(directToDefault: false),
                    icon: const Icon(Icons.tune_rounded, size: 17),
                    label: const Text('Farklı Yazıcı Seç'),
                  ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.energeticOrange,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isBusy ? null : _handleSavePdf,
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('PDF Olarak Kaydet'),
                ),
                OutlinedButton.icon(
                  onPressed: _isBusy ? null : _handleSharePdf,
                  icon: Icon(
                    _isDesktop
                        ? Icons.folder_open_rounded
                        : Icons.share_rounded,
                    size: 18,
                  ),
                  label: Text(_isDesktop ? 'Aç / Paylaş' : 'Paylaş'),
                ),
              ],
            ),
          ),
          Expanded(
            child: PdfPreview(
              build: (_) async => widget.pdfBytes,
              initialPageFormat: PdfPageFormat.a4,
              useActions: false,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              maxPageWidth: 760,
              pdfFileName: widget.fileName,
              loadingWidget: const Center(
                child: CircularProgressIndicator(
                  color: AppColors.corporateNavy,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
