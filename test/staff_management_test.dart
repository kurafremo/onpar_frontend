import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/constants/constants.dart';
import 'package:on_par/core/network/dio_client.dart';
import 'package:on_par/features/spare_parts/repositories/erp_admin_repository.dart';
import 'package:on_par/features/spare_parts/views/staff_page.dart';

class _FakeAdminRepository extends ErpAdminRepository {
  final staff = [
    const StaffMember(id: 1, username: 'patron1', role: 'patron', isActive: true),
    const StaffMember(id: 2, username: 'ahmet_usta', role: 'mechanic', isActive: true),
  ];

  @override
  Future<List<StaffMember>> getStaff() async => List.of(staff);

  @override
  Future<void> setStaffActive(int userId, bool isActive) async {
    final i = staff.indexWhere((s) => s.id == userId);
    final s = staff[i];
    staff[i] = StaffMember(id: s.id, username: s.username, role: s.role, isActive: isActive);
  }
}

void main() {
  testWidgets('Patron personeli listeler ve onayla pasife alır', (tester) async {
    final repo = _FakeAdminRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [erpAdminRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: StaffPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ahmet_usta'), findsOneWidget);
    expect(find.text('Yeni Personel'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Pasife Al').last);
    await tester.pumpAndSettle();
    expect(repo.staff[1].isActive, isTrue, reason: 'Onaydan önce değişmemeli');
    await tester.tap(find.widgetWithText(FilledButton, 'Pasife Al'));
    await tester.pumpAndSettle();

    expect(repo.staff[1].isActive, isFalse);
    expect(find.text('PASİF'), findsOneWidget);
    expect(find.text('Aktif Et'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  test('.env pakete girmez; API adresi varsayılana düşer', () {
    expect(File('pubspec.yaml').readAsStringSync(), isNot(contains('- .env')));
    if (!const bool.hasEnvironment('API_BASE_URL')) {
      expect(DioClient.getEffectiveBaseUrl(), ApiConstants.defaultBaseUrl);
    }
  });
}
