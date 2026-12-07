// lib/features/executive/models/executive_dashboard_model.dart

double _toDouble(dynamic value) {
  if (value == null) return 0.0;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString()) ?? 0.0;
}

int _toInt(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString()) ?? 0;
}

DateTime? _toDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  return DateTime.tryParse(value.toString());
}

class ExecutiveConsolidatedKpis {
  final double totalRevenue;
  final double onparRevenue;
  final double torosRevenue;
  final double torosKasaBalance;
  final double onparKasaBalance;
  final double totalCashBalance;
  final double onparPeriodCashRevenue;
  final double pendingVirmanTotal;
  final int pendingVirmanCount;
  final double settledVirmanTotal;
  final double settledTodayTotal;
  final double totalReceivables;
  final double totalSupplierPayables;
  final double netWorkingPosition;

  const ExecutiveConsolidatedKpis({
    required this.totalRevenue,
    required this.onparRevenue,
    required this.torosRevenue,
    required this.torosKasaBalance,
    this.onparKasaBalance = 0.0,
    this.totalCashBalance = 0.0,
    required this.onparPeriodCashRevenue,
    required this.pendingVirmanTotal,
    required this.pendingVirmanCount,
    required this.settledVirmanTotal,
    required this.settledTodayTotal,
    required this.totalReceivables,
    required this.totalSupplierPayables,
    required this.netWorkingPosition,
  });

  factory ExecutiveConsolidatedKpis.fromJson(Map<String, dynamic> json) {
    final torosKasa = _toDouble(json['toros_kasa_balance']);
    final onparKasa = _toDouble(json['onpar_kasa_balance']);
    return ExecutiveConsolidatedKpis(
      totalRevenue: _toDouble(json['total_revenue']),
      onparRevenue: _toDouble(json['onpar_revenue']),
      torosRevenue: _toDouble(json['toros_revenue']),
      torosKasaBalance: torosKasa,
      onparKasaBalance: onparKasa,
      totalCashBalance: json['total_cash_balance'] != null
          ? _toDouble(json['total_cash_balance'])
          : (torosKasa + onparKasa),
      onparPeriodCashRevenue: _toDouble(json['onpar_period_cash_revenue']),
      pendingVirmanTotal: _toDouble(json['pending_virman_total']),
      pendingVirmanCount: _toInt(json['pending_virman_count']),
      settledVirmanTotal: _toDouble(json['settled_virman_total']),
      settledTodayTotal: _toDouble(json['settled_today_total']),
      totalReceivables: _toDouble(json['total_receivables']),
      totalSupplierPayables: _toDouble(json['total_supplier_payables']),
      netWorkingPosition: _toDouble(json['net_working_position']),
    );
  }
}

class OnparExecutiveStats {
  final double periodRevenue;
  final double grossPeriodRevenue;
  final double internalVirmanRevenue;
  final int internalVirmanSalesCount;
  final double periodCashRevenue;
  final double periodCreditRevenue;
  final int periodSalesCount;
  final int periodItemsSold;
  final double estimatedGrossProfit;
  final int totalPartsCount;
  final int criticalStockCount;
  final int outOfStockCount;
  final int lowStockTotalCount;
  final double inventoryCostValue;
  final double inventoryRetailValue;
  final double customersReceivable;
  final double suppliersPayable;
  final int pendingPriceApprovalsCount;
  final int activeOpportunitiesCount;
  final Map<String, double> paymentBreakdown;

  const OnparExecutiveStats({
    required this.periodRevenue,
    this.grossPeriodRevenue = 0.0,
    this.internalVirmanRevenue = 0.0,
    this.internalVirmanSalesCount = 0,
    required this.periodCashRevenue,
    required this.periodCreditRevenue,
    required this.periodSalesCount,
    required this.periodItemsSold,
    required this.estimatedGrossProfit,
    required this.totalPartsCount,
    required this.criticalStockCount,
    required this.outOfStockCount,
    required this.lowStockTotalCount,
    required this.inventoryCostValue,
    required this.inventoryRetailValue,
    required this.customersReceivable,
    required this.suppliersPayable,
    required this.pendingPriceApprovalsCount,
    required this.activeOpportunitiesCount,
    required this.paymentBreakdown,
  });

