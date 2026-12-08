import '../../../core/utils/turkish_text.dart';
import 'package:uuid/uuid.dart';

class SaleRecord {
  final String? id;
  final String clientTransactionId; // Çift Satışı Önleyen Benzersiz Idempotency Anahtarı
  final String partId;
  final String? partName;
  final int quantity;
  final double unitPrice;
  final double totalPrice;
  final String paymentMethod;
  final String saleType;
  final int? workOrderId;
  final String? workOrderNumber;
  final String? buyerName;
  final String? companyName;
  final String? vehiclePlate;
  final String? vehicleBrandModel;
  final String? vehicleInfo;
  final String? notes;
  final DateTime? createdAt;
  final int? customerId;

  /// Esnek fiyatlandırma (opsiyonel): katalog liste fiyatı, satır iskontosu, cariye yazılan kısım.
  final double? listUnitPrice;
  final double? discountAmount;
  final double? creditAmount;
  final double? unitBuyPrice;

  /// İstemci tarafı satır indirimi (sunucuya `line_discount_mode/value` olarak gider).
  final String? lineDiscountMode;
  final double? lineDiscountValue;
  final bool allowBelowCost;

  SaleRecord({
    this.id,
    String? clientTransactionId,
    required this.partId,
    this.partName,
    required this.quantity,
    required this.unitPrice,
    required this.totalPrice,
    this.paymentMethod = 'Nakit',
    this.saleType = 'RETAIL',
    this.workOrderId,
    this.workOrderNumber,
    this.buyerName,
    this.companyName,
    this.vehiclePlate,
    this.vehicleBrandModel,
    this.vehicleInfo,
    this.notes,
    this.createdAt,
    this.customerId,
    this.listUnitPrice,
    this.discountAmount,
    this.creditAmount,
    this.unitBuyPrice,
    this.lineDiscountMode,
    this.lineDiscountValue,
    this.allowBelowCost = false,
  }) : clientTransactionId = clientTransactionId ?? const Uuid().v4();

  bool get isTorosVirman =>
      saleType.toUpperCase() == 'TOROS_VIRMAN' ||
      paymentMethod.toUpperCase() == 'TOROS_VIRMAN' ||
      (notes != null && notes!.contains('[TOROS_VIRMAN]'));

  String get paymentMethodLabel =>
      isTorosVirman ? 'Toros Virman' : paymentMethod;

  static double _parseDouble(dynamic value, {double defaultValue = 0.0}) {
    if (value == null) return defaultValue;
    if (value is num) return value.toDouble();
    if (value is String) {
      final clean = value.replaceAll(',', '.').trim();
      return double.tryParse(clean) ?? defaultValue;
    }
    return defaultValue;
  }

