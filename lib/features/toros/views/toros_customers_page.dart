import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/customer_quick_actions.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../spare_parts/providers/auth_provider.dart';
import '../models/service_customer_model.dart';
import '../providers/toros_provider.dart';
import 'toros_customer_detail_page.dart';

/// Toros Servis Müşterileri (Servis CRM) Tablosu
class TorosCustomersPage extends ConsumerStatefulWidget {
  const TorosCustomersPage({super.key});

  @override
  ConsumerState<TorosCustomersPage> createState() => _TorosCustomersPageState();
}

class _TorosCustomersPageState extends ConsumerState<TorosCustomersPage> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  final NumberFormat _currencyFormat = NumberFormat.currency(
    locale: 'tr_TR',
    symbol: '₺',
    decimalDigits: 2,
  );

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _callPhone(String? phone) async {
    if (phone == null || phone.trim().isEmpty) return;
    final clean = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final uri = Uri.parse('tel:$clean');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  void _showAddServiceCustomerModal() {
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final companyController = TextEditingController();
    final taxNoController = TextEditingController();
    final taxOfficeController = TextEditingController();
    final addressController = TextEditingController();
    final notesController = TextEditingController();
    String customerType = 'INDIVIDUAL';
    bool isSaving = false;

    InputDecoration dec(String label, IconData icon) => InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, size: 18),
        );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface(context),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              left: 20,
              right: 20,
              top: 18,
            ),
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Yeni Toros Servis Müşterisi',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    Divider(color: AppColors.border(context)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Bireysel'),
                          selected: customerType == 'INDIVIDUAL',
                          onSelected: (_) =>
                              setModalState(() => customerType = 'INDIVIDUAL'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('Şirket / Kurumsal'),
                          selected: customerType == 'COMPANY',
                          onSelected: (_) =>
                              setModalState(() => customerType = 'COMPANY'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: dec(
                        'Ad Soyad / Şirket Unvanı *',
                        Icons.person_outline,
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Ad Soyad zorunludur.'
                          : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration:
                          dec('Telefon Numarası', Icons.phone_outlined),
                    ),
                    if (customerType == 'COMPANY') ...[
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: companyController,
                        decoration:
                            dec('Firma / Filo Ünvanı', Icons.business_outlined),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: taxOfficeController,
                              decoration: dec(
                                'Vergi Dairesi',
                                Icons.account_balance_outlined,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: taxNoController,
                              decoration: dec(
                                'VKN / TCKN',
                                Icons.badge_outlined,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: addressController,
                      decoration: dec(
                        'Adres (Opsiyonel)',
                        Icons.location_on_outlined,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: notesController,
                      maxLines: 2,
                      decoration: dec(
                        'Müşteri Notu (Opsiyonel)',
                        Icons.notes_rounded,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton.icon(
                        onPressed: isSaving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) return;
                                setModalState(() => isSaving = true);
                                try {
                                  await ref
                                      .read(torosRepositoryProvider)
                                      .createServiceCustomer(
                                        fullName: nameController.text.trim(),
                                        phone: phoneController.text.trim(),
                                        customerType: customerType,
                                        companyName:
                                            companyController.text.trim(),
                                        taxNumber: taxNoController.text.trim(),
                                        taxOffice:
                                            taxOfficeController.text.trim(),
                                        address: addressController.text.trim(),
                                        notes: notesController.text.trim(),
                                      );
                                  ref.invalidate(serviceCustomersProvider);
                                  ref.invalidate(torosMetricsProvider);
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  if (mounted) {
                                    AppSnackBar.showSuccess(
                                      this.context,
                                      'Toros servis müşterisi kaydedildi.',
                                    );
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    AppSnackBar.showError(
                                      this.context,
                                      'Kaydedilemedi: ${DioErrorHandler.getErrorMessage(e)}',
                                    );
                                  }
                                } finally {
                                  if (ctx.mounted) {
                                    setModalState(() => isSaving = false);
                                  }
                                }
                              },
                        icon: isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.check_rounded, size: 18),
                        label: Text(
                          isSaving ? 'Kaydediliyor...' : 'Müşteriyi Kaydet',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _isPatron = ref.watch(authStateProvider)?.isAdmin ?? false;
    final filter = ref.watch(serviceCustomerFilterProvider);
    final customersAsync = ref.watch(serviceCustomersProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 860;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Servis Müşterileri (Toros CRM)'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () => ref.invalidate(serviceCustomersProvider),
          ),
          if (isWide)
            Padding(
              padding: const EdgeInsets.only(right: 14, left: 6),
              child: ElevatedButton.icon(
                onPressed: _showAddServiceCustomerModal,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.energeticOrange,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                label: const Text('Yeni Müşteri'),
              ),
            ),
        ],
      ),
      floatingActionButton: isWide
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AppColors.energeticOrange,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
              label: const Text('Yeni Müşteri'),
              onPressed: _showAddServiceCustomerModal,
            ),
      body: Column(
        children: [
          // Özet Şeridi
          customersAsync.maybeWhen(
            data: (list) {
              final totalReceivable = list.fold<double>(
                0.0,
                (sum, c) => sum + (c.balance > 0 ? c.balance : 0.0),
              );
              final corporateCount = list.where((c) => c.isCorporate).length;
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  border: Border(
                    bottom: BorderSide(color: AppColors.border(context)),
                  ),
                ),
                child: Row(
                  children: [
                    _summaryCell(
                      context,
                      'Toplam Müşteri',
                      '${list.length}',
                      AppColors.accentBlue,
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: AppColors.border(context),
                    ),
                    _summaryCell(
                      context,
                      'Kurumsal / Filo',
                      '$corporateCount',
                      AppColors.energeticOrange,
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: AppColors.border(context),
                    ),
                    _summaryCell(
                      context,
                      'Servis Alacağı',
                      _currencyFormat.format(totalReceivable),
                      AppColors.dangerRed,
                    ),
                  ],
                ),
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),

          // Arama ve Filtreler
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              border: Border(
                bottom: BorderSide(color: AppColors.border(context)),
              ),
            ),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textPrimary(context),
                    fontFeatures: ErpTheme.tabularFigures,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Ad Soyad, Telefon, Firma veya Plaka ile ara...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 17),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                              ref
                                  .read(serviceCustomerFilterProvider.notifier)
                                  .update((s) => s.copyWith(query: ''));
                            },
                          )
                        : null,
                  ),
                  onChanged: (v) {
                    setState(() {});
                    _searchDebounce?.cancel();
                    _searchDebounce =
                        Timer(const Duration(milliseconds: 320), () {
                      if (!mounted) return;
                      ref
                          .read(serviceCustomerFilterProvider.notifier)
                          .update((s) => s.copyWith(query: v.trim()));
                    });
                  },
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 32,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _filterPill(
                        context,
                        'Tümü',
                        filter.customerType == 'ALL' && !filter.onlyWithDebt,
                        () {
                          ref
                              .read(serviceCustomerFilterProvider.notifier)
                              .update(
                                (s) => s.copyWith(
                                  customerType: 'ALL',
                                  onlyWithDebt: false,
                                ),
                              );
                        },
                      ),
                      const SizedBox(width: 6),
                      _filterPill(
                        context,
                        'Bireysel',
                        filter.customerType == 'INDIVIDUAL',
                        () {
                          ref
                              .read(serviceCustomerFilterProvider.notifier)
                              .update(
                                (s) => s.copyWith(customerType: 'INDIVIDUAL'),
                              );
                        },
                      ),
                      const SizedBox(width: 6),
                      _filterPill(
                        context,
                        'Şirket / Filo',
                        filter.customerType == 'COMPANY',
                        () {
                          ref
                              .read(serviceCustomerFilterProvider.notifier)
                              .update(
                                (s) => s.copyWith(customerType: 'COMPANY'),
                              );
                        },
                      ),
                      const SizedBox(width: 6),
                      _filterPill(
                        context,
                        'Bakiyesi Olanlar',
                        filter.onlyWithDebt,
                        () {
                          ref
                              .read(serviceCustomerFilterProvider.notifier)
                              .update(
                                (s) => s.copyWith(onlyWithDebt: !s.onlyWithDebt),
                              );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: customersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => StateFeedbackWidget.error(
                error: err,
                onRetry: () => ref.invalidate(serviceCustomersProvider),
              ),
              data: (customers) {
                if (customers.isEmpty) {
                  return StateFeedbackWidget.empty(
                    icon: Icons.people_outline_rounded,
                    title: 'Servis Müşterisi Bulunamadı',
                    message:
                        'Yeni araç kabulünde veya "Yeni Müşteri" butonundan Toros servis müşterisi ekleyebilirsiniz.',
                  );
                }

                if (isWide) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: ErpDataTable<ServiceCustomer>(
                      items: customers,
                      onRowTap: (c) => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              TorosCustomerDetailPage(serviceCustomerId: c.id),
                        ),
                      ),
                      columns: [
                        const ErpTableColumn(
                          label: 'Müşteri / Firma Ünvanı',
                          flex: 3,
                        ),
                        const ErpTableColumn(label: 'Tip', fixedWidth: 108),
                        const ErpTableColumn(label: 'Telefon', fixedWidth: 138),
                        const ErpTableColumn(label: 'Kayıtlı Plakalar', flex: 3),
                        const ErpTableColumn(
                          label: 'Araç / Servis',
                          fixedWidth: 112,
                          alignment: Alignment.centerRight,
                        ),
                        const ErpTableColumn(
                          label: 'Servis Bakiyesi (₺)',
                          fixedWidth: 146,
                          alignment: Alignment.centerRight,
                        ),
                        if (_isPatron)
                          const ErpTableColumn(
                            label: 'İşlem',
                            fixedWidth: 92,
                            alignment: Alignment.centerRight,
                          ),
                      ],
                      rowBuilder: (ctx, c, _) {
                        final hasDebt = c.balance > 0.01;
                        return [
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    c.displayTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary(ctx),
                                    ),
                                  ),
                                ),
                                if (c.linkedOnparCustomerId != null) ...[
                                  const SizedBox(width: 6),
                                  const ErpStatusBadge(
                                    label: 'OnPar',
                                    color: AppColors.warningAmber,
                                    showDot: false,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          ErpStatusBadge(
                            label: c.isCorporate ? 'Kurumsal' : 'Bireysel',
                            color: c.isCorporate
                                ? AppColors.accentBlue
                                : AppColors.textMuted,
                            showDot: false,
                          ),
                          c.phone?.isNotEmpty == true
                              ? InkWell(
                                  onTap: () => _callPhone(c.phone),
                                  child: Text(
                                    c.phone!,
                                    style: ErpTheme.tabular(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.accentBlue,
                                    ),
                                  ),
                                )
                              : Text(
                                  '-',
                                  style: TextStyle(
                                    color: AppColors.textTertiary(ctx),
                                  ),
                                ),
                          c.plates.isEmpty
                              ? Text(
                                  '-',
                                  style: TextStyle(
                                    color: AppColors.textTertiary(ctx),
                                  ),
                                )
                              : Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: c.plates
                                      .take(2)
                                      .map(
                                        (pl) => ErpPlateBadge(
                                          plate: pl,
                                          compact: true,
                                        ),
                                      )
                                      .toList(),
                                ),
                          Text(
                            '${c.vehicleCount} / ${c.workOrderCount}',
                            style: ErpTheme.tabular(
                              fontSize: 12,
                              color: AppColors.textSecondary(ctx),
                            ),
                          ),
                          Text(
                            _currencyFormat.format(c.balance),
                            style: ErpTheme.tabular(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: hasDebt
                                  ? AppColors.dangerRed
                                  : AppColors.successGreen,
                            ),
                          ),
                          if (_isPatron) _rowActions(c),
                        ];
                      },
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 84),
                  itemCount: customers.length,
                  itemBuilder: (context, idx) =>
                      _buildCustomerCard(context, customers[idx]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCell(
    BuildContext context,
    String label,
    String value,
    Color dotColor,
  ) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textTertiary(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ErpTheme.tabular(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: AppColors.textPrimary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterPill(
    BuildContext context,
    String label,
    bool selected,
    VoidCallback onTap,
  ) {
    final isDark = AppColors.isDark(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? AppColors.energeticOrange : AppColors.corporateNavy)
              : AppColors.bg(context),
          borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
          border: Border.all(
            color: selected ? Colors.transparent : AppColors.border(context),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.white : AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }

  /// build() içinde ref.watch ile güncellenir (tembel ListView öğelerinde watch kullanılmaz).
  bool _isPatron = false;

  /// Patron: satır sonu hızlı Düzenle / Sil (arşivle).
  Widget _rowActions(ServiceCustomer c) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Düzenle',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.accentBlue),
          onPressed: () => _quickEdit(c),
        ),
        IconButton(
          tooltip: 'Sil (Arşivle)',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.dangerRed),
          onPressed: () => _quickDelete(c),
        ),
      ],
    );
  }

  Future<void> _quickEdit(ServiceCustomer c) async {
    final saved = await showCustomerQuickEditDialog(
      context,
      title: 'Servis Müşterisi Düzenle',
      showNotes: true,
      initial: CustomerQuickFormValues(
        name: c.fullName,
        phone: c.phone,
        companyName: c.companyName,
        taxNumber: c.taxNumber,
        taxOffice: c.taxOffice,
        address: c.address,
        notes: c.notes,
      ),
      onSave: (v) async {
        try {
          await ref.read(torosRepositoryProvider).updateServiceCustomer(
                c.id,
                fullName: v.name,
                phone: v.phone ?? '',
                companyName: v.companyName ?? '',
                taxNumber: v.taxNumber ?? '',
                taxOffice: v.taxOffice ?? '',
                address: v.address ?? '',
                notes: v.notes ?? '',
              );
        } catch (e) {
          throw Exception(DioErrorHandler.getErrorMessage(e));
        }
      },
    );
    if (!saved) return;
    ref.invalidate(serviceCustomersProvider);
    ref.invalidate(serviceCustomerDetailProvider(c.id));
    if (mounted) AppSnackBar.showSuccess(context, 'Müşteri güncellendi.');
  }

  Future<void> _quickDelete(ServiceCustomer c) async {
    final hasBalance = c.balance.abs() >= 0.005;
    final ok = await confirmCustomerQuickDelete(
      context,
      name: c.fullName,
      blockedReason: hasBalance
          ? '${_currencyFormat.format(c.balance)} açık cari bakiyesi var. Önce tahsilat/mahsup ile bakiyeyi kapatın.'
          : null,
      body: 'Servis geçmişi ve araç kayıtları korunur, müşteri listelerde görünmez.',
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(torosRepositoryProvider).deleteServiceCustomer(c.id);
      ref.invalidate(serviceCustomersProvider);
      if (mounted) AppSnackBar.showSuccess(context, '"${c.fullName}" arşivlendi.');
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Müşteri silinemedi: ${DioErrorHandler.getErrorMessage(e)}');
      }
    }
  }

  Widget _buildCustomerCard(BuildContext context, ServiceCustomer c) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TorosCustomerDetailPage(serviceCustomerId: c.id),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.displayTitle,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${c.phone ?? "Telefon yok"} • ${c.vehicleCount} Araç • ${c.workOrderCount} Servis',
                          style: ErpTheme.tabular(
                            fontSize: 12,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _currencyFormat.format(c.balance),
                    style: ErpTheme.tabular(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: c.balance > 0.01
                          ? AppColors.dangerRed
                          : AppColors.successGreen,
                    ),
                  ),
                  if (_isPatron) _rowActions(c),
                ],
              ),
              if (c.plates.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: c.plates
                      .take(4)
                      .map((pl) => ErpPlateBadge(plate: pl, compact: true))
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