  factory OnparExecutiveStats.fromJson(Map<String, dynamic> json) {
    final rawBreakdown = json['payment_breakdown'] as Map<String, dynamic>? ?? {};
    final breakdown = rawBreakdown.map((k, v) => MapEntry(k, _toDouble(v)));
    final crit = _toInt(json['critical_stock_count']);
    final zero = _toInt(json['out_of_stock_count']);
    final netRev = _toDouble(json['period_revenue']);
    final virmanRev = _toDouble(json['internal_virman_revenue']);
    return OnparExecutiveStats(
      periodRevenue: netRev,
      grossPeriodRevenue: json['gross_period_revenue'] != null
          ? _toDouble(json['gross_period_revenue'])
          : (netRev + virmanRev),
      internalVirmanRevenue: virmanRev,
      internalVirmanSalesCount: _toInt(json['internal_virman_sales_count']),
      periodCashRevenue: _toDouble(json['period_cash_revenue']),
      periodCreditRevenue: _toDouble(json['period_credit_revenue']),
      periodSalesCount: _toInt(json['period_sales_count']),
      periodItemsSold: _toInt(json['period_items_sold']),
      estimatedGrossProfit: _toDouble(json['estimated_gross_profit']),
      totalPartsCount: _toInt(json['total_parts_count']),
      criticalStockCount: crit,
      outOfStockCount: zero,
      lowStockTotalCount:
          json['low_stock_total_count'] != null ? _toInt(json['low_stock_total_count']) : (crit + zero),
      inventoryCostValue: _toDouble(json['inventory_cost_value']),
      inventoryRetailValue: _toDouble(json['inventory_retail_value']),
      customersReceivable: _toDouble(json['customers_receivable']),
      suppliersPayable: _toDouble(json['suppliers_payable']),
      pendingPriceApprovalsCount: _toInt(json['pending_price_approvals_count']),
      activeOpportunitiesCount: _toInt(json['active_opportunities_count']),
      paymentBreakdown: breakdown,
    );
  }
}

class TorosExecutiveStats {
  final double periodRevenue;
  final double periodPartsRevenue;
  final double periodLaborRevenue;
  final double periodCollectedAmount;
  final int closedOrdersCount;
  final int activeWorkOrdersCount;
  final int createdCount;
  final int diagnosticsCount;
  final int inProgressCount;
  final int awaitingPaymentCount;
  final int urgentActiveCount;
  final double awaitingPaymentAmount;
  final double torosKasaBalance;
  final double torosCustomersReceivable;
  final int torosCustomersCount;
  final int torosVehiclesCount;

  const TorosExecutiveStats({
    required this.periodRevenue,
    required this.periodPartsRevenue,
    required this.periodLaborRevenue,
    required this.periodCollectedAmount,
    required this.closedOrdersCount,
    required this.activeWorkOrdersCount,
    required this.createdCount,
    required this.diagnosticsCount,
    required this.inProgressCount,
    required this.awaitingPaymentCount,
    required this.urgentActiveCount,
    required this.awaitingPaymentAmount,
    required this.torosKasaBalance,
    required this.torosCustomersReceivable,
    required this.torosCustomersCount,
    required this.torosVehiclesCount,
  });

