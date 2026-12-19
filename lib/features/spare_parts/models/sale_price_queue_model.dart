/// Faz 3 — Satış Fiyatı Güncelleme Merkezi modelleri (backend: /api/sale-price-queue).
library;

import 'purchase_invoice_model.dart' show parseTrNumber;

double? _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
String? _s(Object? v) {
  final t = v?.toString().trim() ?? '';
  return t.isEmpty ? null : t;
}

final _thousandsOnly = RegExp(r'^\d{1,3}(\.\d{3})+$');

/// Fiyat kutusu: "1.234,50" → 1234.5, "1.250" → 1250 (binlik nokta), "12.5" → 12.5.
/// Boş, geçersiz veya 0 ise null.
double? parsePriceInput(String text) {
  final t = text.trim().replaceAll('₺', '').replaceAll(' ', '');
  final v = parseTrNumber(_thousandsOnly.hasMatch(t) ? t.replaceAll('.', '') : t);
  if (v == null) return null;
  final price = (v * 100).round() / 100;
  return price > 0 ? price : null;
}

/// Elle yazılmış fiyatı en yakın [step] TL katına yuvarlar; 0'a veya maliyetin altına indirmez
/// (backend `round_price` ile aynı kural).
double roundToStep(double price, int step, double? cost) {
  final rounded = (price / step + 1e-9).round() * step;
  if (rounded <= 0 || (cost != null && rounded < cost && cost <= price)) {
    return ((price / step - 1e-9).ceil() * step).toDouble();
  }
  return rounded.toDouble();
}

enum SaleQueueStatus {
  pending('PENDING', 'BEKLEYEN'),
  applied('APPLIED', 'ONAYLANAN'),
  dismissed('DISMISSED', 'KUYRUKTAN ÇIKARILAN');

  const SaleQueueStatus(this.code, this.label);
  final String code;
  final String label;
}

/// Bir ürünün satış fiyatı inceleme satırı. Maliyetler satış fiyatının KDV esasına çevrilmiş gelir.
class SaleQueueItem {
  const SaleQueueItem({
    required this.id,
    required this.name,
    this.brand,
    this.oemCode,
    this.category,
    this.stockQuantity = 0,
    this.source = 'INVOICE',
    this.invoiceId,
    this.invoiceNo,
    this.supplierName,
    this.oldCost,
    this.newCost,
    this.avgCost,
    this.unitCost,
    this.baseCostUsed = 'LAST',
    this.costChangePercent,
    this.recordedCost,
    this.costIncludesVat = true,
    this.vatRate = 20,
    this.currentSellPrice = 0,
    this.currentMarginPercent,
    this.marginAfterCostPercent,
    this.suggestedPrice,
    this.suggestionMode,
    this.categoryMarginPercent,
    this.categorySampleCount = 0,
    this.appliedPrice,
    this.isZeroPrice = false,
    this.isLossRisk = false,
    this.warnings = const [],
    this.reviewedAt,
  });

  final int id;
  final String name;
  final String? brand;
  final String? oemCode;
  final String? category;
  final int stockQuantity;
  final String source;
  final int? invoiceId;
  final String? invoiceNo;
  final String? supplierName;
  final double? oldCost;
  final double? newCost;
  final double? avgCost;

  /// Seçilen baz maliyet (Son Alış / Ortalama); marj ve zarar uyarısı buna göredir.
  final double? unitCost;
  final String baseCostUsed;
  final double? costChangePercent;
  final double? recordedCost;
  final bool costIncludesVat;
  final double vatRate;
  final double currentSellPrice;
  final double? currentMarginPercent;
  final double? marginAfterCostPercent;
  final double? suggestedPrice;
  final String? suggestionMode;
  final double? categoryMarginPercent;
  final int categorySampleCount;
  final double? appliedPrice;
  final bool isZeroPrice;
  final bool isLossRisk;
  final List<String> warnings;
  final DateTime? reviewedAt;

