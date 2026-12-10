import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/features/spare_parts/models/pending_approval_model.dart';
import 'package:on_par/features/spare_parts/views/price_research_report.dart';
import 'package:on_par/core/constants/app_colors.dart';

void main() {
  group('AgentStatusInfo.fromJson', () {
    test('last_summary sözlük olduğunda çökmez ve scan_report okunur', () {
      final info = AgentStatusInfo.fromJson({
        'is_running': false,
        'last_run_time': '2026-12-10T10:00:00Z',
        'last_summary': {
          'message': '26 parça incelendi.',
          'scan_report': [
            {'part_id': 7, 'name': 'Balata', 'match_type': 'NOT_FOUND', 'reason': 'OEM ve MPN boş'},
            {'part_id': 8, 'name': 'Filtre', 'match_type': 'EXACT', 'median': 250.0},
          ],
        },
        'pending_approvals_count': 3,
        'active_opportunities_count': 0,
      });
      expect(info.lastSummary, '26 parça incelendi.');
      expect(info.scanReport, hasLength(2));
      expect(info.scanReport.first['reason'], 'OEM ve MPN boş');
      expect(info.pendingApprovalsCount, 3);
    });

    test('eski metin özet ve boş özet desteklenir', () {
      expect(AgentStatusInfo.fromJson({'last_summary': 'eski'}).lastSummary, 'eski');
      final empty = AgentStatusInfo.fromJson({});
      expect(empty.lastSummary, isNull);
      expect(empty.scanReport, isEmpty);
      expect(empty.isRunning, isFalse);
    });
  });

  test('eşleşme tipi etiket ve renkleri', () {
    expect(matchTypeLabel('EXACT'), 'Birebir Eşleşme');
    expect(matchTypeLabel('EQUIVALENT'), 'Muadil Referans');
    expect(matchTypeLabel('SUPPLIER_LIST'), 'Toptancı Listesi');
    expect(matchTypeLabel(null), 'Bulunamadı');
    expect(matchTypeLabel('EXACT', 'Özel'), 'Özel');
    expect(matchTypeColor('EXACT'), AppColors.successGreen);
    expect(matchTypeColor('NOT_FOUND'), AppColors.warningAmber);
  });
}
