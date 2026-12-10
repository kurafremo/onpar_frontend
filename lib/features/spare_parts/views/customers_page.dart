// lib/features/spare_parts/views/customers_page.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/csv_export_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/customer_quick_actions.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/customer_model.dart';
import '../providers/auth_provider.dart';
import '../providers/customer_provider.dart';
import 'customer_detail_page.dart';

/// Patron: liste satırı sonundaki hızlı Düzenle / Sil aksiyonları.
class _CustomerRowActions extends ConsumerWidget {
  const _CustomerRowActions({required this.customer});

  final Customer customer;

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final c = customer;
    final saved = await showCustomerQuickEditDialog(
      context,
      title: 'Cari Düzenle',
      initial: CustomerQuickFormValues(
        name: c.name,
        phone: c.phone,
        companyName: c.companyName,
        taxNumber: c.taxNumber,
        taxOffice: c.taxOffice,
        address: c.address,
      ),
      onSave: (v) async {
        try {
          await ref.read(customerProvider.notifier).updateCustomer(
                c.id!,
                Customer(
                  id: c.id,
                  name: v.name,
                  companyName: v.companyName ?? '',
                  phone: v.phone ?? '',
                  taxNumber: v.taxNumber ?? '',
                  taxOffice: v.taxOffice ?? '',
                  address: v.address ?? '',
                  balance: c.balance,
                  notes: c.notes,
                ),
              );
        } catch (e) {
          throw Exception(DioErrorHandler.getErrorMessage(e));
        }
      },
    );
    if (saved && context.mounted) AppSnackBar.showSuccess(context, 'Cari güncellendi.');
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final c = customer;
    final hasBalance = c.balance.abs() >= 0.005;
    final ok = await confirmCustomerQuickDelete(
      context,
      name: c.name,
      blockedReason: hasBalance
          ? '${NumberFormat.currency(locale: 'tr_TR', symbol: '₺').format(c.balance)} açık cari bakiyesi var. '
              'Önce tahsilat/mahsup ile bakiyeyi kapatın.'
          : null,
      body: 'Geçmiş satış verileri bozulmaz ancak bu müşteri artık listede görünmez.',
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(customerProvider.notifier).deleteCustomer(c.id!);
      if (context.mounted) AppSnackBar.showSuccess(context, '"${c.name}" silindi.');
    } catch (e) {
      if (context.mounted) {
        AppSnackBar.showError(context, 'Silinemedi: ${DioErrorHandler.getErrorMessage(e)}');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (customer.id == null) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Düzenle',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.accentBlue),
          onPressed: () => _edit(context, ref),
        ),
        IconButton(
          tooltip: 'Sil',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.dangerRed),
          onPressed: () => _delete(context, ref),
        ),
      ],
    );
  }
}

class CustomersPage extends ConsumerWidget {
  const CustomersPage({super.key});

