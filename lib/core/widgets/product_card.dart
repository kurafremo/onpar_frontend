import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../constants/app_colors.dart';
import '../../features/spare_parts/models/spare_part_model.dart';

class ProductCard extends StatelessWidget {
  final SparePart part;
  final VoidCallback? onTap;
  final VoidCallback? onQuickSale;
  final bool showAdminPrice;

  const ProductCard({
    super.key,
    required this.part,
    this.onTap,
    this.onQuickSale,
    this.showAdminPrice = false,
  });

  @override
  Widget build(BuildContext context) {
    final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final bool isCritical = part.stockQuantity <= part.criticalStockLevel;
    final bool isOutOfStock = part.stockQuantity <= 0;
    final bool isLowStock = isCritical || isOutOfStock;
    final String brandText = (part.brand != null && part.brand!.trim().isNotEmpty)
        ? part.brand!
        : 'Belirtilmemiş';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isOutOfStock
              ? Colors.red.shade200
              : (isCritical ? Colors.amber.shade200 : const Color(0xFFE2E8F0)),
          width: isCritical ? 1.2 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Üst Kısım: Ürün Başlığı & Sağ Üstte Marka Chip Widget'ı
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      part.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.corporateNavy,
                        height: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Chip(
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    padding: EdgeInsets.zero,
                    backgroundColor: const Color(0xFFF1F5F9),
                    side: const BorderSide(color: Color(0xFFCBD5E1), width: 0.8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    avatar: const Icon(
                      Icons.branding_watermark_outlined,
                      size: 13,
                      color: AppColors.corporateNavy,
                    ),
                    label: Text(
                      brandText,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.corporateNavy,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Başlığın Altı: Gri tonlu küçük fontla Uyumlu Araçlar & OEM Kodu
              Row(
                children: [
                  const Icon(Icons.tag_rounded, size: 13, color: Color(0xFF94A3B8)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'OEM: ${(part.oemCode != null && part.oemCode!.trim().isNotEmpty) ? part.oemCode! : "Belirtilmemiş"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.directions_car_filled_outlined,
                      size: 13,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Uyumlu Araçlar: ${part.compatibleVehicles.isNotEmpty ? part.compatibleVehicles.join(", ") : "Belirtilmemiş"}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF64748B),
                        height: 1.25,
                      ),
                    ),
                  ),
                ],
              ),

              const Divider(height: 16, thickness: 0.6, color: Color(0xFFF1F5F9)),

              // Alt Kısım: Raf Konumu, Fiyat ve Kritik Stok Durumu
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Raf Konumu
                  Row(
                    children: [
                      const Icon(Icons.shelves, size: 14, color: Color(0xFF64748B)),
                      const SizedBox(width: 4),
                      Text(
                        (part.location != null && part.location!.trim().isNotEmpty)
                            ? 'Raf: ${part.location!}'
                            : 'Raf: Belirtilmemiş',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),

                  // Fiyat ve Kritik Stok (Kritik stok seviyesinin altındaysa kırmızı)
                  Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Row(
                            children: [
                              Text(
                                currencyFormat.format(part.sellPrice),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14.5,
                                  color: AppColors.corporateNavy,
                                ),
                              ),
                              if (showAdminPrice) ...[
                                const SizedBox(width: 6),
                                Text(
                                  'Alış: ${currencyFormat.format(part.buyPrice)}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isOutOfStock
                                ? 'Stok: 0 Adet (Tükendi)'
                                : (isCritical
                                    ? 'Stok: ${part.stockQuantity} Adet (Kritik)'
                                    : 'Stok: ${part.stockQuantity} Adet'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: isLowStock
                                  ? AppColors.dangerRed
                                  : const Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                      if (onQuickSale != null) ...[
                        const SizedBox(width: 6),
                        IconButton(
                          icon: const Icon(
                            Icons.flash_on_rounded,
                            color: Colors.amber,
                            size: 22,
                          ),
                          tooltip: 'Hızlı Satış Yap',
                          visualDensity: VisualDensity.compact,
                          onPressed: onQuickSale,
                        ),
                      ],
                    ],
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
