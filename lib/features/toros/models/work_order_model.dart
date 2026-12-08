import '../../../core/utils/turkish_text.dart';
class WorkOrderItem {
  final int id;
  final int workOrderId;
  final String itemType; // 'PART' veya 'LABOR'
  final int? sparePartId;
  final int? productId;
  final String description;
  final double quantity;
  final double unitPrice;
  final double totalPrice;
  final bool stockDeducted;
  final String? oemCode;
  final String? barcode;
  final DateTime? createdAt;

  /// Parça kaleminin birim alış maliyeti (zararına satış uyarısı için; opsiyonel).
  final double? unitCost;

  WorkOrderItem({
    required this.id,
    required this.workOrderId,
    required this.itemType,
    this.sparePartId,
    this.productId,
    required this.description,
    required this.quantity,
    required this.unitPrice,
    required this.totalPrice,
    required this.stockDeducted,
    this.oemCode,
    this.barcode,
    this.createdAt,
    this.unitCost,
  });

  factory WorkOrderItem.fromJson(Map<String, dynamic> json) {
    final resolvedPartId =
        (json['spare_part_id'] as int?) ?? (json['product_id'] as int?);
    return WorkOrderItem(
      id: json['id'] as int? ?? 0,
      workOrderId: json['work_order_id'] as int? ?? 0,
      itemType: json['item_type'] as String? ?? 'PART',
      sparePartId: resolvedPartId,
      productId: resolvedPartId,
      description: json['description'] as String? ?? '',
      quantity: (json['quantity'] as num?)?.toDouble() ?? 1.0,
      unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0.0,
      totalPrice: (json['total_price'] as num?)?.toDouble() ?? 0.0,
      stockDeducted: json['stock_deducted'] as bool? ?? false,
      oemCode: json['oem_code'] as String?,
      barcode: json['barcode'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      unitCost: (json['unit_cost'] as num?)?.toDouble(),
    );
  }
}

class WorkOrder {
  final int id;
  final String orderNumber;
  final int vehicleId;
  final String? vehiclePlate;
  final int? serviceCustomerId;
  final int? customerId;
  final int? linkedOnparCustomerId;
  final String? guestCustomerName;
  final String? guestCustomerPhone;
  final bool isGuestCustomer;

  final int? assignedMechanicId;
  final String status;
  final String priority; // NORMAL | URGENT

  // Faz 5.5 Profesyonel Araç Kabul Alanları
  final String serviceType;
  final String? fuelLevel;
  final String? deliveredBy;
  final String? deliveredByPhone;
  final DateTime? estimatedDeliveryDate;
  final double? estimatedCost;
  final String? intakeNotes;

  final String? complaints;
  final String? complaint;
  final String? diagnosis;
  final int? mileageIn;
  final double totalPartsAmount;
  final double totalLaborAmount;
  final double discountAmount;
  final double totalCost;
  final double grandTotal;

  // Ödeme Takibi
  final String paymentStatus; // UNPAID, PARTIAL, PAID, ON_ACCOUNT
  final double paidAmount;
  final double remainingAmount;

  final String? invoicePdfPath;
  final DateTime? closedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  // Düzleştirilmiş alanlar
  final String? plateNumber;
  final String? vehicleInfo;
  final String? customerName;
  final String? customerPhone;
  final double customerTorosBalance;
  final double customerOnparBalance;
  final String? mechanicName;
  final List<WorkOrderItem> items;

  /// Esnek fiyatlandırma ve bakım takibi (opsiyonel; eski sunucuda null).
  final int? nextServiceKm;
  final double? subtotalAmount;
  final double? partsCostAmount;

  WorkOrder({
    required this.id,
    required this.orderNumber,
    required this.vehicleId,
    this.vehiclePlate,
    this.serviceCustomerId,
    this.customerId,
    this.linkedOnparCustomerId,
    this.guestCustomerName,
    this.guestCustomerPhone,
    this.isGuestCustomer = false,
    this.assignedMechanicId,
    required this.status,
    this.priority = 'NORMAL',
    this.serviceType = 'ARIZA_ONARIM',
    this.fuelLevel,
    this.deliveredBy,
    this.deliveredByPhone,
    this.estimatedDeliveryDate,
    this.estimatedCost,
    this.intakeNotes,
    this.complaints,
    this.complaint,
    this.diagnosis,
    this.mileageIn,
    required this.totalPartsAmount,
    required this.totalLaborAmount,
    required this.discountAmount,
    required this.totalCost,
    required this.grandTotal,
    this.paymentStatus = 'UNPAID',
    this.paidAmount = 0.0,
    this.remainingAmount = 0.0,
    this.invoicePdfPath,
    this.closedAt,
    this.createdAt,
    this.updatedAt,
    this.plateNumber,
    this.vehicleInfo,
    this.customerName,
    this.customerPhone,
    this.customerTorosBalance = 0.0,
    this.customerOnparBalance = 0.0,
    this.mechanicName,
    this.items = const [],
    this.nextServiceKm,
    this.subtotalAmount,
    this.partsCostAmount,
  });

