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

  /// Faz 1 kanıt alanları (eski sunucularda null gelir).
  final int? confidenceScore;
  final String? sourceName;
  final String? rawMatchedTitle;
  final bool? vatIncluded;
  final DateTime? fetchedAt;
  final bool? isOutlierFlag;
  final String? matchType;

  /// "Neden bulunamadı?" teşhisi; eski taramada ve eski sunucuda null gelir.
  final Map<String, dynamic>? scanDetail;

  bool get hasEvidence => (sourceCount ?? 0) > 0 && medianPrice != null;

  /// Fiyatı bulunamayan kayıt (onaylanamaz).
  bool get isNotFound => status == 'NOT_FOUND';

  /// Tarama hatası veya geçersiz (0 TL) öneri.
  bool get isZeroOrError =>
      status == 'ERROR' || (!isNotFound && marketPrice <= 0);

  /// Toplu onaya uygun: PENDING ve fiyatı > 0.
  bool get isApprovable => status == 'PENDING' && marketPrice > 0;

  /// ±%50'den büyük sapma. Sunucu bayrağı yoksa değişim oranından hesaplanır.
  bool get isOutlier =>
      isOutlierFlag ?? (currentPrice > 0 && changePercentage.abs() > 50);

  /// Yüksek güven: puan >= 75.
  bool get isHighConfidence => isApprovable && (confidenceScore ?? 0) >= 75;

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
    this.confidenceScore,
    this.sourceName,
    this.rawMatchedTitle,
    this.vatIncluded,
    this.fetchedAt,
    this.isOutlierFlag,
    this.matchType,
    this.scanDetail,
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
      confidenceScore: (json['confidence_score'] as num?)?.toInt(),
      sourceName: json['source_name'] as String?,
      rawMatchedTitle: json['raw_matched_title'] as String?,
      vatIncluded: json['vat_included'] as bool?,
      fetchedAt: json['fetched_at'] != null
          ? DateTime.tryParse(json['fetched_at'].toString())
          : null,
      isOutlierFlag: json['is_outlier'] as bool?,
      matchType: json['match_type'] as String?,
      scanDetail: switch (json['scan_detail']) {
        final Map m when m.isNotEmpty => Map<String, dynamic>.from(m),
        _ => null,
      },
    );
  }

  static double? _toDouble(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }
}

/// Fiyat Onay Masası filtreleri.
enum ApprovalFilter { all, highConfidence, highDeviation, zeroOrError, notFound }

extension ApprovalFilterLabel on ApprovalFilter {
  String get label => switch (this) {
        ApprovalFilter.all => 'Tümü',
        ApprovalFilter.highConfidence => 'Yüksek Güven',
        ApprovalFilter.highDeviation => 'Yüksek Sapma',
        ApprovalFilter.zeroOrError => '0 TL / Hatalı',
        ApprovalFilter.notFound => 'Bulunamadı',
      };

  bool matches(PendingPriceApproval a) => switch (this) {
        ApprovalFilter.all => true,
        ApprovalFilter.highConfidence => a.isHighConfidence,
        ApprovalFilter.highDeviation => a.isApprovable && a.isOutlier,
        ApprovalFilter.zeroOrError => a.isZeroOrError,
        ApprovalFilter.notFound => a.isNotFound,
      };
}

List<PendingPriceApproval> filterApprovals(
  List<PendingPriceApproval> items,
  ApprovalFilter filter,
) =>
    items.where(filter.matches).toList();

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
