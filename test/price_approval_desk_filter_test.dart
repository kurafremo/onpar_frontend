import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/features/spare_parts/models/pending_approval_model.dart';

PendingPriceApproval _a(
  int id, {
  String status = 'PENDING',
  double market = 120,
  double current = 100,
  double change = 20,
  int? confidence,
  bool? outlier,
}) =>
    PendingPriceApproval.fromJson({
      'id': id,
      'spare_part_id': id,
      'part_name': 'P$id',
      'current_price': current,
      'market_price': market,
      'change_percentage': change,
      'status': status,
      'confidence_score': ?confidence,
      'is_outlier': ?outlier,
    });

void main() {
  final rows = [
    _a(1, confidence: 90),
    _a(2, confidence: 40),
    _a(3, market: 250, change: 150, confidence: 85, outlier: true),
    _a(4, status: 'NOT_FOUND', market: 0, change: 0),
    _a(5, status: 'ERROR', market: 0, change: 0),
    _a(6, market: 0, change: -100), // eski sunucudan gelmiş 0 TL PENDING
    _a(7, market: 170, change: 70), // bayraksız eski kayıt: sapma hesaplanır
  ];

  List<int> ids(ApprovalFilter f) => filterApprovals(rows, f).map((e) => e.id).toList();

  test('Filtreler: Tümü / Yüksek Güven / Yüksek Sapma / 0 TL-Hatalı / Bulunamadı', () {
    expect(ids(ApprovalFilter.all), [1, 2, 3, 4, 5, 6, 7]);
    expect(ids(ApprovalFilter.highConfidence), [1, 3]);
    expect(ids(ApprovalFilter.highDeviation), [3, 7]);
    expect(ids(ApprovalFilter.zeroOrError), [5, 6]);
    expect(ids(ApprovalFilter.notFound), [4]);
  });

  test('0 TL, Bulunamadı ve Hata kayıtları toplu onaya uygun değildir', () {
    final approvable = rows.where((e) => e.isApprovable).map((e) => e.id);
    expect(approvable, [1, 2, 3, 7]);
  });

  test('Yeni kanıt alanları ayrıştırılır, eski sunucuda null kalır', () {
    final a = PendingPriceApproval.fromJson({
      'id': 9,
      'part_name': 'X',
      'market_price': 100,
      'confidence_score': 81,
      'source_name': 'a.example',
      'raw_matched_title': 'Bosch balata',
      'vat_included': true,
      'fetched_at': '2026-12-17T10:00:00+00:00',
      'is_outlier': false,
      'match_type': 'EXACT',
    });
    expect(a.confidenceScore, 81);
    expect(a.sourceName, 'a.example');
    expect(a.rawMatchedTitle, 'Bosch balata');
    expect(a.vatIncluded, isTrue);
    expect(a.fetchedAt, isNotNull);
    expect(a.matchType, 'EXACT');
    final legacy = PendingPriceApproval.fromJson({'id': 1, 'part_name': 'Y'});
    expect(legacy.confidenceScore, isNull);
    expect(legacy.isOutlierFlag, isNull);
  });
}
