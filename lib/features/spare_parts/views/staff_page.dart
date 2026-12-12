import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../providers/auth_provider.dart';
import '../repositories/erp_admin_repository.dart';
import 'register_page.dart';

final staffListProvider = FutureProvider.autoDispose<List<StaffMember>>(
  (ref) => ref.read(erpAdminRepositoryProvider).getStaff(),
);

/// Patron: personel listesi, yeni personel ekleme, pasife alma / yeniden açma.
class StaffPage extends ConsumerStatefulWidget {
  const StaffPage({super.key});

  @override
  ConsumerState<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends ConsumerState<StaffPage> {
  final Set<int> _busy = {};

  Future<void> _addStaff() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const RegisterPage()),
    );
    if (created == true && mounted) ref.invalidate(staffListProvider);
  }

  Future<void> _toggle(StaffMember member) async {
    final activate = !member.isActive;
    if (!activate) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Personeli Pasife Al'),
          content: Text(
            '"${member.username}" sisteme giriş yapamayacak ve açık oturumu kapanacak. '
            'Geçmiş kayıtları silinmez; hesabı istediğiniz zaman yeniden açabilirsiniz.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Pasife Al'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _busy.add(member.id));
    try {
      await ref.read(erpAdminRepositoryProvider).setStaffActive(member.id, activate);
      ref.invalidate(staffListProvider);
      if (mounted) {
        AppSnackBar.showSuccess(
          context,
          activate ? '${member.username} yeniden aktif.' : '${member.username} pasife alındı.',
        );
      }
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, DioErrorHandler.getErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy.remove(member.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final staff = ref.watch(staffListProvider);
    final currentUsername = ref.watch(authStateProvider)?.username;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Personel Yönetimi'),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(staffListProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addStaff,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Yeni Personel'),
      ),
      body: staff.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(DioErrorHandler.getErrorMessage(e))),
        data: (members) => ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
          itemCount: members.length,
          separatorBuilder: (_, _) => const SizedBox(height: 6),
          itemBuilder: (_, i) {
            final m = members[i];
            final isSelf = m.username == currentUsername;
            return Card(
              child: ListTile(
                leading: Icon(
                  isManagerOrOwner(m.role)
                      ? Icons.admin_panel_settings_outlined
                      : Icons.badge_outlined,
                  color: m.isActive ? AppColors.accentBlue : AppColors.textMuted,
                ),
                title: Text(
                  isSelf ? '${m.username} (siz)' : m.username,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(AppUser(username: m.username, role: m.role).roleDisplayTitle),
                      ErpStatusBadge(
                        label: m.isActive ? 'AKTİF' : 'PASİF',
                        color: m.isActive ? AppColors.successGreen : AppColors.dangerRed,
                      ),
                    ],
                  ),
                ),
                trailing: isSelf
                    ? null
                    : OutlinedButton(
                        onPressed: _busy.contains(m.id) ? null : () => _toggle(m),
                        child: Text(m.isActive ? 'Pasife Al' : 'Aktif Et'),
                      ),
              ),
            );
          },
        ),
      ),
    );
  }
}
