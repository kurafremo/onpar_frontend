import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/app_colors.dart';
import '../services/label_layout.dart';
import '../services/printer_service.dart';

/// PalmX DXP-400 (203 DPI, 20–118 mm) Termal Etiket Canlı Önizleme Bileşeni
/// Desteklenen ölçüler: 40×20 mm, 58×40 mm, 80×50 mm, 100×70 mm ve Özel mm
/// Desteklenen barkod tipleri: 1D (Code128 / EAN-13) ve 2D (QR Karekod)
class ThermalLabel40x58Widget extends StatelessWidget {
  final String partName;
  final String oemCode;
  final String compatibleVehicles;
  final String qrData;
  final String? brand;
  final String? location;
  final double? sellPrice;
  final bool showPrice;
  final ThermalLabelTemplate template;
  final ThermalLabelSpec? spec;
  final VoidCallback? onPrintPdf;

  const ThermalLabel40x58Widget({
    super.key,
    required this.partName,
    required this.oemCode,
    required this.compatibleVehicles,
    required this.qrData,
    this.brand,
    this.location,
    this.sellPrice,
    this.showPrice = true,
    this.template = ThermalLabelTemplate.roll58x40Code128,
    this.spec,
    this.onPrintPdf,
  });

  @override
  Widget build(BuildContext context) {
    final activeSpec = (spec ?? template.spec).clamped();
    final currency = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final priceLabel = (showPrice && sellPrice != null && sellPrice! > 0)
        ? currency.format(sellPrice)
        : null;
    final cleanBarcode = qrData.trim().isNotEmpty ? qrData.trim() : 'ONPAR-0';
    final isEan = PrinterService.isValidEan13(cleanBarcode);
    final isCompact = activeSpec.heightMm <= 26;
    final isLargeBox = activeSpec.heightMm >= 48 && activeSpec.widthMm >= 72;

    // 100×70 1D ve 60×40 QR: yazıcıya giden TSPL/PDF ile birebir aynı dot yerleşimi
    final dotLayout = PrinterService.labelLayoutForSpec(
      activeSpec,
      partName: partName,
      oemCode: oemCode.isNotEmpty ? oemCode : '-',
      brand: (brand ?? '').trim(),
      compatibleVehicles:
          compatibleVehicles.isNotEmpty ? compatibleVehicles : 'Genel',
      barcodeData: cleanBarcode,
      location: (location ?? '').trim().isEmpty ? null : location!.trim(),
      priceText: priceLabel,
    );
    if (dotLayout != null) {
      return DotLabelPreview(layout: dotLayout);
    }

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 10 : 14,
        vertical: isCompact ? 8 : 12,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF94A3B8), width: 1.2),
      ),
      child: activeSpec.symbology == LabelSymbology.qr2D
          ? _buildQrLayout(
              cleanBarcode: cleanBarcode,
              priceLabel: priceLabel,
              isCompact: isCompact,
              isLargeBox: isLargeBox,
            )
          : _build1DBarcodeLayout(
              cleanBarcode: cleanBarcode,
              priceLabel: priceLabel,
              isEan: isEan,
              isCompact: isCompact,
              isLargeBox: isLargeBox,
            ),
    );
  }

  Widget _build1DBarcodeLayout({
    required String cleanBarcode,
    required String? priceLabel,
    required bool isEan,
    required bool isCompact,
    required bool isLargeBox,
  }) {
    if (isCompact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  partName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              if (priceLabel != null) ...[
                const SizedBox(width: 6),
                Text(
                  priceLabel,
                  style: const TextStyle(
                    fontFamily: 'Consolas',
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'OEM: ${oemCode.isNotEmpty ? oemCode : "-"}${location != null && location!.trim().isNotEmpty ? " • ${location!.trim()}" : ""}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontFamily: 'Consolas',
              fontWeight: FontWeight.w700,
              color: Color(0xFF334155),
            ),
          ),
          const SizedBox(height: 5),
          SizedBox(
            height: 24,
            width: double.infinity,
            child: CustomPaint(
              painter: _DeterministicBarcodeBarsPainter(cleanBarcode),
            ),
          ),
          const SizedBox(height: 2),
          Center(
            child: Text(
              cleanBarcode,
              style: const TextStyle(
                fontFamily: 'Consolas',
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      );
    }

    final metaParts = <String>[
      if (brand != null && brand!.trim().isNotEmpty) brand!.trim(),
      if (location != null && location!.trim().isNotEmpty)
        'Raf: ${location!.trim()}',
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              isLargeBox
                  ? 'ON-PAR OTOMOTİV YEDEK PARÇA'
                  : 'ON-PAR OTOMOTİV',
              style: TextStyle(
                fontFamily: 'Consolas',
                fontSize: isLargeBox ? 12 : 11,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
                color: const Color(0xFF0F172A),
              ),
            ),
            if (priceLabel != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFF0F172A), width: 1.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  priceLabel,
                  style: const TextStyle(
                    fontFamily: 'Consolas',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 5),
          child: Divider(height: 1, thickness: 1, color: Color(0xFF0F172A)),
        ),
        Text(
          partName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: isLargeBox ? 14 : 12.5,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF0F172A),
            height: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                'OEM: ${oemCode.isNotEmpty ? oemCode : "-"}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontFamily: 'Consolas',
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
            ),
            if (metaParts.isNotEmpty)
              Text(
                metaParts.join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
          ],
        ),
        if (isLargeBox) ...[
          const SizedBox(height: 3),
          Text(
            'Uyumlu Araçlar: ${compatibleVehicles.isNotEmpty ? compatibleVehicles : "Genel"}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF475569)),
          ),
        ],
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              SizedBox(
                height: isLargeBox ? 40 : 32,
                width: double.infinity,
                child: CustomPaint(
                  painter: _DeterministicBarcodeBarsPainter(cleanBarcode),
                ),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      cleanBarcode,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppColors.corporateNavy.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      isEan ? 'EAN-13' : 'CODE-128',
                      style: const TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQrLayout({
    required String cleanBarcode,
    required String? priceLabel,
    required bool isCompact,
    required bool isLargeBox,
  }) {
    final qrBoxSize = isCompact ? 50.0 : (isLargeBox ? 92.0 : 76.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isCompact) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'ON-PAR OTOMOTİV',
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                  color: Color(0xFF0F172A),
                ),
              ),
              if (priceLabel != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    border:
                        Border.all(color: const Color(0xFF0F172A), width: 1.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    priceLabel,
                    style: const TextStyle(
                      fontFamily: 'Consolas',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 5),
            child: Divider(height: 1, thickness: 1, color: Color(0xFF0F172A)),
          ),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    partName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isCompact ? 11 : 12.5,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF0F172A),
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'OEM: ${oemCode.isNotEmpty ? oemCode : "-"}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'Consolas',
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF334155),
                    ),
                  ),
                  if (isCompact && priceLabel != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      priceLabel,
                      style: const TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                  if (!isCompact) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Araç: ${compatibleVehicles.isNotEmpty ? compatibleVehicles : "Genel"}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF64748B),
                        height: 1.2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: qrBoxSize,
              height: qrBoxSize,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFCBD5E1), width: 1),
              ),
              child: Center(
                child: Icon(
                  Icons.qr_code_2_rounded,
                  size: qrBoxSize - 10,
                  color: const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Dot (203 DPI) yerleşimini ekranda ölçekli çizer: yazıcı çıktısıyla aynı satır sarma ve konumlar.
class DotLabelPreview extends StatelessWidget {
  const DotLabelPreview({super.key, required this.layout});

  final LabelLayout layout;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF0F172A);
    final c = layout.code;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF94A3B8), width: 1.2),
      ),
      padding: const EdgeInsets.all(4),
      child: AspectRatio(
        aspectRatio: layout.widthDots / layout.heightDots,
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: layout.widthDots.toDouble(),
            height: layout.heightDots.toDouble(),
            child: Stack(
              children: [
                for (final l in layout.lines)
                  Positioned(
                    left: l.x.toDouble(),
                    top: l.y.toDouble(),
                    child: Text(
                      l.text,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontFamily: 'Consolas',
                        fontFamilyFallback: const ['Courier New', 'monospace'],
                        fontSize: l.height * 0.92,
                        height: 1.0,
                        fontWeight: l.bold || l.font.id == '3'
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  ),
                Positioned(
                  left: c.x.toDouble(),
                  top: c.y.toDouble(),
                  child: c.isQr
                      ? SizedBox(
                          width: c.qrSize.toDouble(),
                          height: c.qrSize.toDouble(),
                          child: CustomPaint(
                            painter: _QrPlaceholderPainter(c.data, c.qrModules),
                          ),
                        )
                      : SizedBox(
                          width: (layout.widthDots - 2 * c.x).toDouble(),
                          height: (c.height + 30).toDouble(),
                          child: Column(
                            children: [
                              SizedBox(
                                height: c.height.toDouble(),
                                width: double.infinity,
                                child: CustomPaint(
                                  painter: _DeterministicBarcodeBarsPainter(c.data),
                                ),
                              ),
                              Text(
                                c.data,
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Önizleme için deterministik QR benzeri desen (konum işaretleri + veri modülleri).
class _QrPlaceholderPainter extends CustomPainter {
  const _QrPlaceholderPainter(this.data, this.modules);
  final String data;
  final int modules;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / modules;
    final paint = Paint()..color = const Color(0xFF0F172A);
    bool finder(int r, int c) {
      bool inBox(int r0, int c0) {
        final dr = r - r0, dc = c - c0;
        if (dr < 0 || dc < 0 || dr > 6 || dc > 6) return false;
        return dr == 0 || dr == 6 || dc == 0 || dc == 6 || (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4);
      }
      return inBox(0, 0) || inBox(0, modules - 7) || inBox(modules - 7, 0);
    }

    bool reserved(int r, int c) =>
        (r < 8 && c < 8) || (r < 8 && c >= modules - 8) || (r >= modules - 8 && c < 8);
    var seed = data.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff);
    for (var r = 0; r < modules; r++) {
      for (var c = 0; c < modules; c++) {
        bool on;
        if (reserved(r, c)) {
          on = finder(r, c);
        } else {
          seed = (seed * 1103515245 + 12345) & 0x7fffffff;
          on = (seed >> 16) & 1 == 1;
        }
        if (on) canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell, cell), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPlaceholderPainter old) =>
      old.data != data || old.modules != modules;
}

/// Önizleme ekranında gerçekçi Code128 bar deseni çizen hafif vektör ressamı
class _DeterministicBarcodeBarsPainter extends CustomPainter {
  final String data;
  const _DeterministicBarcodeBarsPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF0F172A)
      ..style = PaintingStyle.fill;

    final modules = <int>[2, 1, 1, 2, 1, 2];
    for (int i = 0; i < data.length; i++) {
      final code = data.codeUnitAt(i);
      modules.add((code % 3) + 1);
      modules.add(((code >> 2) % 2) + 1);
      modules.add(((code >> 4) % 3) + 1);
      modules.add(((code >> 1) % 2) + 1);
    }
    modules.addAll(const [2, 1, 2, 1, 1, 2]);

    final totalUnits = modules.fold<int>(0, (s, v) => s + v);
    if (totalUnits <= 0) return;

    final unitWidth = size.width / totalUnits;
    double x = 0;
    for (int i = 0; i < modules.length; i++) {
      final w = modules[i] * unitWidth;
      if (i.isEven) {
        canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), paint);
      }
      x += w;
    }
  }

  @override
  bool shouldRepaint(covariant _DeterministicBarcodeBarsPainter oldDelegate) {
    return oldDelegate.data != data;
  }
}
