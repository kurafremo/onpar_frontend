import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../toros/providers/toros_provider.dart';
import '../providers/customer_provider.dart';
import '../providers/spare_part_provider.dart';
import '../repositories/erp_admin_repository.dart';

/// Arşiv filtre sekmeleri: (API entity, başlık, ikon)
const _archiveTabs = <(String, String, IconData)>[
  ('all', 'Tümü', Icons.inventory_outlined),
  ('parts', 'Ürünler', Icons.inventory_2_outlined),
  ('customers', 'OnPar Cari', Icons.people_outline),
  ('toros_customers', 'Servis Müşterileri', Icons.person_pin_outlined),
  ('vehicles', 'Araçlar', Icons.directions_car_outlined),
  ('work_orders', 'İş Emirleri', Icons.build_circle_outlined),
];

final archiveItemsProvider =
    FutureProvider.autoDispose.family<List<ArchiveItem>, String>((ref, entity) {
  return ref.read(erpAdminRepositoryProvider).getArchive(entity: entity);
});

/// Patron: Silinenler / Arşiv ekranı — tek tıkla "Geri Yükle".
class ArchivePage extends ConsumerStatefulWidget {
  const ArchivePage({super.key});

  @override
  ConsumerState<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends ConsumerState<ArchivePage> {
  String _entity = 'all';
  final Set<String> _busy = {};

  Future<void> _restore(ArchiveItem item) async {
    final key = '${item.entity}:${item.id}';
    if (_busy.contains(key)) return;
    setState(() => _busy.add(key));
    try {
      await ref.read(erpAdminRepositoryProvider).restoreArchived(item.entity, item.id);
      ref.invalidate(archiveItemsProvider);
      ref.invalidate(sparePartsProvider);
      ref.invalidate(customerProvider);
      ref.invalidate(serviceCustomersProvider);
      ref.invalidate(torosVehiclesProvider);
      ref.read(workOrdersProvider.notifier).refresh();
      if (mounted) {
        AppSnackBar.showSuccess(context, '${item.entityLabel} geri yüklendi: ${item.title}');
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Geri yüklenemedi: ${DioErrorHandler.getErrorMessage(e)}');
      }
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(archiveItemsProvider(_entity));
    final dateFmt = DateFormat('dd.MM.yyyy HH:mm', 'tr_TR');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Silinenler / Arşiv'),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(archiveItemsProvider(_entity)),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                for (final t in _archiveTabs)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: Icon(t.$3, size: 16),
                      label: Text(t.$2),
                      selected: _entity == t.$1,
                      onSelected: (_) => setState(() => _entity = t.$1),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(DioErrorHandler.getErrorMessage(e))),
              data: (items) {
                if (items.isEmpty) {
                  return const Center(child: Text('Arşivde kayıt yok.'));
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final it = items[i];
                    final busy = _busy.contains('${it.entity}:${it.id}');
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: AppColors.dangerRed.withValues(alpha: 0.1),
                          child: Icon(
                            _archiveTabs
                                .firstWhere(
                                  (t) => t.$1 == it.entity,
                                  orElse: () => _archiveTabs.first,
                                )
                                .$3,
                            color: AppColors.dangerRed,
                            size: 20,
                          ),
                        ),
                        title: Text(it.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          [
                            it.entityLabel,
                            if (it.subtitle != null && it.subtitle!.isNotEmpty) it.subtitle!,
                            if (it.deletedAt != null) 'Silinme: ${dateFmt.format(it.deletedAt!.toLocal())}',
                          ].join('  •  '),
                        ),
                        trailing: FilledButton.icon(
                          onPressed: busy ? null : () => _restore(it),
                          icon: busy
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.restore_rounded, size: 18),
                          label: const Text('Geri Yükle'),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Ayarlar: Personel Maksimum İndirim Limiti (%) ve "Belgede İskonto Satırını Göster".
class DiscountPolicyCard extends ConsumerStatefulWidget {
  const DiscountPolicyCard({super.key});

  @override
  ConsumerState<DiscountPolicyCard> createState() => _DiscountPolicyCardState();
}

class _DiscountPolicyCardState extends ConsumerState<DiscountPolicyCard> {
  final _limit = TextEditingController();
  bool _showDiscount = true;
  bool _loaded = false;
  bool _saving = false;

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final raw = _limit.text.trim().replaceAll(',', '.');
    final limit = raw.isEmpty ? null : double.tryParse(raw);
    if (raw.isNotEmpty && (limit == null || limit < 0 || limit > 100)) {
      AppSnackBar.showWarning(context, 'Limit 0 ile 100 arasında olmalı (boş = sınırsız).');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(erpAdminRepositoryProvider).updateDiscountPolicy(
            staffMaxDiscountPercent: limit,
            clearStaffLimit: limit == null,
            showDiscountOnDocuments: _showDiscount,
          );
      ref.invalidate(discountPolicyProvider);
      if (mounted) AppSnackBar.showSuccess(context, 'İskonto politikası kaydedildi.');
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, 'Kaydedilemedi: ${DioErrorHandler.getErrorMessage(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final policy = ref.watch(discountPolicyProvider);
    policy.whenData((p) {
      if (!_loaded) {
        _loaded = true;
        _limit.text = p.staffMaxDiscountPercent == null
            ? ''
            : p.staffMaxDiscountPercent!.toStringAsFixed(
                p.staffMaxDiscountPercent! % 1 == 0 ? 0 : 2,
              );
        _showDiscount = p.showDiscountOnDocuments;
      }
    });
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'İskonto & Fiyat Politikası',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _limit,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Personel Maksimum İndirim Limiti (%)',
                helperText: 'Boş = sınırsız. Patron/Yönetici bu limitten etkilenmez.',
                isDense: true,
                prefixIcon: Icon(Icons.percent_rounded, size: 18),
              ),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _showDiscount,
              title: const Text('Belgede İskonto Satırını Göster'),
              subtitle: const Text(
                'Kapalıysa fiş/servis formunda yalnız net tutarlar yazılır.',
                style: TextStyle(fontSize: 12),
              ),
              onChanged: (v) => setState(() => _showDiscount = v),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(_saving ? 'Kaydediliyor…' : 'Kaydet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