  String get suggestionLabel => switch (suggestionMode) {
        'KEEP_MARGIN' => 'mevcut marj',
        'FIXED' => 'sabit oran',
        'CATEGORY' => 'kategori marjı',
        'DEFAULT' => 'genel varsayılan',
        _ => '',
      };

  double? profitFor(double? price) => price == null || unitCost == null ? null : price - unitCost!;

  /// Kâr / maliyet (%).
  double? marginFor(double? price) {
    final profit = profitFor(price);
    return profit == null || unitCost! <= 0 ? null : profit / unitCost! * 100;
  }

  bool isBelowCost(double? price) => price != null && unitCost != null && price < unitCost!;

  factory SaleQueueItem.fromJson(Map<String, dynamic> j) => SaleQueueItem(
        id: _i(j['id']),
        name: _s(j['name']) ?? 'İsimsiz ürün',
        brand: _s(j['brand']),
        oemCode: _s(j['oem_code']),
        category: _s(j['category']),
        stockQuantity: _i(j['stock_quantity']),
        source: _s(j['source']) ?? 'INVOICE',
        invoiceId: j['invoice_id'] == null ? null : _i(j['invoice_id']),
        invoiceNo: _s(j['invoice_no']),
        supplierName: _s(j['supplier_name']),
        oldCost: _d(j['old_cost']),
        newCost: _d(j['new_cost']),
        avgCost: _d(j['avg_cost']),
        unitCost: _d(j['unit_cost']),
        baseCostUsed: _s(j['base_cost_used']) ?? 'LAST',
        costChangePercent: _d(j['cost_change_percent']),
        recordedCost: _d(j['recorded_cost']),
        costIncludesVat: j['cost_includes_vat'] != false,
        vatRate: _d(j['vat_rate']) ?? 20,
        currentSellPrice: _d(j['current_sell_price']) ?? 0,
        currentMarginPercent: _d(j['current_margin_percent']),
        marginAfterCostPercent: _d(j['margin_after_cost_percent']),
        suggestedPrice: _d(j['suggested_sale_price']),
        suggestionMode: _s(j['suggestion_mode']),
        categoryMarginPercent: _d(j['category_margin_percent']),
        categorySampleCount: _i(j['category_sample_count']),
        appliedPrice: _d(j['applied_sell_price']),
        isZeroPrice: j['is_zero_price'] == true,
        isLossRisk: j['is_loss_risk'] == true,
        warnings: [for (final w in j['warnings'] as List? ?? const []) '$w'],
        reviewedAt: DateTime.tryParse('${j['reviewed_at'] ?? ''}')?.toLocal(),
      );
}

class SaleQueueData {
  const SaleQueueData({
    this.items = const [],
    this.total = 0,
    this.salePriceIncludesVat = true,
    this.defaultMarginPercent = 30,
    this.minCategorySamples = 10,
  });

  final List<SaleQueueItem> items;
  final int total;
  final bool salePriceIncludesVat;
  final double defaultMarginPercent;
  final int minCategorySamples;

  factory SaleQueueData.fromJson(Map<String, dynamic> j) => SaleQueueData(
        items: [
          for (final e in j['items'] as List? ?? const [])
            SaleQueueItem.fromJson(Map<String, dynamic>.from(e as Map)),
        ],
        total: _i(j['total']),
        salePriceIncludesVat: j['sale_price_includes_vat'] != false,
        defaultMarginPercent: _d(j['default_margin_percent']) ?? 30,
        minCategorySamples: _i(j['min_category_samples']),
      );
}

/// Uygulanacak tek satır. [suggested] ekranda görünen öneridir (öğrenme günlüğü için).
class SalePriceChange {
  const SalePriceChange({required this.id, required this.price, this.suggested, this.mode});

  final int id;
  final double price;
  final double? suggested;
  final String? mode;

  Map<String, dynamic> toJson() => {
        'id': id,
        'new_sale_price': price.toStringAsFixed(2),
        if (suggested != null) 'suggested_sale_price': suggested!.toStringAsFixed(2),
        'suggestion_mode': ?mode,
      };
}
