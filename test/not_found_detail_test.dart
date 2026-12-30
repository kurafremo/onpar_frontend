import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:on_par/features/spare_parts/models/pending_approval_model.dart';
import 'package:on_par/features/spare_parts/providers/price_approvals_provider.dart';
import 'package:on_par/features/spare_parts/views/not_found_detail_dialog.dart';
import 'package:on_par/features/spare_parts/views/price_approvals_page.dart';

const _detail = {
  'reason_code': 'JUDGE_REJECTED_ALL',
  'reason': '2 ilan bulundu ama Hakem eledi',
  'judge_mode': 'LLM',
  'judge_summary': {'EXACT_MATCH': 0, 'MISMATCH': 2},
  'ladder': [
    {'step': 1, 'label': 'Marka + Normalize OEM', 'query': 'TRW 364067', 'candidates': 0},
    {'step': 3, 'label': 'Normalize OEM + Parça Tipi', 'query': '364067 rotil', 'candidates': 2, 'noise_filtered': 4},
  ],
  'domain_outcomes': {'a.com': 'LISTED', 'b.com': 'BLOCKED'},
  'anchor_rejected': [
    {'source_name': 'a.com', 'price': 9999.0, 'reason': 'Alış fiyatı çapası dışı'},
  ],
  'rejected_samples': [
    {'source_name': 'b.com', 'price': 100, 'label': 'MISMATCH', 'title': 'Üst Rotil', 'reason': 'Farklı araç'},
  ],
};

PendingPriceApproval _row(int id, String name, {Object? detail, String status = 'NOT_FOUND', double price = 0}) =>
    PendingPriceApproval.fromJson({
      'id': id,
      'spare_part_id': id,
      'part_name': name,
      'oem_code': 'K$id',
      'current_price': 100,
      'market_price': price,
      'status': status,
      'scan_detail': detail,
    });

class _FakeApprovals extends PendingApprovalsNotifier {
  @override
  Future<List<PendingPriceApproval>> build() async => [
        _row(1, 'Yeni Rotil', detail: _detail),
        _row(2, 'Eski Balata'),
        _row(3, 'Fiyatlı Filtre', status: 'PENDING', price: 120),
      ];
}

Future<void> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // Testin yer tutucu yazı tipi gerçeğinden çok geniştir; ölçek gerçek genişliğe yaklaştırır.
  tester.platformDispatcher.textScaleFactorTestValue = 0.6;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: [
      pendingApprovalsProvider.overrideWith(_FakeApprovals.new),
      agentStatusProvider.overrideWith(
          (ref) async => AgentStatusInfo(isRunning: false, pendingApprovalsCount: 0, activeOpportunitiesCount: 0)),
    ],
    child: const MaterialApp(home: PriceApprovalsPage()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  test('scan_detail yoksa, boşsa veya bozuksa null kalır', () {
    for (final raw in [null, <String, dynamic>{}, 'metin', <int>[]]) {
      expect(_row(1, 'X', detail: raw).scanDetail, isNull);
    }
  });

  testWidgets('Bulunamadı satırına tıklayınca teşhis penceresi açılır', (tester) async {
    await _pump(tester, const Size(1800, 1600));
    await tester.tap(find.text('Yeni Rotil'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    for (final text in [
      'JUDGE_REJECTED_ALL', '2 ilan bulundu ama Hakem eledi', 'Yapay zekâ hakemi', '2 ilan', //
      'TRW 364067', '0 aday', '364067 rotil', '2 aday', '4 alakasız ilan', //
      'Aramada listelendi', 'Erişimi engelledi', 'Alış fiyatı çapası dışı', '9.999,00', 'Üst Rotil', 'Farklı araç',
    ]) {
      expect(find.descendant(of: dialog, matching: find.textContaining(text)), findsWidgets, reason: text);
    }
    expect(find.text(legacyScanMessage), findsNothing);
    await tester.tap(find.text('Kapat'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });

  testWidgets('Neden? ikonu: eski taramada açıklama yazar', (tester) async {
    await _pump(tester, const Size(1800, 1600));
    expect(find.byTooltip('Neden?'), findsNWidgets(2)); // fiyatlı satırda yok
    await tester.tap(find.byTooltip('Neden?').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Eski Balata'), findsWidgets);
    expect(find.text(legacyScanMessage), findsOneWidget);
    expect(find.text('Arama adımları'), findsNothing);
  });

  testWidgets('fiyatlı satır ve satırdaki düğmeler teşhis penceresini açmaz', (tester) async {
    await _pump(tester, const Size(1800, 1600));
    await tester.tap(find.text('Fiyatlı Filtre'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('Yoksay').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Neden bulunamadı? •'), findsNothing);
  });

  testWidgets('dar ekranda kart da pencereyi açar ve taşmaz', (tester) async {
    await _pump(tester, const Size(600, 1600));
    await tester.tap(find.text('Yeni Rotil'));
    await tester.pumpAndSettle();
    expect(find.text('364067 rotil'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
