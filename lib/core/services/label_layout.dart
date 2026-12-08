/// 203 DPI (8 dot/mm) termal etiket yerleşim motoru.
///
/// Ham TSPL (Motor A), PDF/GDI (Motor B) ve ekrandaki canlı önizleme AYNI yerleşimi kullanır;
/// böylece uzun araç listeleri ("Renault Clio 4, Megane 4, Kangoo 3, Captur, Dacia Duster 1.5 dCi")
/// her üç çıktıda da kesilmeden/çakışmadan aynı satırlara sarılır.
library;

/// TSPL dahili yazı tipi ölçüleri (dot): "1" = 8×12, "2" = 12×20, "3" = 16×24.
class TsplFont {
  const TsplFont(this.id, this.charWidth, this.charHeight);
  final String id;
  final int charWidth;
  final int charHeight;

  static const f1 = TsplFont('1', 8, 12);
  static const f2 = TsplFont('2', 12, 20);
  static const f3 = TsplFont('3', 16, 24);
}

/// Tek satır metin (dot koordinatlarında, sol-üst köşe).
class LabelTextLine {
  const LabelTextLine({
    required this.x,
    required this.y,
    required this.text,
    this.font = TsplFont.f2,
    this.mul = 1,
    this.bold = false,
  });

  final int x;
  final int y;
  final String text;
  final TsplFont font;
  final int mul;
  final bool bold;

  int get height => font.charHeight * mul;
}

/// Barkod/karekod yerleşimi.
class LabelCodeBox {
  const LabelCodeBox({
    required this.isQr,
    required this.x,
    required this.y,
    required this.data,
    this.height = 96,
    this.qrCell = 4,
    this.qrModules = 21,
    this.narrow = 2,
  });

  final bool isQr;
  final int x;
  final int y;
  final String data;

  /// 1D barkod çubuk yüksekliği (dot)
  final int height;
  final int qrCell;
  final int qrModules;
  final int narrow;

  int get qrSize => qrModules * qrCell;

  /// Okunabilir metin dahil toplam yükseklik
  int get totalHeight => isQr ? qrSize : height + 30;
}

class LabelLayout {
  const LabelLayout({
    required this.widthDots,
    required this.heightDots,
    required this.lines,
    required this.code,
  });

  final int widthDots;
  final int heightDots;
  final List<LabelTextLine> lines;
  final LabelCodeBox code;

  /// Araç satırları (test/teşhis için)
  List<String> linesStartingWith(String prefix) =>
      lines.where((l) => l.text.startsWith(prefix)).map((l) => l.text).toList();
}

/// Kelime korumalı satır sarma. [maxChars] satır başına karakter, [maxLines] azami satır.
/// Sığmayan metin son satırda "..." ile biter; tek kelime satırdan uzunsa bölünür.
List<String> wrapText(String text, int maxChars, {int maxLines = 2}) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.isEmpty || maxChars <= 0 || maxLines <= 0) return const [];
  final words = clean.split(' ');
  final lines = <String>[];
  var current = '';
  var truncated = false;

  void push(String line) {
    if (lines.length < maxLines) {
      lines.add(line);
    } else {
      truncated = true;
    }
  }

  for (var w in words) {
    while (w.length > maxChars) {
      // Uzun kelime: mevcut satırı kapat, kelimeyi parçala
      if (current.isNotEmpty) {
        push(current);
        current = '';
      }
      push(w.substring(0, maxChars));
      w = w.substring(maxChars);
    }
    if (current.isEmpty) {
      current = w;
    } else if (current.length + 1 + w.length <= maxChars) {
      current = '$current $w';
    } else {
      push(current);
      current = w;
    }
  }
  if (current.isNotEmpty) push(current);

  if (truncated && lines.isNotEmpty) {
    var last = lines.last;
    if (last.length + 3 > maxChars) {
      last = last.substring(0, (maxChars - 3).clamp(0, last.length)).trimRight();
    }
    lines[lines.length - 1] = '$last...';
  }
  return lines;
}

/// Basit QR sürüm tahmini (bayt kipi, L hata düzeltme): modül sayısı.
int estimateQrModules(String data) {
  final n = data.length;
  if (n <= 17) return 21;
  if (n <= 32) return 25;
  if (n <= 53) return 29;
  if (n <= 78) return 33;
  return 37;
}

