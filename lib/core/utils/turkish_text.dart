/// Türkçe yerel ayara duyarlı büyük/küçük harf dönüşümleri.
///
/// Dart'ın `toUpperCase()/toLowerCase()` fonksiyonları yerelden bağımsızdır:
/// `'i'.toUpperCase()` -> `I` (doğrusu `İ`), `'I'.toLowerCase()` -> `i` (doğrusu `ı`).
/// Ayrıca Türkçe klavyede küçük harf kilidiyle yazılan Roma rakamları `ııı` olarak gelir
/// (`renault master ııı`). Bu yardımcılar ekranda ve kayıtta tutarlı yazım sağlar.
class TurkishText {
  TurkishText._();

  static String upper(String input) =>
      input.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

  static String lower(String input) =>
      input.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();

  static final RegExp _roman = RegExp(r'^(X{0,3})(IX|IV|V?I{0,3})$');

  /// Kelime (Türkçe ı/i/İ varyantlarıyla yazılmış olsa da) I/V/X Roma rakamı mı?
  /// Örn. `ııı`, `iii`, `İİİ`, `iv`, `XI` -> true.
  static bool isRomanNumeral(String word) {
    if (word.isEmpty || word.length > 6) return false;
    final ascii = word
        .replaceAll('ı', 'I')
        .replaceAll('i', 'I')
        .replaceAll('İ', 'I')
        .toUpperCase();
    if (!RegExp(r'^[IVX]+$').hasMatch(ascii)) return false;
    return _roman.hasMatch(ascii);
  }

  static String _romanAscii(String word) => word
      .replaceAll('ı', 'I')
      .replaceAll('i', 'I')
      .replaceAll('İ', 'I')
      .toUpperCase();

  /// Araç marka/model metni: `renault master ııı` -> `Renault Master III`,
  /// `FORD TRANSİT` -> `Ford Transit`; 2-3 harfli tamamen büyük kısaltmalar
  /// (BMW, VW, TDI, GTI) ve rakam içeren kodlar (320i, A4, 1.6) korunur.
  static String vehicleTitle(String? input) {
    if (input == null) return '';
    final trimmed = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) return '';
    return trimmed.split(' ').map(_titleWord).join(' ');
  }

  static String _titleWord(String word) {
    if (word.isEmpty) return word;
    // Tire/eğik çizgi ile birleşik kelimeler (ör. "mercedes-benz") parça parça
    for (final sep in const ['-', '/']) {
      if (word.contains(sep)) {
        return word.split(sep).map(_titleWord).join(sep);
      }
    }
    if (isRomanNumeral(word)) return _romanAscii(word);
    if (RegExp(r'\d').hasMatch(word)) {
      // Model kodu: harfleri olduğu gibi bırak, yalnız tamamı küçükse ilk harfi büyüt değil
      return word;
    }
    final isAllUpper = word == upper(word) && word != lower(word);
    if (isAllUpper && word.length <= 3) return word; // BMW, VW, TDI, GTI, DCI, KIA
    final first = upper(word.substring(0, 1));
    final rest = lower(word.substring(1));
    return '$first$rest';
  }
}
