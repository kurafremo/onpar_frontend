import 'sale_record_model.dart';

/// Satış defteri sunucu filtresi. Tarihler TSİ takvim günüdür ve aralığa dahildir; boş alan = filtre yok.
class SalesHistoryFilter {
  final DateTime? startDate;
  final DateTime? endDate;
  final String plate;
  final String search;
  final String paymentMethod;

  const SalesHistoryFilter({
    this.startDate,
    this.endDate,
    this.plate = '',
    this.search = '',
    this.paymentMethod = '',
  });

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> toQuery() => {
        if (startDate != null) 'start_date': _day(startDate!),
        if (endDate != null) 'end_date': _day(endDate!),
        if (plate.isNotEmpty) 'plate': plate,
        if (search.isNotEmpty) 'search': search,
        if (paymentMethod.isNotEmpty) 'payment_method': paymentMethod,
      };
}

/// Filtreye uyan BÜTÜN kayıtların sunucu toplamı (sayfadaki satırların değil).
class SalesHistorySummary {
  final int saleCount;
  final double totalAmount;
  final double totalDiscount;

  const SalesHistorySummary({this.saleCount = 0, this.totalAmount = 0, this.totalDiscount = 0});

  factory SalesHistorySummary.fromJson(Map<String, dynamic> json) => SalesHistorySummary(
        saleCount: (json['sale_count'] as num?)?.toInt() ?? 0,
        totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0,
        totalDiscount: (json['total_discount'] as num?)?.toDouble() ?? 0,
      );
}

/// `GET /api/sales/history/paged` yanıtı.
class SalesHistoryPage {
  final List<SaleRecord> items;
  final int total;
  final int limit;
  final int offset;
  final bool hasMore;
  final SalesHistorySummary summary;

  const SalesHistoryPage({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
    required this.hasMore,
    required this.summary,
  });

  factory SalesHistoryPage.fromJson(Map<String, dynamic> json) => SalesHistoryPage(
        items: [
          for (final row in json['items'] as List)
            SaleRecord.fromJson(Map<String, dynamic>.from(row as Map)),
        ],
        total: (json['total'] as num).toInt(),
        limit: (json['limit'] as num).toInt(),
        offset: (json['offset'] as num).toInt(),
        hasMore: json['has_more'] == true,
        summary: SalesHistorySummary.fromJson(Map<String, dynamic>.from(json['summary'] as Map)),
      );
}
