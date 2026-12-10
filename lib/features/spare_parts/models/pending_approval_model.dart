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

  /// Çok katmanlı fiyat ajanı kanıtları (eski sunucularda null gelir)
  final double? minPrice;
  final double? medianPrice;
  final double? maxPrice;
  final int? sourceCount;
  final List<Map<String, dynamic>> priceSources;
  final List<String> tiersUsed;

  bool get hasEvidence => (sourceCount ?? 0) > 0 && medianPrice != null;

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
    this.minPrice,
    this.medianPrice,
    this.maxPrice,
    this.sourceCount,
    this.priceSources = const [],
    this.tiersUsed = const [],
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
      minPrice: _toDouble(json['min_price']),
      medianPrice: _toDouble(json['median_price']),
      maxPrice: _toDouble(json['max_price']),
      sourceCount: (json['source_count'] as num?)?.toInt(),
      priceSources: (json['price_sources'] is List)
          ? (json['price_sources'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : const [],
      tiersUsed: (json['tiers_used'] is List)
          ? (json['tiers_used'] as List).map((e) => e.toString()).toList()
          : const [],
    );
  }

  static double? _toDouble(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }
}

class AgentStatusInfo {
  final bool isRunning;
  final String? lastRunTime;
  /// Son tarama özeti metni (backend `last_summary.message`).
  final String? lastSummary;

  /// Ürün bazlı "Neden bulunamadı?" teşhis satırları (backend `last_summary.scan_report`).
  final List<Map<String, dynamic>> scanReport;
  final int pendingApprovalsCount;
  final int activeOpportunitiesCount;

  AgentStatusInfo({
    required this.isRunning,
    this.lastRunTime,
    this.lastSummary,
    this.scanReport = const [],
    required this.pendingApprovalsCount,
    required this.activeOpportunitiesCount,
  });

  factory AgentStatusInfo.fromJson(Map<String, dynamic> json) {
    // Backend last_summary'yi sözlük döner; eski sürümler metin dönebilir. `as String?`
    // sözlükte TypeError fırlatıp durum ekranını kırıyordu.
    final rawSummary = json['last_summary'];
    String? summaryText;
    var report = const <Map<String, dynamic>>[];
    if (rawSummary is Map) {
      summaryText = rawSummary['message']?.toString();
      final r = rawSummary['scan_report'];
      if (r is List) {
        report = r.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } else if (rawSummary != null) {
      summaryText = rawSummary.toString();
    }
    return AgentStatusInfo(
      isRunning: json['is_running'] as bool? ?? false,
      lastRunTime: json['last_run_time']?.toString(),
      lastSummary: summaryText,
      scanReport: report,
      pendingApprovalsCount: json['pending_approvals_count'] as int? ?? 0,
      activeOpportunitiesCount: json['active_opportunities_count'] as int? ?? 0,
    );
  }
}