  /// İndirim öncesi ara toplam (sunucu göndermezse parça + işçilik).
  double get effectiveSubtotal =>
      subtotalAmount ?? (totalPartsAmount + totalLaborAmount);

  bool get isUrgent => priority.toUpperCase() == 'URGENT';

  /// Çapraz Kasa Virman (OnPar borç tahsilatı) yapılabilir mi?
  int? get effectiveOnparCustomerId => linkedOnparCustomerId ?? customerId;
  bool get hasOnparBridge => effectiveOnparCustomerId != null;

  factory WorkOrder.fromJson(Map<String, dynamic> json) {
    var rawItems = json['items'] as List<dynamic>? ?? [];
    List<WorkOrderItem> itemsList = rawItems
        .map((i) => WorkOrderItem.fromJson(i as Map<String, dynamic>))
        .toList();

    final resolvedPlate =
        (json['vehicle_plate'] as String?) ?? (json['plate_number'] as String?);
    final resolvedComplaint =
        (json['complaints'] as String?) ?? (json['complaint'] as String?);
    final resolvedGrandTotal =
        (json['total_cost'] as num?)?.toDouble() ??
        (json['grand_total'] as num?)?.toDouble() ??
        0.0;
    final paid = (json['paid_amount'] as num?)?.toDouble() ?? 0.0;
    final remaining = (json['remaining_amount'] as num?)?.toDouble() ??
        (resolvedGrandTotal - paid).clamp(0.0, double.infinity);

    final rawEstDate =
        json['estimated_delivery_at'] ?? json['estimated_delivery_date'];

    return WorkOrder(
      id: json['id'] as int? ?? 0,
      orderNumber: json['order_number'] as String? ?? '',
      vehicleId: json['vehicle_id'] as int? ?? 0,
      vehiclePlate: resolvedPlate,
      serviceCustomerId: (json['toros_customer_id'] as int?) ??
          (json['service_customer_id'] as int?),
      customerId: json['customer_id'] as int?,
      linkedOnparCustomerId: json['linked_onpar_customer_id'] as int?,
      guestCustomerName: json['guest_customer_name'] as String?,
      guestCustomerPhone: json['guest_customer_phone'] as String?,
      isGuestCustomer: json['is_guest_customer'] as bool? ?? false,
      assignedMechanicId: json['assigned_mechanic_id'] as int?,
      status: json['status'] as String? ?? 'CREATED',
      priority: json['priority'] as String? ?? 'NORMAL',
      serviceType: json['service_type'] as String? ?? 'ARIZA_ONARIM',
      fuelLevel: json['fuel_level'] as String?,
      deliveredBy: (json['delivered_by_name'] as String?) ??
          (json['delivered_by'] as String?),
      deliveredByPhone: json['delivered_by_phone'] as String?,
      estimatedDeliveryDate: rawEstDate != null
          ? DateTime.tryParse(rawEstDate.toString())
          : null,
      estimatedCost: (json['estimated_cost'] as num?)?.toDouble(),
      intakeNotes: json['intake_notes'] as String?,
      complaints: resolvedComplaint,
      complaint: resolvedComplaint,
      diagnosis: json['diagnosis'] as String?,
      mileageIn: json['mileage_in'] as int?,
      totalPartsAmount: (json['total_parts_amount'] as num?)?.toDouble() ?? 0.0,
      totalLaborAmount: (json['total_labor_amount'] as num?)?.toDouble() ?? 0.0,
      discountAmount: (json['discount_amount'] as num?)?.toDouble() ?? 0.0,
      totalCost: resolvedGrandTotal,
      grandTotal: resolvedGrandTotal,
      paymentStatus: json['payment_status'] as String? ?? 'UNPAID',
      paidAmount: paid,
      remainingAmount: remaining,
      invoicePdfPath: json['invoice_pdf_path'] as String?,
      closedAt: json['closed_at'] != null
          ? DateTime.tryParse(json['closed_at'].toString())
          : null,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
      plateNumber: resolvedPlate,
      vehicleInfo: json['vehicle_info'] == null
          ? null
          : TurkishText.vehicleTitle(json['vehicle_info'].toString()),
      customerName: json['customer_name'] as String?,
      customerPhone: json['customer_phone'] as String?,
      customerTorosBalance:
          (json['customer_toros_balance'] as num?)?.toDouble() ?? 0.0,
      customerOnparBalance:
          (json['customer_onpar_balance'] as num?)?.toDouble() ?? 0.0,
      mechanicName: json['mechanic_name'] as String?,
      items: itemsList,
      nextServiceKm: (json['next_service_km'] as num?)?.toInt(),
      subtotalAmount: (json['subtotal_amount'] as num?)?.toDouble(),
      partsCostAmount: (json['parts_cost_amount'] as num?)?.toDouble(),
    );
  }

