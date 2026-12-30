import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/snackbar_utils.dart';

/// UTF-8 BOM destekli Excel / CSV Dışa Aktarma Servisi (GÖREV 7)
/// Türkçe karakterlerin (ş, ğ, ü, ö, ç, İ) Microsoft Excel'de bozulmaması için
/// UTF-8 BOM (\uFEFF) öneki ve noktalı virgül (;) ayırıcısı kullanır.
class CsvExportService {
  CsvExportService._();

  static String buildUtf8BomCsv({
    required List<String> headers,
    required List<List<dynamic>> rows,
    String delimiter = ';',
  }) {
    final buffer = StringBuffer('\uFEFF');
    buffer.writeln(headers.map((h) => _escapeCell(h, delimiter)).join(delimiter));
    for (final row in rows) {
      buffer.writeln(
        row.map((cell) => _escapeCell(cell?.toString() ?? '', delimiter)).join(delimiter),
      );
    }
    return buffer.toString();
  }

  static String _escapeCell(String raw, String delimiter) {
    final cleaned = raw.replaceAll('\r\n', ' ').replaceAll('\n', ' ');
    if (cleaned.contains(delimiter) || cleaned.contains('"') || cleaned.contains(',')) {
      return '"${cleaned.replaceAll('"', '""')}"';
    }
    return cleaned;
  }

  static Future<void> exportAndNotify(
    BuildContext context, {
    required String baseFileName,
    required List<String> headers,
    required List<List<dynamic>> rows,
  }) async {
    try {
      final csvText = buildUtf8BomCsv(headers: headers, rows: rows);
      final bytes = Uint8List.fromList(utf8.encode(csvText));
      final safeName = baseFileName.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
      final fileName = safeName.endsWith('.csv') ? safeName : '$safeName.csv';
      if (!context.mounted) return;
      await saveBytesAndNotify(context, fileName: fileName, bytes: bytes, label: 'Excel/CSV');
    } catch (e) {
      if (context.mounted) {
        AppSnackBar.showError(context, 'Excel/CSV dışa aktarılamadı: $e');
      }
    }
  }

  /// Dosyayı masaüstüne (yoksa İndirilenler'e) yazar; mobilde paylaşım penceresini açar.
  static Future<void> saveBytesAndNotify(
    BuildContext context, {
    required String fileName,
    required Uint8List bytes,
    required String label,
  }) async {
    try {
      final isDesktop =
          !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

      if (isDesktop) {
        Directory? targetDir;
        if (Platform.isWindows) {
          final profile = Platform.environment['USERPROFILE'];
          if (profile != null && profile.isNotEmpty) {
            final desktop = Directory('$profile\\Desktop');
            if (await desktop.exists()) targetDir = desktop;
          }
        }
        targetDir ??=
            await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();

        final file = File('${targetDir.path}${Platform.pathSeparator}$fileName');
        await file.writeAsBytes(bytes, flush: true);

        if (context.mounted) {
          AppSnackBar.showSuccess(
            context,
            '$label dışa aktarıldı: ${file.path}',
            actionLabel: 'Klasörde Göster',
            onAction: () async {
              if (Platform.isWindows) {
                await Process.run('explorer.exe', ['/select,${file.path}']);
              } else {
                final uri = Uri.file(file.path);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              }
            },
          );
        }
      } else {
        await Printing.sharePdf(bytes: bytes, filename: fileName);
      }
    } catch (e) {
      if (context.mounted) {
        AppSnackBar.showError(context, '$label dışa aktarılamadı: $e');
      }
    }
  }
}
