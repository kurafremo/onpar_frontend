/// Faz 2 — Alış faturası içe aktarma modelleri (backend: /api/purchase-invoices).
library;

double? _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
int? _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
String? _s(Object? v) {
  final t = v?.toString().trim() ?? '';
  return t.isEmpty ? null : t;
}

List<Map<String, dynamic>> _maps(Object? v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

/// API tarihi: YYYY-MM-DD (saat dilimi kayması olmadan).
String formatApiDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Türkçe sayı girişi: "1.234,56" → 1234.56, "12.5" → 12.5. Geçersiz veya negatifse null.
double? parseTrNumber(String text) {
  var t = text.trim().replaceAll('₺', '').replaceAll(' ', '');
  if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
  final v = double.tryParse(t);
  return v == null || !v.isFinite || v < 0 ? null : v;
}

/// "10+5" / "%10 + %5" → [10, 5]; boş → []; geçersiz → null.
List<double>? parseDiscounts(String text) {
  final rates = <double>[];
  for (final part in text.replaceAll('%', '').split('+')) {
    if (part.trim().isEmpty) continue;
    final v = parseTrNumber(part);
    if (v == null || v > 100) return null;
    if (v > 0) rates.add(v);
  }
  return rates.length > 5 ? null : rates;
}

/// Bir stok adedinin KDV hariç net alışı (yalnız ekran önizlemesi; kesin hesap sunucudadır).
double? previewNetUnitCost({
  required double? unitPrice,
  required List<double>? discounts,
  required int? packMultiplier,
}) {
  if (unitPrice == null || discounts == null || packMultiplier == null || packMultiplier < 1) return null;
  return discounts.fold(unitPrice, (v, r) => v * (100 - r) / 100) / packMultiplier;
}

enum InvoiceStatus {
  draft('DRAFT', 'ONAY BEKLİYOR'),
  approved('APPROVED', 'STOĞA İŞLENDİ'),
  rejected('REJECTED', 'REDDEDİLDİ'),
  reverted('REVERTED', 'GERİ ALINDI');

  const InvoiceStatus(this.code, this.label);
  final String code;
  final String label;

  static InvoiceStatus parse(Object? v) =>
      values.firstWhere((e) => e.code == v?.toString(), orElse: () => draft);
}

/// Aday ürün (eşleşmeyen veya aynı OEM'li birden çok marka).
class InvoiceCandidate {
  const InvoiceCandidate({required this.partId, required this.name, this.brand, this.oemCode});

  final int partId;
  final String name;
  final String? brand;
  final String? oemCode;

  String get label => [name, ?brand, ?oemCode].join(' • ');
}

class PurchaseInvoiceItem {
  const PurchaseInvoiceItem({
    required this.id,
    required this.lineNo,
    required this.rawName,
    this.supplierCode,
    this.brand,
    this.barcode,
    this.oemCode,
    this.quantity = 0,
    this.unit,
    this.packMultiplier = 1,
    this.unitPrice = 0,
    this.discountRates,
    this.vatRate = 20,
    this.netUnitCost,
    this.grossUnitCost,
    this.lineTotal,
    this.action,
    this.matchMethod,
    this.sparePartId,
    this.partName,
    this.partBrand,
    this.partStock,
    this.partBuyPrice,
    this.candidates = const [],
    this.newPartName,
    this.newPartCategory,
    this.stockAdded,
    this.warnings = const [],
    this.problems = const [],
  });

  final int id;
  final int lineNo;
  final String rawName;
  final String? supplierCode;
  final String? brand;
  final String? barcode;
  final String? oemCode;
  final double quantity;
  final String? unit;
  final int packMultiplier;
  final double unitPrice;
  final String? discountRates;
  final double vatRate;
  final double? netUnitCost;
  final double? grossUnitCost;
  final double? lineTotal;

  /// LINK | NEW | SKIP | null (karar bekliyor)
  final String? action;

  /// ALIAS | BARCODE | OEM | NAME | MANUAL
  final String? matchMethod;
  final int? sparePartId;
  final String? partName;
  final String? partBrand;
  final int? partStock;
  final double? partBuyPrice;
  final List<InvoiceCandidate> candidates;
  final String? newPartName;
  final String? newPartCategory;
  final int? stockAdded;
  final List<String> warnings;
  final List<String> problems;

  String? get matchLabel => switch (matchMethod) {
        'ALIAS' => 'Öğrenilmiş kod',
        'BARCODE' => 'Barkod',
        'OEM' => 'OEM',
        'NAME' => 'Ad benzerliği',
        'MANUAL' => 'Elle seçildi',
        _ => null,
      };

  factory PurchaseInvoiceItem.fromJson(Map<String, dynamic> j) => PurchaseInvoiceItem(
        id: _i(j['id']) ?? 0,
        lineNo: _i(j['line_no']) ?? 0,
        rawName: _s(j['raw_name']) ?? '-',
        supplierCode: _s(j['supplier_code']),
        brand: _s(j['brand']),
        barcode: _s(j['barcode']),
        oemCode: _s(j['oem_code']),
        quantity: _d(j['quantity']) ?? 0,
        unit: _s(j['unit']),
        packMultiplier: _i(j['pack_multiplier']) ?? 1,
        unitPrice: _d(j['unit_price']) ?? 0,
        discountRates: _s(j['discount_rates']),
        vatRate: _d(j['vat_rate']) ?? 20,
        netUnitCost: _d(j['net_unit_cost']),
        grossUnitCost: _d(j['gross_unit_cost']),
        lineTotal: _d(j['line_total']),
        action: _s(j['action']),
        matchMethod: _s(j['match_method']),
        sparePartId: _i(j['spare_part_id']),
        partName: _s(j['part_name']),
        partBrand: _s(j['part_brand']),
        partStock: _i(j['part_stock']),
        partBuyPrice: _d(j['part_buy_price']),
        candidates: [
          for (final c in _maps(j['candidates']))
            if (_i(c['part_id']) != null)
              InvoiceCandidate(
                partId: _i(c['part_id'])!,
                name: _s(c['name']) ?? '-',
                brand: _s(c['brand']),
                oemCode: _s(c['oem_code']),
              ),
        ],
        newPartName: _s(j['new_part_name']),
        newPartCategory: _s(j['new_part_category']),
        stockAdded: _i(j['stock_added']),
        warnings: [for (final w in _maps(j['warnings'])) _s(w['message']) ?? ''],
        problems: [if (j['problems'] is List) for (final p in j['problems'] as List) '$p'],
      );
}

class PurchaseInvoice {
  const PurchaseInvoice({
    required this.id,
    required this.status,
    this.sourceType = 'XML',
    this.supplierId,
    this.supplierName,
    this.parsedSupplierName,
    this.supplierTaxNumber,
    this.ettn,
    this.invoiceNo,
    this.invoiceDate,
    this.dueDate,
    this.currency = 'TRY',
    this.subtotal,
    this.vatTotal,
    this.payableTotal,
    this.debtAmount,
    this.confidence,
    this.fileName,
    this.createdAt,
    this.closeNote,
    this.costIncludesVat = true,
    this.warnings = const [],
    this.problems = const [],
    this.items = const [],
  });

  final int id;
  final InvoiceStatus status;

  /// XML | PDF | IMAGE
  final String sourceType;
  final int? supplierId;
  final String? supplierName;
  final String? parsedSupplierName;
  final String? supplierTaxNumber;
  final String? ettn;
  final String? invoiceNo;
  final DateTime? invoiceDate;
  final DateTime? dueDate;
  final String currency;
  final double? subtotal;
  final double? vatTotal;
  final double? payableTotal;
  final double? debtAmount;
  final int? confidence;
  final String? fileName;
  final DateTime? createdAt;
  final String? closeNote;
  final bool costIncludesVat;
  final List<String> warnings;
  final List<String> problems;
  final List<PurchaseInvoiceItem> items;

  bool get isDraft => status == InvoiceStatus.draft;

  int get warningCount => warnings.length + items.fold(0, (n, i) => n + i.warnings.length);
  int get problemCount => problems.length + items.fold(0, (n, i) => n + i.problems.length);

  factory PurchaseInvoice.fromJson(Map<String, dynamic> j) => PurchaseInvoice(
        id: _i(j['id']) ?? 0,
        status: InvoiceStatus.parse(j['status']),
        sourceType: _s(j['source_type']) ?? 'XML',
        supplierId: _i(j['supplier_id']),
        supplierName: _s(j['supplier_name']),
        parsedSupplierName: _s(j['parsed_supplier_name']),
        supplierTaxNumber: _s(j['supplier_tax_number']),
        ettn: _s(j['ettn']),
        invoiceNo: _s(j['invoice_no']),
        invoiceDate: DateTime.tryParse('${j['invoice_date']}'),
        dueDate: DateTime.tryParse('${j['due_date']}'),
        currency: _s(j['currency']) ?? 'TRY',
        subtotal: _d(j['subtotal']),
        vatTotal: _d(j['vat_total']),
        payableTotal: _d(j['payable_total']),
        debtAmount: _d(j['debt_amount']),
        confidence: _i(j['confidence']),
        fileName: _s(j['file_name']),
        createdAt: DateTime.tryParse('${j['created_at']}')?.toLocal(),
        closeNote: _s(j['close_note']),
        costIncludesVat: j['cost_includes_vat'] != false,
        warnings: [for (final w in _maps(j['warnings'])) _s(w['message']) ?? ''],
        problems: [if (j['problems'] is List) for (final p in j['problems'] as List) '$p'],
        items: [for (final i in _maps(j['items'])) PurchaseInvoiceItem.fromJson(i)],
      );
}

/// Aynı fatura (ETTN / dosya / tedarikçi + no + tarih) zaten yüklü.
class DuplicateInvoiceException implements Exception {
  const DuplicateInvoiceException(this.message, this.existingId);

  final String message;
  final int existingId;

  /// 409 gövdesi: {"detail": {"message", "code": "DUPLICATE_INVOICE", "existing_id"}}
  static DuplicateInvoiceException? tryParse(Object? body) {
    final detail = body is Map ? body['detail'] : null;
    if (detail is! Map || detail['code'] != 'DUPLICATE_INVOICE') return null;
    final id = _i(detail['existing_id']);
    return id == null ? null : DuplicateInvoiceException('${detail['message']}', id);
  }

  @override
  String toString() => message;
}

/// Ürünler satılmış: geri alma stoğu eksiye düşürür, açık teyit gerekir.
class NegativeStockException implements Exception {
  const NegativeStockException(this.message, this.parts);

  final String message;
  final List<String> parts;

  static NegativeStockException? tryParse(Object? body) {
    final detail = body is Map ? body['detail'] : null;
    if (detail is! Map || detail['code'] != 'NEGATIVE_STOCK') return null;
    return NegativeStockException(
      '${detail['message']}',
      [for (final c in _maps(detail['conflicts'])) '${c['reason']}'],
    );
  }

  @override
  String toString() => message;
}