/// 100 × 70 mm (800 × 560 dot) 1D Code128 büyük etiket.
///
/// Sol kenar X=32; Ürün en fazla 2, Araç en fazla 3 satır; Konum/OEM/BARCODE satır sayısına göre
/// dinamik kayar. Alt taşma riskinde barkod yüksekliği 96 → 72 (gerekirse 56) dot'a düşer.
LabelLayout buildLargeLabelLayout({
  required String partName,
  required String brand,
  required String vehicles,
  required String oem,
  required String barcodeData,
  String? location,
  String? priceText,
  String? dateText,
}) {
  const w = 800, h = 560, x = 32, bottomMargin = 12;
  const font = TsplFont.f2;
  const step = 28, gap = 14;
  final maxChars = (w - x - 32) ~/ font.charWidth; // 61
  final lines = <LabelTextLine>[
    const LabelTextLine(x: x, y: 28, text: 'ON-PAR OTOMOTIV', font: TsplFont.f3, mul: 2, bold: true),
    if (dateText != null && dateText.isNotEmpty)
      LabelTextLine(x: 600, y: 44, text: dateText, font: TsplFont.f1),
  ];
  var y = 112;

  void block(String text, int maxLines) {
    final wrapped = wrapText(text, maxChars, maxLines: maxLines);
    for (final l in wrapped) {
      lines.add(LabelTextLine(x: x, y: y, text: l, font: font));
      y += step;
    }
    y += gap;
  }

  block('Urun: $partName', 2);
  block('Marka: ${brand.isEmpty ? '-' : brand}', 1);
  block('Arac: ${vehicles.isEmpty ? 'Genel' : vehicles}', 3);
  if (location != null && location.trim().isNotEmpty) {
    block('** ${location.trim()} **', 1);
  }
  block('OEM: ${oem.isEmpty ? '-' : oem}${priceText != null && priceText.isNotEmpty ? ' | $priceText' : ''}', 1);

  final codeY = y - gap + 12;
  var barH = 96;
  if (codeY + barH + 30 > h - bottomMargin) barH = 72;
  if (codeY + barH + 30 > h - bottomMargin) barH = 56;
  return LabelLayout(
    widthDots: w,
    heightDots: h,
    lines: lines,
    code: LabelCodeBox(isQr: false, x: x, y: codeY, data: barcodeData, height: barH),
  );
}

/// 60 × 40 mm (480 × 320 dot) 2D QR küçük etiket (58 × 40 için de kullanılır).
///
/// X=16; sol üstte ON-PAR, Ürün (2 satır), Mrk, OEM (ve konum); sağ üstte kompakt QRCODE;
/// Araç QR'ın altından tam genişlikte (448 dot) 2–3 satır akar.
LabelLayout buildSmallLabelLayout({
  required String partName,
  required String brand,
  required String vehicles,
  required String oem,
  required String qrData,
  String? location,
  String? priceText,
  String? dateText,
  int widthMm = 60,
  int heightMm = 40,
}) {
  final w = widthMm * 8, h = heightMm * 8;
  const x = 16, step = 22, topY = 12;
  const font = TsplFont.f2;
  final modules = estimateQrModules(qrData);
  final cell = modules <= 25 ? 4 : 3;
  final qrSize = modules * cell;
  final qrX = w - x - qrSize;
  final leftChars = (qrX - x - 8) ~/ font.charWidth;
  final fullChars = (w - 2 * x) ~/ font.charWidth;

  final lines = <LabelTextLine>[
    const LabelTextLine(x: x, y: topY, text: 'ON-PAR', font: TsplFont.f3, bold: true),
    if (priceText != null && priceText.isNotEmpty)
      LabelTextLine(x: 124, y: topY + 2, text: priceText, font: font, bold: true)
    else if (dateText != null && dateText.isNotEmpty)
      LabelTextLine(x: 124, y: topY + 6, text: dateText, font: TsplFont.f1),
  ];

  var y = 46;
  void left(String text, int maxLines) {
    for (final l in wrapText(text, leftChars, maxLines: maxLines)) {
      lines.add(LabelTextLine(x: x, y: y, text: l, font: font));
      y += step;
    }
  }

  left('Urun: $partName', 2);
  left('Mrk: ${brand.isEmpty ? '-' : brand}', 1);
  left('OEM: ${oem.isEmpty ? '-' : oem}', 1);
  if (location != null && location.trim().isNotEmpty) {
    left('*${location.trim()}*', 1);
  }

  // Araç: QR'ın altından tam genişlikte
  y = y > topY + qrSize + 8 ? y : topY + qrSize + 8;
  final room = ((h - 8 - y) ~/ step).clamp(1, 3);
  for (final l in wrapText('Arac: ${vehicles.isEmpty ? 'Genel' : vehicles}', fullChars, maxLines: room)) {
    lines.add(LabelTextLine(x: x, y: y, text: l, font: font));
    y += step;
  }

  return LabelLayout(
    widthDots: w,
    heightDots: h,
    lines: lines,
    code: LabelCodeBox(
      isQr: true,
      x: qrX,
      y: topY,
      data: qrData,
      qrCell: cell,
      qrModules: modules,
    ),
  );
}

/// Yerleşimi ham TSPL'e çevirir. [sanitize] her metni saf ASCII'ye indirir.
String layoutToTspl(
  LabelLayout layout, {
  required int widthMm,
  required int heightMm,
  required int copies,
  required String Function(String) sanitize,
}) {
  final buf = StringBuffer()
    ..writeln('SIZE $widthMm mm, $heightMm mm')
    ..writeln('GAP 2 mm, 0 mm')
    ..writeln('DIRECTION 1')
    ..writeln('REFERENCE 0,0')
    ..writeln('CLS');
  for (final l in layout.lines) {
    buf.writeln('TEXT ${l.x},${l.y},"${l.font.id}",0,${l.mul},${l.mul},"${sanitize(l.text)}"');
  }
  final c = layout.code;
  final data = sanitize(c.data);
  if (c.isQr) {
    buf.writeln('QRCODE ${c.x},${c.y},L,${c.qrCell},A,0,"$data"');
  } else {
    buf.writeln('BARCODE ${c.x},${c.y},"128",${c.height},1,0,${c.narrow},${c.narrow},"$data"');
  }
  buf.writeln('PRINT ${copies < 1 ? 1 : copies},1');
  return buf.toString();
}
