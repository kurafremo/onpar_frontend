import 'package:flutter/material.dart';

/// 40x58 mm Termal Barkod / Fiş Etiketi Strict (Katı) Tasarım Bileşeni
/// 
/// Düzen Kuralları:
/// - Üstte ortalı ve bold 'ON-PAR'
/// - Altında bir Row:
///   - Sol Taraf (Expanded): Parça Adı, OEM Kodu, Uyumlu Araçlar (maxLines: 2, TextOverflow.ellipsis)
///   - Sağ Taraf (Sabit 80x80): QR Kod alanı
/// Böylece uzun parça veya araç bilgisi olsa bile metinler ASLA QR kodun üzerine taşmaz.
class ThermalLabel40x58Widget extends StatelessWidget {
  final String partName;
  final String oemCode;
  final String compatibleVehicles;
  final String qrData;
  final VoidCallback? onPrintPdf;

  const ThermalLabel40x58Widget({
    super.key,
    required this.partName,
    required this.oemCode,
    required this.compatibleVehicles,
    required this.qrData,
    this.onPrintPdf,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0C000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Üstte ortalı ve bold 'ON-PAR'
          const Center(
            child: Text(
              'ON-PAR',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 15,
                fontWeight: FontWeight.w900,
                letterSpacing: 2.0,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
          const SizedBox(height: 8),

          // 2. Altına bir Row koy
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row'un sol tarafına (Expanded içine) Parça Adı, OEM Kodu ve Uyumlu Araçlar
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      partName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'OEM: ${oemCode.isNotEmpty ? oemCode : "-"}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(height: 4),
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
                ),
              ),
              const SizedBox(width: 10),

              // Row'un en sağ tarafına ise sabit 80x80 boyutunda QR kodu hizala
              Container(
                width: 80,
                height: 80,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFCBD5E1), width: 1),
                ),
                child: const Center(
                  child: Icon(
                    Icons.qr_code_2_rounded,
                    size: 70,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