  void _showAddCustomerModal(BuildContext context, WidgetRef ref) {
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController();
    final companyController = TextEditingController();
    final phoneController = TextEditingController();
    final taxNumberController = TextEditingController();
    final taxOfficeController = TextEditingController();
    final addressController = TextEditingController();
    final notesController = TextEditingController();
    bool isLoading = false;

    InputDecoration fieldDec(String label, IconData icon) => InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, size: 18),
        );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface(context),
      builder: (context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 18,
                left: 20,
                right: 20,
                top: 18,
              ),
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Yeni Cari / Usta Ekle',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                      Divider(color: AppColors.border(context)),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: nameController,
                        decoration: fieldDec(
                          'Usta / Firma Adı *',
                          Icons.person_outline_rounded,
                        ),
                        validator: (val) => val == null || val.trim().isEmpty
                            ? 'İsim zorunludur'
                            : null,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: companyController,
                        decoration: fieldDec(
                          'Dükkan / Şirket Ünvanı (Opsiyonel)',
                          Icons.business_outlined,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: phoneController,
                        keyboardType: TextInputType.phone,
                        decoration: fieldDec('Telefon', Icons.phone_outlined),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: taxNumberController,
                              decoration: const InputDecoration(
                                labelText: 'Vergi No / TCKN',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: taxOfficeController,
                              decoration: const InputDecoration(
                                labelText: 'Vergi Dairesi',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: addressController,
                        decoration:
                            fieldDec('Adres', Icons.location_on_outlined),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: notesController,
                        maxLines: 2,
                        decoration:
                            fieldDec('Özel Notlar', Icons.notes_rounded),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton(
                          onPressed: isLoading
                              ? null
                              : () async {
                                  if (!formKey.currentState!.validate()) return;
                                  setState(() => isLoading = true);
                                  try {
                                    final newCustomer = Customer(
                                      name: nameController.text.trim(),
                                      companyName:
                                          companyController.text.trim(),
                                      phone: phoneController.text.trim(),
                                      taxNumber:
                                          taxNumberController.text.trim(),
                                      taxOffice:
                                          taxOfficeController.text.trim(),
                                      address: addressController.text.trim(),
                                      notes: notesController.text.trim(),
                                    );
                                    await ref
                                        .read(customerProvider.notifier)
                                        .addCustomer(newCustomer);
                                    if (context.mounted) {
                                      Navigator.pop(context);
                                      AppSnackBar.showSuccess(
                                        context,
                                        'Cari hesap başarıyla açıldı!',
                                      );
                                    }
                                  } catch (e) {
                                    if (context.mounted) {
                                      AppSnackBar.showError(
                                        context,
                                        'Hata: ${DioErrorHandler.getErrorMessage(e)}',
                                      );
                                    }
                                  } finally {
                                    if (context.mounted) {
                                      setState(() => isLoading = false);
                                    }
                                  }
                                },
                          child: isLoading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('CARİ HESABI KAYDET'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filteredCustomersAsync = ref.watch(filteredCustomersProvider);
    final searchQuery = ref.watch(customerSearchQueryProvider);
    final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final isWide = MediaQuery.sizeOf(context).width >= 860;
    final isPatron = ref.watch(authStateProvider)?.isAdmin ?? false;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Müşteri Carileri (Veresiye)'),
        actions: [
          filteredCustomersAsync.maybeWhen(
            data: (customers) {
              if (customers.isEmpty) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(
                  Icons.table_view_outlined,
                  color: AppColors.successGreen,
                ),
                tooltip: 'Excel / CSV Dışa Aktar',
                onPressed: () {
                  final headers = [
                    'Müşteri / Usta Adı',
                    'Firma Ünvanı',
                    'Telefon',
                    'Vergi No',
                    'OnPar Bakiye (TL)',
                    'Toros Bakiye (TL)',
                    'Toplam Cari Borç (TL)',
                  ];
                  final rows = customers.map((c) {
                    return [
                      c.name,
                      c.companyName ?? '',
                      c.phone ?? '',
                      c.taxNumber ?? '',
                      c.onparBalance.toStringAsFixed(2),
                      c.torosBalance.toStringAsFixed(2),
                      c.balance.toStringAsFixed(2),
                    ];
                  }).toList();
                  CsvExportService.exportAndNotify(
                    context,
                    baseFileName:
                        'OnPar_Musteri_Carileri_${DateFormat('yyyyMMdd').format(DateTime.now())}',
                    headers: headers,
                    rows: rows,
                  );
                },
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () => ref.invalidate(customerProvider),
          ),
          if (isWide)
            Padding(
              padding: const EdgeInsets.only(right: 14, left: 6),
              child: ElevatedButton.icon(
                onPressed: () => _showAddCustomerModal(context, ref),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.energeticOrange,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                label: const Text('Yeni Cari Ekle'),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              border: Border(
                bottom: BorderSide(color: AppColors.border(context)),
              ),
            ),
            child: TextField(
              onChanged: (value) => ref
                  .read(customerSearchQueryProvider.notifier)
                  .updateQuery(value),
              style: TextStyle(
                fontSize: 13.5,
                color: AppColors.textPrimary(context),
                fontFeatures: ErpTheme.tabularFigures,
              ),
              decoration: InputDecoration(
                hintText: 'Müşteri, Usta, Firma Ünvanı veya Telefon Ara...',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 17),
                        onPressed: () => ref
                            .read(customerSearchQueryProvider.notifier)
                            .updateQuery(''),
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: filteredCustomersAsync.when(
              data: (customers) {
                if (customers.isEmpty) {
                  return StateFeedbackWidget.empty(
                    icon: Icons.people_outline_rounded,
                    title: 'Kayıtlı Cari / Müşteri Bulunamadı',
                    message: 'Yeni bir cari hesap açarak başlayabilirsiniz.',
                    actionLabel: 'Yeni Cari Ekle',
                    actionIcon: Icons.person_add_alt_1_rounded,
                    onAction: () => _showAddCustomerModal(context, ref),
                  );
                }

                final totalReceivable = customers.fold<double>(
                  0,
                  (sum, c) => sum + (c.balance > 0 ? c.balance : 0),
                );
                final debtorCount =
                    customers.where((c) => c.balance > 0.01).length;

                if (isWide) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: ErpDataTable<Customer>(
                      items: customers,
                      onRowTap: (c) => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CustomerDetailPage(customer: c),
                        ),
                      ),
                      columns: [
                        const ErpTableColumn(label: 'Cari / Usta Adı', flex: 3),
                        const ErpTableColumn(label: 'Firma / Vergi Bilgisi', flex: 3),
                        const ErpTableColumn(label: 'Telefon', fixedWidth: 138),
                        const ErpTableColumn(
                          label: 'OnPar (₺)',
                          fixedWidth: 124,
                          alignment: Alignment.centerRight,
                        ),
                        const ErpTableColumn(
                          label: 'Toros (₺)',
                          fixedWidth: 124,
                          alignment: Alignment.centerRight,
                        ),
                        const ErpTableColumn(
                          label: 'Toplam Bakiye (₺)',
                          fixedWidth: 146,
                          alignment: Alignment.centerRight,
                        ),
                        const ErpTableColumn(
                          label: 'Durum',
                          fixedWidth: 112,
                          alignment: Alignment.centerRight,
                        ),
                        if (isPatron)
                          const ErpTableColumn(
                            label: 'İşlem',
                            fixedWidth: 92,
                            alignment: Alignment.centerRight,
                          ),
                      ],
                      rowBuilder: (ctx, c, _) {
                        final isDebt = c.balance > 0.01;
                        return [
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(
                              c.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary(ctx),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(
                              c.companyName?.isNotEmpty == true
                                  ? c.companyName!
                                  : (c.taxNumber?.isNotEmpty == true
                                      ? 'VKN: ${c.taxNumber}'
                                      : '-'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ErpTheme.tabular(
                                fontSize: 12,
                                color: AppColors.textSecondary(ctx),
                              ),
                            ),
                          ),
                          Text(
                            c.phone?.isNotEmpty == true ? c.phone! : '-',
                            style: ErpTheme.tabular(
                              fontSize: 12,
                              color: AppColors.textSecondary(ctx),
                            ),
                          ),
                          Text(
                            currencyFormat.format(c.onparBalance),
                            style: ErpTheme.tabular(
                              fontSize: 12.5,
                              color: AppColors.textSecondary(ctx),
                            ),
                          ),
                          Text(
                            currencyFormat.format(c.torosBalance),
                            style: ErpTheme.tabular(
                              fontSize: 12.5,
                              color: AppColors.textSecondary(ctx),
                            ),
                          ),
                          Text(
                            currencyFormat.format(c.balance),
                            style: ErpTheme.tabular(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: isDebt
                                  ? AppColors.dangerRed
                                  : AppColors.successGreen,
                            ),
                          ),
                          ErpStatusBadge(
                            label: isDebt ? 'Borçlu' : 'Kapalı',
                            color: isDebt
                                ? AppColors.dangerRed
                                : AppColors.successGreen,
                          ),
                          if (isPatron) _CustomerRowActions(customer: c),
                        ];
                      },
                      footer: Row(
                        children: [
                          Text(
                            'Toplam Cari: ${customers.length} • Açık Hesap: $debtorCount',
                            style: ErpTheme.tabular(
                              fontSize: 11.5,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Toplam Alacak: ${currencyFormat.format(totalReceivable)}',
                            style: ErpTheme.tabular(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.dangerRed,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(customerProvider),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 88),
                    itemCount: customers.length,
                    itemBuilder: (context, index) {
                      final customer = customers[index];
                      final isDebt = customer.balance > 0.01;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(ErpTheme.cardRadius),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  CustomerDetailPage(customer: customer),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceSubtle(context),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: AppColors.border(context),
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.person_outline_rounded,
                                    size: 18,
                                    color: AppColors.textSecondary(context),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        customer.name,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: AppColors.textPrimary(context),
                                        ),
                                      ),
                                      if (customer.companyName != null &&
                                          customer.companyName!.isNotEmpty)
                                        Text(
                                          customer.companyName!,
                                          style: TextStyle(
                                            color: AppColors.textTertiary(
                                              context,
                                            ),
                                            fontSize: 12,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      currencyFormat.format(customer.balance),
                                      style: ErpTheme.tabular(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                        color: isDebt
                                            ? AppColors.dangerRed
                                            : AppColors.successGreen,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    ErpStatusBadge(
                                      label: isDebt ? 'Borçlu' : 'Kapalı',
                                      color: isDebt
                                          ? AppColors.dangerRed
                                          : AppColors.successGreen,
                                    ),
                                  ],
                                ),
                                if (isPatron) _CustomerRowActions(customer: customer),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => StateFeedbackWidget.error(
                error: err,
                onRetry: () => ref.invalidate(customerProvider),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: isWide
          ? null
          : FloatingActionButton.extended(
              heroTag: 'customers_fab',
              onPressed: () => _showAddCustomerModal(context, ref),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
              label: const Text('Cari Ekle'),
            ),
    );
  }
}
