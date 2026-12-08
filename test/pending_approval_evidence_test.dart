import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/features/spare_parts/models/pending_approval_model.dart';

void main() {
  test('Fiyat onayı kanıt alanlarını (Min/Medyan/Max + kaynaklar) ayrıştırır', () {
    final a = PendingPriceApproval.fromJson({
      'id': 1,
      'spare_part_id': 7,
      'part_name': 'Yag Filtresi',
      'current_price': 100,
      'market_price': 120.5,
      'change_percentage': 20.5,
      'min_price': '110.00',
      'median_price': 120.5,
      'max_price': 135,
      'source_count': 3,
      'price_sources': [
        {'source_name': 'A', 'url': 'https://a.example/x', 'price': 110},
        {'source_name': 'B', 'url': 'https://b.example/y', 'price': 120.5},
      ],
      'tiers_used': ['SITES', 'GEMINI_GROUNDING'],
    });
    expect(a.hasEvidence, isTrue);
    expect(a.minPrice, 110.0);
    expect(a.maxPrice, 135.0);
    expect(a.priceSources.length, 2);
    expect(a.tiersUsed, ['SITES', 'GEMINI_GROUNDING']);
  });

  test('Eski sunucu yanıtı (kanıt alanı yok) kırılmaz', () {
    final a = PendingPriceApproval.fromJson({
      'id': 2,
      'spare_part_id': 3,
      'part_name': 'Balata',
      'current_price': 50,
      'market_price': 55,
      'source_site': 'GoogleShopping',
    });
    expect(a.hasEvidence, isFalse);
    expect(a.priceSources, isEmpty);
    expect(a.sourceCount, isNull);
  });
}