  factory TorosExecutiveStats.fromJson(Map<String, dynamic> json) {
    return TorosExecutiveStats(
      periodRevenue: _toDouble(json['period_revenue']),
      periodPartsRevenue: _toDouble(json['period_parts_revenue']),
      periodLaborRevenue: _toDouble(json['period_labor_revenue']),
      periodCollectedAmount: _toDouble(json['period_collected_amount']),
      closedOrdersCount: _toInt(json['closed_orders_count']),
      activeWorkOrdersCount: _toInt(json['active_work_orders_count']),
      createdCount: _toInt(json['created_count']),
      diagnosticsCount: _toInt(json['diagnostics_count']),
      inProgressCount: _toInt(json['in_progress_count']),
      awaitingPaymentCount: _toInt(json['awaiting_payment_count']),
      urgentActiveCount: _toInt(json['urgent_active_count']),
      awaitingPaymentAmount: _toDouble(json['awaiting_payment_amount']),
      torosKasaBalance: _toDouble(json['toros_kasa_balance']),
      torosCustomersReceivable: _toDouble(json['toros_customers_receivable']),
      torosCustomersCount: _toInt(json['toros_customers_count']),
      torosVehiclesCount: _toInt(json['toros_vehicles_count']),
    );
  }
}

class ExecutiveIntercompanyTxItem {
  final int id;
  final String sourceCompany;
  final String targetCompany;
  final String transactionType;
  final int? customerId;
  final String? customerName;
  final int? workOrderId;
  final String? workOrderNumber;
  final double amount;
  final String paymentMethod;
  final String status;
  final String? description;
  final String? createdByUsername;
  final String? settledByUsername;
  final DateTime? settledAt;
  final DateTime? createdAt;

  const ExecutiveIntercompanyTxItem({
    required this.id,
    required this.sourceCompany,
    required this.targetCompany,
    required this.transactionType,
    this.customerId,
    this.customerName,
    this.workOrderId,
    this.workOrderNumber,
    required this.amount,
    required this.paymentMethod,
    required this.status,
    this.description,
    this.createdByUsername,
    this.settledByUsername,
    this.settledAt,
    this.createdAt,
  });

  bool get isPending => status == 'PENDING_SETTLEMENT';
  bool get isTorosToOnpar => sourceCompany == 'TOROS' && targetCompany == 'ONPAR';

  factory ExecutiveIntercompanyTxItem.fromJson(Map<String, dynamic> json) {
    return ExecutiveIntercompanyTxItem(
      id: _toInt(json['id']),
      sourceCompany: json['source_company']?.toString() ?? 'TOROS',
      targetCompany: json['target_company']?.toString() ?? 'ONPAR',
      transactionType: json['transaction_type']?.toString() ?? '',
      customerId: json['customer_id'] != null ? _toInt(json['customer_id']) : null,
      customerName: json['customer_name']?.toString(),
      workOrderId: json['work_order_id'] != null ? _toInt(json['work_order_id']) : null,
      workOrderNumber: json['work_order_number']?.toString(),
      amount: _toDouble(json['amount']),
      paymentMethod: json['payment_method']?.toString() ?? 'Nakit',
      status: json['status']?.toString() ?? 'PENDING_SETTLEMENT',
      description: json['description']?.toString(),
      createdByUsername: json['created_by_username']?.toString(),
      settledByUsername: json['settled_by_username']?.toString(),
      settledAt: _toDate(json['settled_at']),
      createdAt: _toDate(json['created_at']),
    );
  }
}

class ExecutiveIntercompanySummary {
  final double torosKasaBalance;
  final double onparKasaBalance;
  final double totalCashBalance;
  final double pendingSettlementTotal;
  final int pendingSettlementCount;
  final double pendingTorosToOnparTotal;
  final double pendingOnparToTorosTotal;
  final double netPendingTorosToOnpar;
  final double settledTodayTotal;
  final double settledTotal;
  final double settledPeriodTotal;
  final double torosNetCashAfterVirman;
  final double onparNetCashAfterVirman;
  final List<ExecutiveIntercompanyTxItem> pendingTransactions;
  final List<ExecutiveIntercompanyTxItem> recentSettledTransactions;