  static int _parseInt(dynamic value, {int defaultValue = 1}) {
    if (value == null) return defaultValue;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      return int.tryParse(value.trim()) ??
          (double.tryParse(value.replaceAll(',', '.').trim())?.toInt() ?? defaultValue);
    }
    return defaultValue;
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is int) {
      return value > 10000000000
          ? DateTime.fromMillisecondsSinceEpoch(value)
          : DateTime.fromMillisecondsSinceEpoch(value * 1000);
    }
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  factory SaleRecord.fromJson(Map<String, dynamic> json) {
    final rawDate = json['sale_date'] ?? json['created_at'];
    final pId = (json['spare_part_id'] ?? json['part_id'])?.toString().trim() ?? '';
    final rawPartName = (json['part_name'] ?? json['name'] ?? json['product_name'])?.toString().trim();
    final rawTxId = json['client_transaction_id']?.toString().trim();
    final rawNote = (json['note'] ?? json['notes'])?.toString().trim();

    String? parsedBuyer = json['buyer_name']?.toString().trim();
    String? parsedPlate = json['vehicle_plate']?.toString().trim();
    String? parsedWoNumber = json['work_order_number']?.toString().trim();

    if (rawNote != null && rawNote.isNotEmpty) {
      if (parsedWoNumber == null || parsedWoNumber.isEmpty) {
        final woMatch = RegExp(r'İş Emri #([A-Za-z0-9\-_]+)').firstMatch(rawNote);
        if (woMatch != null) parsedWoNumber = woMatch.group(1);
      }
      if (parsedPlate == null || parsedPlate.isEmpty) {
        final plateMatch = RegExp(r'Plaka:\s*([^|]+)').firstMatch(rawNote);
        final pVal = plateMatch?.group(1)?.trim();
        if (pVal != null && pVal.isNotEmpty && pVal != '-') {
          parsedPlate = pVal;
        }
      }
      if (parsedBuyer == null || parsedBuyer.isEmpty) {
        final buyerMatch =
            RegExp(r'(?:Servis Müşterisi|Müşteri):\s*([^|]+)').firstMatch(rawNote);
        final bVal = buyerMatch?.group(1)?.trim();
        if (bVal != null && bVal.isNotEmpty) {
          parsedBuyer = bVal;
        }
      }
    }

    final rawPayMethod = json['payment_method']?.toString().trim() ?? 'Nakit';
    final rawSaleType = json['sale_type']?.toString().trim() ??
        (rawPayMethod.toUpperCase() == 'TOROS_VIRMAN' ? 'TOROS_VIRMAN' : 'RETAIL');

    return SaleRecord(
      id: json['id']?.toString(),
      clientTransactionId: (rawTxId != null && rawTxId.isNotEmpty) ? rawTxId : const Uuid().v4(),
      partId: pId,
      partName: (rawPartName != null && rawPartName.isNotEmpty) ? rawPartName : null,
      quantity: _parseInt(json['quantity'], defaultValue: 1),
      unitPrice: _parseDouble(json['unit_price'] ?? json['unitPrice']),
      totalPrice: _parseDouble(json['total_price'] ?? json['totalPrice']),
      paymentMethod: rawPayMethod,
      saleType: rawSaleType,
      workOrderId: json['work_order_id'] != null
          ? int.tryParse(json['work_order_id'].toString())
          : null,
      workOrderNumber:
          (parsedWoNumber != null && parsedWoNumber.isNotEmpty) ? parsedWoNumber : null,
      buyerName: (parsedBuyer != null && parsedBuyer.isNotEmpty) ? parsedBuyer : null,
      companyName: json['company_name']?.toString().trim(),
      vehiclePlate: (parsedPlate != null && parsedPlate.isNotEmpty) ? parsedPlate : null,
      vehicleBrandModel: json['vehicle_brand_model'] == null
          ? null
          : TurkishText.vehicleTitle(json['vehicle_brand_model'].toString()),
      vehicleInfo: json['vehicle_info']?.toString().trim(),
      notes: rawNote,
      createdAt: _parseDate(rawDate),
      customerId: json['customer_id'] != null ? int.tryParse(json['customer_id'].toString()) : null,
      listUnitPrice: json['list_unit_price'] == null ? null : _parseDouble(json['list_unit_price']),
      discountAmount: json['discount_amount'] == null ? null : _parseDouble(json['discount_amount']),
      creditAmount: json['credit_amount'] == null ? null : _parseDouble(json['credit_amount']),
      unitBuyPrice: json['unit_buy_price'] == null ? null : _parseDouble(json['unit_buy_price']),
    );
  }

  Map<String, dynamic> toJson() {
    final int parsedPartId = int.tryParse(partId) ?? 0;
    final noteCombined = [
      if (buyerName != null && buyerName!.isNotEmpty) 'Müşteri: $buyerName',
      if (vehiclePlate != null && vehiclePlate!.isNotEmpty) 'Plaka: $vehiclePlate',
      if (vehicleBrandModel != null && vehicleBrandModel!.isNotEmpty) 'Model: $vehicleBrandModel',
      if (notes != null && notes!.isNotEmpty) notes!,
    ].join(' | ');

    return {
      if (id != null) 'id': int.tryParse(id!),
      'spare_part_id': parsedPartId,
      'part_id': parsedPartId, // Geriye dönük uyumluluk
      'quantity': quantity,
      'unit_price': unitPrice,
      'total_price': totalPrice,
      'payment_method': paymentMethod,
      'note': noteCombined.isNotEmpty ? noteCombined : null,
      'notes': notes,
      'client_transaction_id': clientTransactionId,
      if (partName != null) 'part_name': partName,
      if (buyerName != null && buyerName!.isNotEmpty) 'buyer_name': buyerName,
      if (companyName != null && companyName!.isNotEmpty) 'company_name': companyName,
      if (vehiclePlate != null && vehiclePlate!.isNotEmpty) 'vehicle_plate': vehiclePlate,
      if (vehicleBrandModel != null && vehicleBrandModel!.isNotEmpty) 'vehicle_brand_model': vehicleBrandModel,
      if (customerId != null) 'customer_id': customerId,
      if (lineDiscountMode != null && (lineDiscountValue ?? 0) > 0) ...{
        'line_discount_mode': lineDiscountMode,
        'line_discount_value': lineDiscountValue,
      },
      if (allowBelowCost) 'allow_below_cost': true,
    };
  }
}
