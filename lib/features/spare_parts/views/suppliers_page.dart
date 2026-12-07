import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/csv_export_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../../core/network/dio_error_handler.dart';
import '../models/supplier_model.dart';
import '../providers/supplier_provider.dart';
import 'supplier_detail_page.dart';

class SuppliersPage extends ConsumerWidget {
  const SuppliersPage({super.key});

  static final currencyFormat =
      NumberFormat.currency(locale: 'tr_TR', symbol: '₺');

  Future<void> _makePhoneCall(BuildContext context, String phoneNumber) async {
    final cleanPhone = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');
    final Uri launchUri = Uri(scheme: 'tel', path: cleanPhone);
    if (await canLaunchUrl(launchUri)) {
      await launchUrl(launchUri);
    } else if (context.mounted) {
      AppSnackBar.showError(
        context,
        'Arama başlatılamadı. Numarayı kontrol edin.',
      );
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Supplier supplier,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'Tedarikçiyi Arşivle / Sil',
          style: TextStyle(color: AppColors.dangerRed),
        ),
        content: Text(
          '${supplier.name} adlı tedarikçiyi sistemden kaldırmak istediğinize emin misiniz?\n\nNot: Mevcut stoklar ve geçmiş cari hareketler korunacaktır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('İptal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sil / Arşivle'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await ref.read(supplierProvider.notifier).deleteSupplier(supplier.id!);
        if (context.mounted) {
          AppSnackBar.showSuccess(
            context,
            '${supplier.name} başarıyla arşivlendi.',
          );
        }
      } catch (e) {
        if (context.mounted) {
          AppSnackBar.showError(
            context,
            'Tedarikçi silinemedi: ${DioErrorHandler.getErrorMessage(e)}',
          );
        }
      }
    }
  }

  void _showSupplierModal(
    BuildContext context,
    WidgetRef ref, {
    Supplier? existingSupplier,
  }) {
    final formKey = GlobalKey<FormState>();
    final isEditing = existingSupplier != null;

    final nameController =
        TextEditingController(text: existingSupplier?.name ?? '');
    final contactController =
        TextEditingController(text: existingSupplier?.contactPerson ?? '');
    final phoneController =
        TextEditingController(text: existingSupplier?.phone ?? '');
    final emailController =
        TextEditingController(text: existingSupplier?.email ?? '');
    final addressController =
        TextEditingController(text: existingSupplier?.address ?? '');
    final taxNumberController =
        TextEditingController(text: existingSupplier?.taxNumber ?? '');
    final taxOfficeController =
        TextEditingController(text: existingSupplier?.taxOffice ?? '');
    final ibanController =
        TextEditingController(text: existingSupplier?.iban ?? '');
    final bankNameController =
        TextEditingController(text: existingSupplier?.bankName ?? '');
    final balanceController = TextEditingController(
      text: isEditing ? existingSupplier.balance.toString() : '',
    );
    final notesController =
        TextEditingController(text: existingSupplier?.notes ?? '');

    InputDecoration fieldDec(String label, IconData icon) => InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, size: 18),
        );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface(context),
      builder: (context) {
        bool isLoading = false;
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
                            isEditing
                                ? 'Tedarikçiyi Düzenle'
                                : 'Yeni Tedarikçi (Cari) Ekle',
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
                          'Firma / Toptancı Adı *',
                          Icons.business_outlined,
                        ),
                        validator: (val) => val == null || val.trim().isEmpty
                            ? 'Firma adı gereklidir'
                            : null,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: contactController,
                              decoration: fieldDec(
                                'İlgili Kişi',
                                Icons.person_outline,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: phoneController,
                              keyboardType: TextInputType.phone,
                              decoration:
                                  fieldDec('Telefon', Icons.phone_outlined),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: bankNameController,
                              decoration: fieldDec(
                                'Banka Adı',
                                Icons.account_balance_outlined,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: ibanController,
                              decoration: fieldDec(
                                'IBAN (TR...)',
                                Icons.credit_card_outlined,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: taxNumberController,
                              decoration: fieldDec(
                                'Vergi No (VKN)',
                                Icons.badge_outlined,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: taxOfficeController,
                              decoration: fieldDec(
                                'Vergi Dairesi',
                                Icons.location_city_outlined,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: emailController,
                              keyboardType: TextInputType.emailAddress,
                              decoration:
                                  fieldDec('E-Posta', Icons.email_outlined),
                            ),
                          ),
                          if (!isEditing) ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: balanceController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: fieldDec(
                                  'Açılış Borcu (₺)',
                                  Icons.payments_outlined,
                                ),
                              ),
                            ),
                          ],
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
                        decoration: fieldDec('Özel Notlar', Icons.notes_rounded),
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
                                    final double initBalance = double.tryParse(
                                          balanceController.text
                                              .trim()
                                              .replaceAll(',', '.'),
                                        ) ??
                                        (existingSupplier?.balance ?? 0.0);

                                    final supplierData = Supplier(
                                      id: existingSupplier?.id,
                                      name: nameController.text.trim(),
                                      contactPerson:
                                          contactController.text.trim().isEmpty
                                              ? null
                                              : contactController.text.trim(),
                                      phone: phoneController.text.trim().isEmpty
                                          ? null
                                          : phoneController.text.trim(),
                                      email: emailController.text.trim().isEmpty
                                          ? null
                                          : emailController.text.trim(),
                                      address:
                                          addressController.text.trim().isEmpty
                                              ? null
                                              : addressController.text.trim(),
                                      taxNumber: taxNumberController.text
                                              .trim()
                                              .isEmpty
                                          ? null
                                          : taxNumberController.text.trim(),
                                      taxOffice: taxOfficeController.text
                                              .trim()
                                              .isEmpty
                                          ? null
                                          : taxOfficeController.text.trim(),
                                      iban: ibanController.text.trim().isEmpty
                                          ? null
                                          : ibanController.text.trim(),
                                      bankName:
                                          bankNameController.text.trim().isEmpty
                                              ? null
                                              : bankNameController.text.trim(),
                                      balance: initBalance,
                                      notes: notesController.text.trim().isEmpty
                                          ? null
                                          : notesController.text.trim(),
                                    );

                                    if (isEditing) {
                                      await ref
                                          .read(supplierProvider.notifier)
                                          .updateSupplier(supplierData);
                                    } else {
                                      await ref
                                          .read(supplierProvider.notifier)
                                          .addSupplier(supplierData);
                                    }

                                    if (context.mounted) {
                                      Navigator.pop(context);
                                      AppSnackBar.showSuccess(
                                        context,
                                        isEditing
                                            ? 'Tedarikçi güncellendi!'
                                            : 'Tedarikçi kaydedildi!',
                                      );
                                    }
                                  } catch (e) {
                                    if (context.mounted) {
                                      AppSnackBar.showError(
                                        context,
                                        'İşlem başarısız: ${DioErrorHandler.getErrorMessage(e)}',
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
                              : Text(isEditing ? 'GÜNCELLE' : 'KAYDET'),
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
    final filteredSuppliersAsync = ref.watch(filteredSuppliersProvider);
    final searchQuery = ref.watch(supplierSearchQueryProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 860;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Tedarikçi Carileri'),
        actions: [
          filteredSuppliersAsync.maybeWhen(
            data: (suppliers) {
              if (suppliers.isEmpty) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(
                  Icons.table_view_outlined,
                  color: AppColors.successGreen,
                ),
                tooltip: 'Excel / CSV Dışa Aktar',
                onPressed: () {
                  final headers = [
                    'Tedarikçi Adı',
                    'Yetkili Kişi',
                    'Telefon',
                    'Vergi No',
                    'Banka',
                    'IBAN',
                    'Güncel Borç Bakiyesi (TL)',
                  ];
                  final rows = suppliers.map((s) {
                    return [
                      s.name,
                      s.contactPerson ?? '',
                      s.phone ?? '',
                      s.taxNumber ?? '',
                      s.bankName ?? '',
                      s.iban ?? '',
                      s.balance.toStringAsFixed(2),
                    ];
                  }).toList();
                  CsvExportService.exportAndNotify(
                    context,
                    baseFileName:
                        'OnPar_Tedarikci_Carileri_${DateFormat('yyyyMMdd').format(DateTime.now())}',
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
            onPressed: () => ref.invalidate(supplierProvider),
          ),
          if (isWide)
            Padding(
              padding: const EdgeInsets.only(right: 14, left: 6),
              child: ElevatedButton.icon(
                onPressed: () => _showSupplierModal(context, ref),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.energeticOrange,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.add_business_outlined, size: 17),
                label: const Text('Tedarikçi Ekle'),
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
                  .read(supplierSearchQueryProvider.notifier)
                  .updateQuery(value),
              style: TextStyle(
                fontSize: 13.5,
                color: AppColors.textPrimary(context),
                fontFeatures: ErpTheme.tabularFigures,
              ),
              decoration: InputDecoration(
                hintText: 'Tedarikçi Ara (Firma, Yetkili, Telefon, IBAN)...',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 17),
                        onPressed: () {
                          ref
                              .read(supplierSearchQueryProvider.notifier)
                              .updateQuery('');
                        },
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: filteredSuppliersAsync.when(
              data: (suppliers) {
                if (suppliers.isEmpty) {
                  if (searchQuery.isNotEmpty) {
                    return StateFeedbackWidget.empty(
                      icon: Icons.search_off_rounded,
                      title: 'Tedarikçi Bulunamadı',
                      message:
                          '"$searchQuery" aramasına uygun tedarikçi kaydı bulunamadı.',
                      actionLabel: 'Aramayı Temizle',
                      actionIcon: Icons.clear,
                      onAction: () => ref
                          .read(supplierSearchQueryProvider.notifier)
                          .updateQuery(''),
                    );
                  }
                  return StateFeedbackWidget.empty(
                    icon: Icons.local_shipping_outlined,
                    title: 'Tedarikçi Bulunmuyor',
                    message:
                        'Sisteme kayıtlı herhangi bir toptancı / tedarikçi yok.',
                    actionLabel: 'Yeni Tedarikçi Ekle',
                    actionIcon: Icons.add,
                    onAction: () => _showSupplierModal(context, ref),
                  );
                }

                final totalPayable = suppliers.fold<double>(
                  0,
                  (sum, s) => sum + (s.balance > 0 ? s.balance : 0),
                );

                if (isWide) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: ErpDataTable<Supplier>(
                      items: suppliers,
                      onRowTap: (s) => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => SupplierDetailPage(supplier: s),
                        ),
                      ),
                      columns: const [
                        ErpTableColumn(label: 'Tedarikçi Firma', flex: 3),
                        ErpTableColumn(label: 'Yetkili Kişi', flex: 2),
                        ErpTableColumn(label: 'Telefon', fixedWidth: 136),
                        ErpTableColumn(label: 'Banka / IBAN', flex: 3),
                        ErpTableColumn(
                          label: 'Durum',
                          fixedWidth: 112,
                          alignment: Alignment.centerRight,
                        ),
                        ErpTableColumn(
                          label: 'Bakiye (₺)',
                          fixedWidth: 140,
                          alignment: Alignment.centerRight,
                        ),
                        ErpTableColumn(
                          label: 'İşlem',
                          fixedWidth: 80,
                          alignment: Alignment.centerRight,
                        ),
                      ],
                      rowBuilder: (ctx, s, _) {
                        final hasDebt = s.balance > 0.01;
                        final hasCredit = s.balance < -0.01;
                        final statusColor = hasDebt
                            ? AppColors.dangerRed
                            : (hasCredit
                                ? AppColors.accentBlue
                                : AppColors.successGreen);
                        final statusLabel = hasDebt
                            ? 'Borçlu'
                            : (hasCredit ? 'Alacaklı' : 'Kapalı');

                        return [
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(
                              s.name,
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
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              s.contactPerson?.isNotEmpty == true
                                  ? s.contactPerson!
                                  : '-',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary(ctx),
                              ),
                            ),
                          ),
                          s.phone?.isNotEmpty == true
                              ? InkWell(
                                  onTap: () => _makePhoneCall(ctx, s.phone!),
                                  child: Text(
                                    s.phone!,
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
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(
                              [s.bankName, s.iban]
                                  .where((e) => e != null && e.isNotEmpty)
                                  .join(' • '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ErpTheme.tabular(
                                fontSize: 11.5,
                                fontFamily: 'Consolas',
                                color: AppColors.textTertiary(ctx),
                              ),
                            ),
                          ),
                          ErpStatusBadge(
                            label: statusLabel,
                            color: statusColor,
                          ),
                          Text(
                            currencyFormat.format(s.balance.abs()),
                            style: ErpTheme.tabular(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: AppColors.textSecondary(ctx),
                                ),
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                padding: EdgeInsets.zero,
                                tooltip: 'Düzenle',
                                onPressed: () => _showSupplierModal(
                                  ctx,
                                  ref,
                                  existingSupplier: s,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                  color: AppColors.dangerRed,
                                ),
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                padding: EdgeInsets.zero,
                                tooltip: 'Arşivle / Sil',
                                onPressed: () => _confirmDelete(ctx, ref, s),
                              ),
                            ],
                          ),
                        ];
                      },
                      footer: Row(
                        children: [
                          Text(
                            'Toplam Tedarikçi: ${suppliers.length}',
                            style: ErpTheme.tabular(
                              fontSize: 11.5,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Toplam Ödenecek Borç: ${currencyFormat.format(totalPayable)}',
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
                  onRefresh: () async => ref.invalidate(supplierProvider),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 88),
                    itemCount: suppliers.length,
                    itemBuilder: (context, index) {
                      final supplier = suppliers[index];
                      final hasDebt = supplier.balance > 0.01;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(ErpTheme.cardRadius),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  SupplierDetailPage(supplier: supplier),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        supplier.name,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: AppColors.textPrimary(context),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        supplier.contactPerson ??
                                            supplier.phone ??
                                            'Tedarikçi',
                                        style: ErpTheme.tabular(
                                          fontSize: 12,
                                          color:
                                              AppColors.textSecondary(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      currencyFormat.format(supplier.balance),
                                      style: ErpTheme.tabular(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                        color: hasDebt
                                            ? AppColors.dangerRed
                                            : AppColors.successGreen,
                                      ),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 17,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => _showSupplierModal(
                                            context,
                                            ref,
                                            existingSupplier: supplier,
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            size: 17,
                                            color: AppColors.dangerRed,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => _confirmDelete(
                                            context,
                                            ref,
                                            supplier,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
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
                onRetry: () => ref.invalidate(supplierProvider),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: isWide
          ? null
          : FloatingActionButton.extended(
              heroTag: 'suppliers_fab',
              onPressed: () => _showSupplierModal(context, ref),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Tedarikçi Ekle'),
            ),
    );
  }
}