  String get statusTitleTr {
    switch (status) {
      case 'CREATED':
        return 'Kabul Edildi';
      case 'DIAGNOSTICS':
        return 'Ekspertiz / Teşhis';
      case 'IN_PROGRESS':
        return 'Tamirde / İşlemde';
      case 'AWAITING_PAYMENT':
        return 'Ödeme & Teslimat Bekliyor';
      case 'CLOSED':
        return 'Teslim Edildi (Kapandı)';
      case 'CANCELLED':
        return 'İptal Edildi';
      default:
        return status;
    }
  }

  String get serviceTypeTitleTr {
    switch (serviceType.toUpperCase()) {
      case 'PERIYODIK_BAKIM':
        return 'Periyodik Bakım';
      case 'ARIZA_ONARIM':
        return 'Arıza / Onarım';
      case 'EKSPERTIZ':
        return 'Ekspertiz';
      case 'KAPORTA_BOYA':
        return 'Kaporta & Boya';
      case 'LASTIK_ROT':
        return 'Lastik / Rot';
      case 'DIGER':
        return 'Diğer';
      default:
        return serviceType;
    }
  }

  String get fuelLevelTitleTr {
    switch ((fuelLevel ?? '').toUpperCase()) {
      case 'EMPTY':
        return 'Boş';
      case 'QUARTER':
        return '1/4 (Çeyrek)';
      case 'HALF':
        return '1/2 (Yarım)';
      case 'THREE_QUARTER':
        return '3/4';
      case 'FULL':
        return 'Dolu';
      default:
        return fuelLevel ?? '-';
    }
  }

  String get paymentStatusTitleTr {
    switch (paymentStatus.toUpperCase()) {
      case 'PAID':
        return 'Ödendi';
      case 'PARTIAL':
        return 'Kısmi Ödendi';
      case 'ON_ACCOUNT':
        return 'Açık Hesap';
      case 'UNPAID':
      default:
        return 'Ödenmedi';
    }
  }
}

class TorosDashboardMetrics {
  final int activeWorkOrdersCount;
  final int inDiagnosticsCount;
  final int inProgressCount;
  final int awaitingPaymentCount;
  final int closedTodayCount;
  final double todayRevenue;
  final int criticalStockPartsCount;
  final double torosKasaBalance;
  final double pendingIntercompanyDebtToOnpar;
  final int serviceCustomersCount;
  final int vehiclesCount;

  TorosDashboardMetrics({
    required this.activeWorkOrdersCount,
    required this.inDiagnosticsCount,
    required this.inProgressCount,
    required this.awaitingPaymentCount,
    required this.closedTodayCount,
    required this.todayRevenue,
    required this.criticalStockPartsCount,
    this.torosKasaBalance = 0.0,
    this.pendingIntercompanyDebtToOnpar = 0.0,
    this.serviceCustomersCount = 0,
    this.vehiclesCount = 0,
  });

  factory TorosDashboardMetrics.fromJson(Map<String, dynamic> json) {
    return TorosDashboardMetrics(
      activeWorkOrdersCount: json['active_work_orders_count'] as int? ?? 0,
      inDiagnosticsCount: json['in_diagnostics_count'] as int? ?? 0,
      inProgressCount: json['in_progress_count'] as int? ?? 0,
      awaitingPaymentCount: json['awaiting_payment_count'] as int? ?? 0,
      closedTodayCount: json['closed_today_count'] as int? ?? 0,
      todayRevenue: (json['today_revenue'] as num?)?.toDouble() ?? 0.0,
      criticalStockPartsCount: json['critical_stock_parts_count'] as int? ?? 0,
      torosKasaBalance: (json['toros_kasa_balance'] as num?)?.toDouble() ?? 0.0,
      pendingIntercompanyDebtToOnpar:
          (json['pending_intercompany_debt_to_onpar'] as num?)?.toDouble() ??
          0.0,
      serviceCustomersCount: (json['toros_customers_count'] as int?) ??
          (json['service_customers_count'] as int?) ??
          0,
      vehiclesCount: (json['toros_vehicles_count'] as int?) ??
          (json['vehicles_count'] as int?) ??
          0,
    );
  }
}
