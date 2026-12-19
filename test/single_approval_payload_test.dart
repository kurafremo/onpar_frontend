import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/features/spare_parts/providers/price_approvals_provider.dart';

void main() {
  test('Tekli onay varsayılan olarak alış ve satış fiyatını değiştirmez', () {
    final p = buildApprovalActionPayload(action: 'APPROVE');
    expect(p['action'], 'APPROVE');
    expect(p['update_buy_price'], isFalse);
    expect(p['apply_to_sell_price'], isFalse);
  });

  test('Marj koruma yalnız alış güncellemesiyle birlikte gönderilir', () {
    expect(
      buildApprovalActionPayload(action: 'APPROVE', applyToSellPrice: true)['apply_to_sell_price'],
      isFalse,
    );
    final p = buildApprovalActionPayload(
      action: 'APPROVE',
      updateBuyPrice: true,
      applyToSellPrice: true,
    );
    expect(p['update_buy_price'], isTrue);
    expect(p['apply_to_sell_price'], isTrue);
  });
}
