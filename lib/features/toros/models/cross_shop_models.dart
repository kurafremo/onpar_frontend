import '../../../core/utils/turkish_text.dart';
import 'package:flutter/foundation.dart';

import 'work_order_model.dart';

/// `GET /api/sales/plate-suggestions` öğesi: geçmiş OnPar satışı veya Toros aracı.
@immutable
class PlateSuggestion {
  final String plate;
  final String displayPlate;
  final String source; // ONPAR_SALE | TOROS_VEHICLE
  final String? vehicleInfo;
  final String? customerName;
  final DateTime? lastSaleAt;
  final int saleCount;
  final bool hasActiveWorkOrder;
  final int? activeWorkOrderId;
  final String? activeWorkOrderNumber;

  const PlateSuggestion({
    required this.plate,
    required this.displayPlate,
    required this.source,
    this.vehicleInfo,
    this.customerName,
    this.lastSaleAt,
    this.saleCount = 0,
    this.hasActiveWorkOrder = false,
    this.activeWorkOrderId,
    this.activeWorkOrderNumber,
  });

  bool get isTorosVehicle => source == 'TOROS_VEHICLE';

  factory PlateSuggestion.fromJson(Map<String, dynamic> json) {
    final plate = json['plate']?.toString() ?? '';
    return PlateSuggestion(
      plate: plate,
      displayPlate: json['display_plate']?.toString() ?? plate,
      source: json['source']?.toString() ?? 'ONPAR_SALE',
      vehicleInfo: json['vehicle_info'] == null
          ? null
          : TurkishText.vehicleTitle(json['vehicle_info'].toString()),
      customerName: json['customer_name']?.toString(),
      lastSaleAt: json['last_sale_at'] != null
          ? DateTime.tryParse(json['last_sale_at'].toString())
          : null,
      saleCount: (json['sale_count'] as num?)?.toInt() ?? 0,
      hasActiveWorkOrder: json['has_active_work_order'] == true,
      activeWorkOrderId: (json['active_work_order_id'] as num?)?.toInt(),
      activeWorkOrderNumber: json['active_work_order_number']?.toString(),
    );
  }
}

/// `GET /api/toros/active-by-plate/{plate}` sonucu.
@immutable
class ActiveByPlateResult {
  final String plate;
  final String displayPlate;
  final bool vehicleRegistered;
  final bool hasActiveWorkOrder;
  final List<WorkOrder> activeWorkOrders;

  const ActiveByPlateResult({
    required this.plate,
    required this.displayPlate,
    required this.vehicleRegistered,
    required this.hasActiveWorkOrder,
    required this.activeWorkOrders,
  });

  WorkOrder? get primaryOrder =>
      activeWorkOrders.isNotEmpty ? activeWorkOrders.first : null;

  factory ActiveByPlateResult.fromJson(Map<String, dynamic> json) {
    final rawOrders = json['active_work_orders'] as List<dynamic>? ?? const [];
    final plate = json['plate']?.toString() ?? '';
    return ActiveByPlateResult(
      plate: plate,
      displayPlate: json['display_plate']?.toString() ?? plate,
      vehicleRegistered: json['vehicle_registered'] == true,
      hasActiveWorkOrder: json['has_active_work_order'] == true,
      activeWorkOrders: rawOrders
          .whereType<Map<String, dynamic>>()
          .map(WorkOrder.fromJson)
          .toList(),
    );
  }
}

/// İç transfer isteğinin tek kalemi.
@immutable
class PartTransferLine {
  final int sparePartId;
  final int quantity;
  final double? unitPrice;
  final String? description;

  const PartTransferLine({
    required this.sparePartId,
    required this.quantity,
    this.unitPrice,
    this.description,
  });

  Map<String, dynamic> toJson() => {
        'spare_part_id': sparePartId,
        'quantity': quantity,
        'unit_price': ?unitPrice,
        'description': ?description,
      };
}

/// `POST /api/toros/work-orders/{id}/transfer-parts` sonucu.
@immutable
class PartTransferResult {
  final int workOrderId;
  final String orderNumber;
  final String? vehiclePlate;
  final int transferredCount;
  final double transferredPartsTotal;
  final double transferredCostTotal;
  final double grandTotal;

  const PartTransferResult({
    required this.workOrderId,
    required this.orderNumber,
    this.vehiclePlate,
    required this.transferredCount,
    required this.transferredPartsTotal,
    required this.transferredCostTotal,
    required this.grandTotal,
  });

  factory PartTransferResult.fromJson(Map<String, dynamic> json) {
    return PartTransferResult(
      workOrderId: (json['work_order_id'] as num?)?.toInt() ?? 0,
      orderNumber: json['order_number']?.toString() ?? '',
      vehiclePlate: json['vehicle_plate']?.toString(),
      transferredCount: (json['transferred_count'] as num?)?.toInt() ?? 0,
      transferredPartsTotal:
          (json['transferred_parts_total'] as num?)?.toDouble() ?? 0,
      transferredCostTotal:
          (json['transferred_cost_total'] as num?)?.toDouble() ?? 0,
      grandTotal: (json['grand_total'] as num?)?.toDouble() ?? 0,
    );
  }
}
