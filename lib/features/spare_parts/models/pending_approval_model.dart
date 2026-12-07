class PendingPriceApproval {
  final int id;
  final int sparePartId;
  final String? oemCode;
  final String partName;
  final double currentPrice;
  final double marketPrice;
  final String priceType;
  final double changePercentage;
  final String? sourceSite;
  final String? sourceUrl;
  final String status;
  final String? note;
  final DateTime? createdAt;

  PendingPriceApproval({
    required this.id,
    required this.sparePartId,
    this.oemCode,
    required this.partName,
    required this.currentPrice,
    required this.marketPrice,
    required this.priceType,
    required this.changePercentage,
    this.sourceSite,
    this.sourceUrl,
    required this.status,
    this.note,
    this.createdAt,
  });

  factory PendingPriceApproval.fromJson(Map<String, dynamic> json) {
    return PendingPriceApproval(
      id: json['id'] as int? ?? 0,
      sparePartId: json['spare_part_id'] as int? ?? 0,
      oemCode: json['oem_code'] as String?,
      partName: json['part_name'] as String? ?? 'İsimsiz Parça',
      currentPrice: (json['current_price'] as num?)?.toDouble() ?? 0.0,
      marketPrice: (json['market_price'] as num?)?.toDouble() ?? 0.0,
      priceType: json['price_type'] as String? ?? 'buy',
      changePercentage: (json['change_percentage'] as num?)?.toDouble() ?? 0.0,
      sourceSite: json['source_site'] as String?,
      sourceUrl: json['source_url'] as String?,
      status: json['status'] as String? ?? 'PENDING',
      note: json['note'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}

class AgentStatusInfo {
  final bool isRunning;
  final String? lastRunTime;
  final String? lastSummary;
  final int pendingApprovalsCount;
  final int activeOpportunitiesCount;

  AgentStatusInfo({
    required this.isRunning,
    this.lastRunTime,
    this.lastSummary,
    required this.pendingApprovalsCount,
    required this.activeOpportunitiesCount,
  });

  factory AgentStatusInfo.fromJson(Map<String, dynamic> json) {
    return AgentStatusInfo(
      isRunning: json['is_running'] as bool? ?? false,
      lastRunTime: json['last_run_time'] as String?,
      lastSummary: json['last_summary'] as String?,
      pendingApprovalsCount: json['pending_approvals_count'] as int? ?? 0,
      activeOpportunitiesCount: json['active_opportunities_count'] as int? ?? 0,
    );
  }
}
