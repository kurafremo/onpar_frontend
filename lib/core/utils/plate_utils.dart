import 'package:flutter/services.dart';

/// Türkiye araç plakası yardımcıları.
///
/// - Veritabanı / API biçimi: boşluksuz, büyük harf (`34ABC123`) — backend `normalize_vehicle_plate` ile aynı.
/// - Ekran biçimi: il kodu + harf grubu + rakam grubu (`34 ABC 123`).
class PlateUtils {
  PlateUtils._();

  static final RegExp _invalidChars = RegExp(r'[^A-Z0-9ÇĞÖŞÜ]');
  static final RegExp _trPlate = RegExp(r'^(\d{2})([A-ZÇĞÖŞÜ]{1,3})(\d{2,5})$');

  /// Türkçe büyük harf dönüşümü ('i' -> 'İ' -> plakada 'I').
  static String _trUpper(String input) =>
      input.replaceAll('i', 'I').replaceAll('ı', 'I').toUpperCase().replaceAll('İ', 'I');

  /// `34 abc 123` -> `34ABC123`. Boş girdi için boş string döner.
  static String normalize(String? raw) {
    if (raw == null) return '';
    final cleaned = _trUpper(raw).replaceAll(_invalidChars, '');
    return cleaned.length > 20 ? cleaned.substring(0, 20) : cleaned;
  }

  /// `34ABC123` -> `34 ABC 123`; kalıba uymayan plakayı normalize hâliyle döner.
  static String display(String? raw) {
    final norm = normalize(raw);
    final m = _trPlate.firstMatch(norm);
    if (m == null) return norm;
    return '${m.group(1)} ${m.group(2)} ${m.group(3)}';
  }

  /// Plaka biçimine uyuyor mu? (01–81 il kodu + 1–3 harf + 2–5 rakam)
  static bool isValidTurkishPlate(String? raw) {
    final m = _trPlate.firstMatch(normalize(raw));
    if (m == null) return false;
    final il = int.tryParse(m.group(1)!) ?? 0;
    return il >= 1 && il <= 81;
  }
}

/// Yazarken plakayı otomatik büyük harfe çevirir, geçersiz karakterleri atar ve
/// `34 ABC 123` biçiminde boşluklar ekler (imleç her zaman sona).
class PlateTextInputFormatter extends TextInputFormatter {
  const PlateTextInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final norm = PlateUtils.normalize(newValue.text);
    final buf = StringBuffer();
    // İl kodu (rakam) -> harf grubu -> rakam grubu geçişlerinde boşluk ekle
    for (int i = 0; i < norm.length; i++) {
      final c = norm[i];
      if (i > 0) {
        final prev = norm[i - 1];
        final prevDigit = _isDigit(prev);
        final curDigit = _isDigit(c);
        if (prevDigit != curDigit) buf.write(' ');
      }
      buf.write(c);
    }
    final text = buf.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  static bool _isDigit(String c) => c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
}
