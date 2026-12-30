import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart';
import 'package:pdf/widgets.dart' as pw;

/// Uygulamaya paketlenmiş (assets/fonts, Apache 2.0 Roboto) Türkçe tam destekli PDF fontları.
///
/// Neden: `PdfGoogleFonts.*` fontu internetten indirir; çevrimdışı/proxy arkasında başarısız
/// olunca `pdf` paketi Helvetica'ya düşer ve `İ, ı, Ş, ş, Ğ, ğ, ₺` kutucuk (☒) basılır.
/// Bu sınıf fontu doğrudan uygulama paketinden yükler: %100 çevrimdışı, Windows sistem
/// fontlarına bağımlılık yok.
class ErpPdfFonts {
  ErpPdfFonts._(this.regular, this.bold, this.italic, this.boldItalic);

  final pw.Font regular;
  final pw.Font bold;
  final pw.Font italic;
  final pw.Font boldItalic;

  static const String regularAsset = 'assets/fonts/Roboto-Regular.ttf';
  static const String boldAsset = 'assets/fonts/Roboto-Bold.ttf';
  static const String italicAsset = 'assets/fonts/Roboto-Italic.ttf';
  static const String boldItalicAsset = 'assets/fonts/Roboto-BoldItalic.ttf';

  static ErpPdfFonts? _cache;
  static Future<ErpPdfFonts>? _loading;

  /// Fontları bir kez yükler ve önbellekte tutar.
  static Future<ErpPdfFonts> load() {
    final cached = _cache;
    if (cached != null) return SynchronousFuture(cached);
    return _loading ??= _load().then((f) {
      _cache = f;
      return f;
    }).whenComplete(() => _loading = null);
  }

  static Future<ErpPdfFonts> _load() async {
    // Future.wait değil: test ortamında varlıklar eşzamanlı döner ve Future.wait boş liste verir.
    final data = [
      await rootBundle.load(regularAsset),
      await rootBundle.load(boldAsset),
      await rootBundle.load(italicAsset),
      await rootBundle.load(boldItalicAsset),
    ];
    return ErpPdfFonts._(
      pw.Font.ttf(data[0]),
      pw.Font.ttf(data[1]),
      pw.Font.ttf(data[2]),
      pw.Font.ttf(data[3]),
    );
  }

  /// Tüm metinler için Unicode tema (başlık, gövde, tablo, italik dipnot).
  pw.ThemeData get theme => pw.ThemeData.withFont(
        base: regular,
        bold: bold,
        italic: italic,
        boldItalic: boldItalic,
      );

  /// Türkçe destekli temayla yeni PDF belgesi.
  pw.Document newDocument({String? title, String? author}) => pw.Document(
        theme: theme,
        title: title,
        author: author ?? 'On-Par & Toros Otomotiv ERP',
      );
}