  const ExecutiveIntercompanySummary({
    required this.torosKasaBalance,
    this.onparKasaBalance = 0.0,
    this.totalCashBalance = 0.0,
    required this.pendingSettlementTotal,
    required this.pendingSettlementCount,
    this.pendingTorosToOnparTotal = 0.0,
    this.pendingOnparToTorosTotal = 0.0,
    this.netPendingTorosToOnpar = 0.0,
    required this.settledTodayTotal,
    required this.settledTotal,
    required this.settledPeriodTotal,
    required this.torosNetCashAfterVirman,
    this.onparNetCashAfterVirman = 0.0,
    required this.pendingTransactions,
    required this.recentSettledTransactions,
  });

  factory ExecutiveIntercompanySummary.fromJson(Map<String, dynamic> json) {
    final pendingList = (json['pending_transactions'] as List<dynamic>? ?? [])
        .map((e) => ExecutiveIntercompanyTxItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final settledList = (json['recent_settled_transactions'] as List<dynamic>? ?? [])
        .map((e) => ExecutiveIntercompanyTxItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final torosKasa = _toDouble(json['toros_kasa_balance']);
    final onparKasa = _toDouble(json['onpar_kasa_balance']);
    final t2o = _toDouble(json['pending_toros_to_onpar_total']);
    final o2t = _toDouble(json['pending_onpar_to_toros_total']);
    return ExecutiveIntercompanySummary(
      torosKasaBalance: torosKasa,
      onparKasaBalance: onparKasa,
      totalCashBalance: json['total_cash_balance'] != null
          ? _toDouble(json['total_cash_balance'])
          : (torosKasa + onparKasa),
      pendingSettlementTotal: _toDouble(json['pending_settlement_total']),
      pendingSettlementCount: _toInt(json['pending_settlement_count']),
      pendingTorosToOnparTotal: t2o,
      pendingOnparToTorosTotal: o2t,
      netPendingTorosToOnpar: json['net_pending_toros_to_onpar'] != null
          ? _toDouble(json['net_pending_toros_to_onpar'])
          : (t2o - o2t),
      settledTodayTotal: _toDouble(json['settled_today_total']),
      settledTotal: _toDouble(json['settled_total']),
      settledPeriodTotal: _toDouble(json['settled_period_total']),
      torosNetCashAfterVirman: _toDouble(json['toros_net_cash_after_virman']),
      onparNetCashAfterVirman: json['onpar_net_cash_after_virman'] != null
          ? _toDouble(json['onpar_net_cash_after_virman'])
          : (onparKasa + t2o - o2t),
      pendingTransactions: pendingList,
      recentSettledTransactions: settledList,
    );
  }
}

class ExecutiveActivityItem {
  final int id;
  final String username;
  final String action;
  final String entity;
  final String? details;
  final DateTime? createdAt;

  const ExecutiveActivityItem({
    required this.id,
    required this.username,
    required this.action,
    required this.entity,
    this.details,
    this.createdAt,
  });

  factory ExecutiveActivityItem.fromJson(Map<String, dynamic> json) {
    return ExecutiveActivityItem(
      id: _toInt(json['id']),
      username: json['username']?.toString() ?? 'Sistem',
      action: json['action']?.toString() ?? '',
      entity: json['entity']?.toString() ?? '',
      details: json['details']?.toString(),
      createdAt: _toDate(json['created_at']),
    );
  }
}

class ExecutiveDashboardSummaryData {
  final String period;
  final DateTime generatedAt;
  final ExecutiveConsolidatedKpis consolidated;
  final OnparExecutiveStats onpar;
  final TorosExecutiveStats toros;
  final ExecutiveIntercompanySummary intercompany;
  final List<ExecutiveActivityItem> recentActivities;

  const ExecutiveDashboardSummaryData({
    required this.period,
    required this.generatedAt,
    required this.consolidated,
    required this.onpar,
    required this.toros,
    required this.intercompany,
    required this.recentActivities,
  });

  factory ExecutiveDashboardSummaryData.fromJson(Map<String, dynamic> json) {
    return ExecutiveDashboardSummaryData(
      period: json['period']?.toString() ?? 'today',
      generatedAt: _toDate(json['generated_at']) ?? DateTime.now(),
      consolidated: ExecutiveConsolidatedKpis.fromJson(
        json['consolidated'] as Map<String, dynamic>? ?? {},
      ),
      onpar: OnparExecutiveStats.fromJson(
        json['onpar'] as Map<String, dynamic>? ?? {},
      ),
      toros: TorosExecutiveStats.fromJson(
        json['toros'] as Map<String, dynamic>? ?? {},
      ),
      intercompany: ExecutiveIntercompanySummary.fromJson(
        json['intercompany'] as Map<String, dynamic>? ?? {},
      ),
      recentActivities: (json['recent_activities'] as List<dynamic>? ?? [])
          .map((e) => ExecutiveActivityItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

// =============================================================================
// GET /api/executive/charts/revenue?days=7|30 MODELLERİ
// =============================================================================

class RevenueChartPoint {
  final String date;
  final String label;
  final double torosTotal;
  final double onparTotal;
  final double combinedTotal;

  const RevenueChartPoint({
    required this.date,
    required this.label,
    required this.torosTotal,
    required this.onparTotal,
    required this.combinedTotal,
  });

  factory RevenueChartPoint.fromJson(Map<String, dynamic> json) {
    return RevenueChartPoint(
      date: json['date']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      torosTotal: _toDouble(json['toros_total']),
      onparTotal: _toDouble(json['onpar_total']),
      combinedTotal: _toDouble(json['combined_total']),
    );
  }
}

class ExecutiveRevenueChartData {
  final int days;
  final double torosPeriodTotal;
  final double onparPeriodTotal;
  final double combinedPeriodTotal;
  final List<RevenueChartPoint> points;

  const ExecutiveRevenueChartData({
    required this.days,
    required this.torosPeriodTotal,
    required this.onparPeriodTotal,
    required this.combinedPeriodTotal,
    required this.points,
  });

  factory ExecutiveRevenueChartData.fromJson(Map<String, dynamic> json) {
    return ExecutiveRevenueChartData(
      days: _toInt(json['days']),
      torosPeriodTotal: _toDouble(json['toros_period_total']),
      onparPeriodTotal: _toDouble(json['onpar_period_total']),
      combinedPeriodTotal: _toDouble(json['combined_period_total']),
      points: (json['points'] as List<dynamic>? ?? [])
          .map((e) => RevenueChartPoint.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

// =============================================================================
// GET /api/executive/alerts MODELLERİ
// =============================================================================

class AwaitingPaymentWorkOrderAlert {
  final int id;
  final String orderNumber;
  final String? plateNumber;
  final String? vehicleInfo;
  final String customerName;
  final String? customerPhone;
  final String priority;
  final String status;
  final double grandTotal;
  final double paidAmount;
  final double remainingAmount;
  final DateTime? createdAt;

  const AwaitingPaymentWorkOrderAlert({
    required this.id,
    required this.orderNumber,
    this.plateNumber,
    this.vehicleInfo,
    required this.customerName,
    this.customerPhone,
    required this.priority,
    required this.status,
    required this.grandTotal,
    required this.paidAmount,
    required this.remainingAmount,
    this.createdAt,
  });

  bool get isUrgent => priority.toUpperCase() == 'URGENT';

  factory AwaitingPaymentWorkOrderAlert.fromJson(Map<String, dynamic> json) {
    return AwaitingPaymentWorkOrderAlert(
      id: _toInt(json['id']),
      orderNumber: json['order_number']?.toString() ?? '',
      plateNumber: json['plate_number']?.toString(),
      vehicleInfo: json['vehicle_info']?.toString(),
      customerName: json['customer_name']?.toString() ?? 'Misafir Müşteri',
      customerPhone: json['customer_phone']?.toString(),
      priority: json['priority']?.toString() ?? 'NORMAL',
      status: json['status']?.toString() ?? 'AWAITING_PAYMENT',
      grandTotal: _toDouble(json['grand_total']),
      paidAmount: _toDouble(json['paid_amount']),
      remainingAmount: _toDouble(json['remaining_amount']),
      createdAt: _toDate(json['created_at']),
    );
  }
}

class CriticalStockPartAlert {
  final int id;
  final String name;
  final String? brand;
  final String? oemCode;
  final String? barcode;
  final int stockQuantity;
  final int minStockAlert;
  final double sellPrice;
  final double buyPrice;

  const CriticalStockPartAlert({
    required this.id,
    required this.name,
    this.brand,
    this.oemCode,
    this.barcode,
    required this.stockQuantity,
    required this.minStockAlert,
    required this.sellPrice,
    required this.buyPrice,
  });

  bool get isOutOfStock => stockQuantity <= 0;

  factory CriticalStockPartAlert.fromJson(Map<String, dynamic> json) {
    return CriticalStockPartAlert(
      id: _toInt(json['id']),
      name: json['name']?.toString() ?? '',
      brand: json['brand']?.toString(),
      oemCode: json['oem_code']?.toString(),
      barcode: json['barcode']?.toString(),
      stockQuantity: _toInt(json['stock_quantity']),
      minStockAlert: _toInt(json['min_stock_alert']),
      sellPrice: _toDouble(json['sell_price']),
      buyPrice: _toDouble(json['buy_price']),
    );
  }
}

class ExecutiveAlertsData {
  final DateTime generatedAt;
  final int pendingVirmansCount;
  final double pendingVirmansTotal;
  final int awaitingPaymentCount;
  final double awaitingPaymentTotal;
  final int criticalStockCount;
  final List<ExecutiveIntercompanyTxItem> pendingVirmans;
  final List<AwaitingPaymentWorkOrderAlert> awaitingPaymentWorkOrders;
  final List<CriticalStockPartAlert> criticalStockParts;

  const ExecutiveAlertsData({
    required this.generatedAt,
    required this.pendingVirmansCount,
    required this.pendingVirmansTotal,
    required this.awaitingPaymentCount,
    required this.awaitingPaymentTotal,
    required this.criticalStockCount,
    required this.pendingVirmans,
    required this.awaitingPaymentWorkOrders,
    required this.criticalStockParts,
  });

  factory ExecutiveAlertsData.fromJson(Map<String, dynamic> json) {
    return ExecutiveAlertsData(
      generatedAt: _toDate(json['generated_at']) ?? DateTime.now(),
      pendingVirmansCount: _toInt(json['pending_virmans_count']),
      pendingVirmansTotal: _toDouble(json['pending_virmans_total']),
      awaitingPaymentCount: _toInt(json['awaiting_payment_count']),
      awaitingPaymentTotal: _toDouble(json['awaiting_payment_total']),
      criticalStockCount: _toInt(json['critical_stock_count']),
      pendingVirmans: (json['pending_virmans'] as List<dynamic>? ?? [])
          .map((e) => ExecutiveIntercompanyTxItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      awaitingPaymentWorkOrders:
          (json['awaiting_payment_work_orders'] as List<dynamic>? ?? [])
              .map((e) => AwaitingPaymentWorkOrderAlert.fromJson(e as Map<String, dynamic>))
              .toList(),
      criticalStockParts: (json['critical_stock_parts'] as List<dynamic>? ?? [])
          .map((e) => CriticalStockPartAlert.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class BulkSettleResult {
  final String status;
  final int settledCount;
  final double settledTotal;
  final double torosKasaNewBalance;

  const BulkSettleResult({
    required this.status,
    required this.settledCount,
    required this.settledTotal,
    required this.torosKasaNewBalance,
  });

  factory BulkSettleResult.fromJson(Map<String, dynamic> json) {
    return BulkSettleResult(
      status: json['status']?.toString() ?? 'SUCCESS',
      settledCount: _toInt(json['settled_count']),
      settledTotal: _toDouble(json['settled_total']),
      torosKasaNewBalance: _toDouble(json['toros_kasa_new_balance']),
    );
  }
}
