// lib/features/spare_parts/views/customer_detail_page.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/csv_export_service.dart';
import '../../../core/services/erp_pdf_helper.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/balance_adjust_dialog.dart';
import '../repositories/erp_admin_repository.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../models/customer_model.dart';
import '../providers/auth_provider.dart';
import '../providers/customer_provider.dart';

class CustomerDetailPage extends ConsumerStatefulWidget {
  final Customer customer;
  const CustomerDetailPage({super.key, required this.customer});

  @override
  ConsumerState<CustomerDetailPage> createState() => _CustomerDetailPageState();
}

class _CustomerDetailPageState extends ConsumerState<CustomerDetailPage> {
  final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
  bool _isPrintingStatementPdf = false;

  Future<void> _handlePrintStatementPdf() async {
    if (widget.customer.id == null) return;
    setState(() => _isPrintingStatementPdf = true);
    try {
      await ErpPdfHelper.previewCustomerStatementPdf(
        widget.customer.id!,
        customerName: widget.customer.name,
        context: context,
      );
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Cari ekstre PDF oluşturulamadı: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isPrintingStatementPdf = false);
    }
  }

  Future<void> _handleExportStatementCsv(CustomerHistorySummary summary) async {
    final headers = [
      'Tarih',
      'İşlem Türü',
      'Açıklama / Parça',
      'Ödeme Yöntemi',
      'Tutar (TL)',
    ];
    final rows = summary.history.map((item) {
      final txType = item.transactionType?.toUpperCase() ?? '';
      final isCreditReduction = item.type == 'TRANSACTION' &&
          (txType == 'TAHSILAT' || txType == 'IADE' || txType.isEmpty);
      final signedAmount = isCreditReduction ? -item.amount : item.amount;
      return [
        DateFormat('dd.MM.yyyy HH:mm').format(item.date.toLocal()),
        item.type == 'TRANSACTION'
            ? (item.transactionType ?? 'TAHSILAT')
            : 'SATIS',
        item.type == 'TRANSACTION'
            ? (item.description ?? 'Tahsilat')
            : (item.partName ?? 'Veresiye Satış'),
        item.paymentMethod ?? '-',
        signedAmount.toStringAsFixed(2),
      ];
    }).toList();
    await CsvExportService.exportAndNotify(
      context,
      baseFileName:
          'Cari_Ekstre_${widget.customer.name}_${DateFormat('yyyyMMdd').format(DateTime.now())}',
      headers: headers,
      rows: rows,
    );
  }

  InputDecoration _modalFieldDec(
    BuildContext context,
    String label, [
    IconData? icon,
  ]) {
    return InputDecoration(
      labelText: label,
      prefixIcon: icon != null
          ? Icon(icon, color: AppColors.textSecondary(context), size: 18)
          : null,
    );
  }

  void _showTahsilatModal(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final amountController = TextEditingController();
    final descController = TextEditingController();
    final roundingController = TextEditingController();
    String selectedPaymentType = 'Nakit';
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(ErpTheme.modalRadius),
        ),
        side: BorderSide(color: AppColors.border(context)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                left: 20,
                right: 20,
                top: 20,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.account_balance_wallet_outlined,
                                color: AppColors.successGreen,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Tahsilat Al',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary(context),
                                ),
                              ),
                            ],
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              color: AppColors.textSecondary(context),
                              size: 20,
                            ),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                      const Divider(height: 20),
                      DropdownButtonFormField<String>(
                        initialValue: selectedPaymentType,
                        decoration: _modalFieldDec(
                          context,
                          'Ödeme Türü',
                          Icons.payments_outlined,
                        ),
                        items: ['Nakit', 'Kredi Kartı', 'Havale / EFT']
                            .map((val) => DropdownMenuItem(
                                  value: val,
                                  child: Text(val),
                                ))
                            .toList(),
                        onChanged: (newVal) {
                          if (newVal != null) {
                            setModalState(() => selectedPaymentType = newVal);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: ErpTheme.tabular(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                        decoration: _modalFieldDec(
                          context,
                          'Alınan Tutar (₺) *',
                          Icons.currency_lira_rounded,
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) {
                            return 'Tutar giriniz';
                          }
                          final parsed = double.tryParse(
                            val.replaceAll(',', '.').trim(),
                          );
                          if (parsed == null || parsed <= 0) {
                            return '0\'dan büyük geçerli bir tutar girin';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: roundingController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: _modalFieldDec(
                          context,
                          'İskonto / Yuvarlama (₺) – kasaya girmez, borçtan düşer',
                          Icons.content_cut_rounded,
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) return null;
                          final parsed = double.tryParse(
                            val.replaceAll(',', '.').trim(),
                          );
                          if (parsed == null || parsed < 0) {
                            return 'Geçerli bir tutar girin';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: descController,
                        decoration: _modalFieldDec(
                          context,
                          'Açıklama (Opsiyonel)',
                          Icons.notes_rounded,
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.successGreen,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(ErpTheme.buttonRadius),
                            ),
                          ),
                          onPressed: isSaving
                              ? null
                              : () async {
                                  if (!formKey.currentState!.validate()) return;
                                  setModalState(() => isSaving = true);
                                  try {
                                    final amount = double.parse(
                                      amountController.text
                                          .replaceAll(',', '.'),
                                    );
                                    final userDesc = descController.text.trim();
                                    final finalDesc =
                                        "[$selectedPaymentType] ${userDesc.isEmpty ? 'Tahsilat yapıldı' : userDesc}";

                                    final rounding = double.tryParse(
                                      roundingController.text
                                          .replaceAll(',', '.')
                                          .trim(),
                                    );
                                    await ref
                                        .read(customerProvider.notifier)
                                        .addTransaction(
                                          widget.customer.id!,
                                          amount,
                                          finalDesc,
                                          type: 'TAHSILAT',
                                          discountAmount: rounding,
                                        );

                                    if (context.mounted) {
                                      Navigator.pop(context);
                                      AppSnackBar.showSuccess(
                                        context,
                                        'Tahsilat başarıyla kaydedildi!',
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
                                      setModalState(() => isSaving = false);
                                    }
                                  }
                                },
                          child: isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('TAHSİLATI KAYDET'),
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

  void _showEditCustomerModal(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController(text: widget.customer.name);
    final companyController =
        TextEditingController(text: widget.customer.companyName);
    final phoneController = TextEditingController(text: widget.customer.phone);
    final taxNumberController =
        TextEditingController(text: widget.customer.taxNumber);
    final taxOfficeController =
        TextEditingController(text: widget.customer.taxOffice);
    final addressController =
        TextEditingController(text: widget.customer.address);
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(ErpTheme.modalRadius),
        ),
        side: BorderSide(color: AppColors.border(context)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                left: 20,
                right: 20,
                top: 20,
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
                            'Cari Bilgilerini Düzenle',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              color: AppColors.textSecondary(context),
                              size: 20,
                            ),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                      const Divider(height: 20),
                      TextFormField(
                        controller: nameController,
                        decoration: _modalFieldDec(
                          context,
                          'Usta / Firma Adı *',
                          Icons.person_outline_rounded,
                        ),
                        validator: (val) => val == null || val.trim().isEmpty
                            ? 'İsim zorunludur'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: companyController,
                        decoration: _modalFieldDec(
                          context,
                          'Şirket Ünvanı',
                          Icons.business_outlined,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: phoneController,
                        keyboardType: TextInputType.phone,
                        style: ErpTheme.tabular(
                          fontSize: 13.5,
                          color: AppColors.textPrimary(context),
                        ),
                        decoration: _modalFieldDec(
                          context,
                          'Telefon',
                          Icons.phone_outlined,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: taxNumberController,
                              style: ErpTheme.tabular(
                                fontSize: 13.5,
                                color: AppColors.textPrimary(context),
                              ),
                              decoration: _modalFieldDec(context, 'VKN/TCKN'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: taxOfficeController,
                              decoration:
                                  _modalFieldDec(context, 'Vergi Dairesi'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: addressController,
                        decoration: _modalFieldDec(
                          context,
                          'Adres',
                          Icons.location_on_outlined,
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton(
                          onPressed: isSaving
                              ? null
                              : () async {
                                  if (!formKey.currentState!.validate()) return;
                                  setModalState(() => isSaving = true);
                                  try {
                                    final updatedCust = Customer(
                                      id: widget.customer.id,
                                      name: nameController.text.trim(),
                                      companyName:
                                          companyController.text.trim(),
                                      phone: phoneController.text.trim(),
                                      taxNumber:
                                          taxNumberController.text.trim(),
                                      taxOffice:
                                          taxOfficeController.text.trim(),
                                      address: addressController.text.trim(),
                                      balance: widget.customer.balance,
                                    );
                                    await ref
                                        .read(customerProvider.notifier)
                                        .updateCustomer(
                                          widget.customer.id!,
                                          updatedCust,
                                        );
                                    if (context.mounted) {
                                      Navigator.pop(context);
                                      AppSnackBar.showSuccess(
                                        context,
                                        'Cari güncellendi!',
                                      );
                                      Navigator.pop(context);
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
                                      setModalState(() => isSaving = false);
                                    }
                                  }
                                },
                          child: isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('GÜNCELLE'),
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
  Widget build(BuildContext context) {
    final historyAsync =
        ref.watch(customerHistoryProvider(widget.customer.id!));
    final isAdmin = ref.watch(authStateProvider)?.isAdmin ?? false;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: Text(widget.customer.name),
        actions: [
          historyAsync.maybeWhen(
            data: (summary) => IconButton(
              icon: const Icon(
                Icons.table_view_outlined,
                color: AppColors.successGreen,
              ),
              tooltip: 'Excel / CSV Dışa Aktar',
              onPressed: () => _handleExportStatementCsv(summary),
            ),
            orElse: () => const SizedBox.shrink(),
          ),
          IconButton(
            icon: _isPrintingStatementPdf
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    Icons.picture_as_pdf_outlined,
                    color: AppColors.energeticOrange,
                  ),
            tooltip: 'A4 Cari Ekstre PDF Önizle & Yazdır',
            onPressed:
                _isPrintingStatementPdf ? null : _handlePrintStatementPdf,
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Cari Düzenle',
            onPressed: () => _showEditCustomerModal(context),
          ),
          if (isAdmin)
            IconButton(
              icon: const Icon(Icons.balance_rounded),
              tooltip: 'Cari Bakiye Düzelt (Borç/Alacak Ayarla)',
              onPressed: () async {
                final done = await showBalanceAdjustDialog(
                  context,
                  customerName: widget.customer.name,
                  currentBalance: widget.customer.onparBalance,
                  onSubmit: (nb, note) => ref
                      .read(erpAdminRepositoryProvider)
                      .adjustCustomerBalance(
                        widget.customer.id!,
                        newBalance: nb,
                        note: note,
                      ),
                );
                if (done) {
                  ref.invalidate(customerProvider);
                  ref.invalidate(customerHistoryProvider(widget.customer.id!));
                  if (context.mounted) {
                    AppSnackBar.showSuccess(context, 'Cari bakiye düzeltildi.');
                  }
                }
              },
            ),
          if (isAdmin)
            IconButton(
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: AppColors.dangerRed,
              ),
              tooltip: 'Cariyi Sil',
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text(
                      'Cariyi Sil',
                      style: TextStyle(color: AppColors.dangerRed),
                    ),
                    content: Text(
                      '"${widget.customer.name}" isimli müşteriyi silmek istediğinize emin misiniz?\n\nGeçmiş satış verileri bozulmaz ancak bu müşteri artık listede görünmez.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('İptal'),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.dangerRed,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          try {
                            await ref
                                .read(customerProvider.notifier)
                                .deleteCustomer(widget.customer.id!);
                            if (context.mounted) {
                              Navigator.pop(context);
                              AppSnackBar.showSuccess(
                                context,
                                'Müşteri başarıyla silindi.',
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              AppSnackBar.showError(
                                context,
                                'Hata: ${DioErrorHandler.getErrorMessage(e)}',
                              );
                            }
                          }
                        },
                        child: const Text('Evet, Sil'),
                      ),
                    ],
                  ),
                );
              },
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: historyAsync.when(
        data: (summary) {
          final isDebt = summary.currentBalance > 0;
          final isCleared = summary.currentBalance <= 0;

          return LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 860;

              return Column(
                children: [
                  // ── ÜST FİNANSAL ÖZET PANELİ (1px keskin kenarlık, 0 gölge) ──
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface(context),
                      border: Border(
                        bottom: BorderSide(color: AppColors.border(context)),
                      ),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'GÜNCEL CARİ BAKİYE',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                    color: AppColors.textTertiary(context),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ErpStatusBadge(
                                  label:
                                      isCleared ? 'HESAP KAPALI' : 'BORÇLU',
                                  color: isCleared
                                      ? AppColors.successGreen
                                      : AppColors.dangerRed,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              currencyFormat.format(summary.currentBalance),
                              style: ErpTheme.tabular(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: isDebt
                                    ? AppColors.dangerRed
                                    : AppColors.successGreen,
                              ),
                            ),
                            if (summary.torosBalance != 0) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  ErpStatusBadge(
                                    label:
                                        'OnPar: ${currencyFormat.format(summary.onparBalance)}',
                                    color: AppColors.accentBlue,
                                    showDot: false,
                                  ),
                                  ErpStatusBadge(
                                    label:
                                        'Toros: ${currencyFormat.format(summary.torosBalance)}',
                                    color: AppColors.energeticOrange,
                                    showDot: false,
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _showTahsilatModal(context),
                          icon: const Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 18,
                          ),
                          label: const Text('TAHSİLAT AL'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.successGreen,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(ErpTheme.buttonRadius),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Hesap Hareketleri (Ekstre)',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        ErpCodePill(
                          text: '${summary.history.length} HAREKET',
                        ),
                      ],
                    ),
                  ),

                  Expanded(
                    child: summary.history.isEmpty
                        ? StateFeedbackWidget.empty(
                            icon: Icons.receipt_long_outlined,
                            title: 'Hesap Hareketi Yok',
                            message: 'Henüz hiçbir cari hesap hareketi bulunmuyor.',
                          )
                        : isDesktop
                            ? Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                child: ErpDataTable<CustomerTransactionHistory>(
                                  columns: const [
                                    ErpTableColumn(
                                      label: 'Tarih',
                                      fixedWidth: 145,
                                    ),
                                    ErpTableColumn(
                                      label: 'İşlem Türü',
                                      fixedWidth: 135,
                                    ),
                                    ErpTableColumn(
                                      label: 'Açıklama / Parça',
                                      flex: 3,
                                    ),
                                    ErpTableColumn(
                                      label: 'Detay / Ödeme',
                                      flex: 2,
                                    ),
                                    ErpTableColumn(
                                      label: 'Tutar (₺)',
                                      fixedWidth: 150,
                                      alignment: Alignment.centerRight,
                                    ),
                                  ],
                                  items: summary.history,
                                  rowBuilder: (context, item, _) {
                                    final txType =
                                        item.transactionType?.toUpperCase() ??
                                            '';
                                    final isCreditReduction =
                                        item.type == 'TRANSACTION' &&
                                            (txType == 'TAHSILAT' ||
                                                txType == 'IADE' ||
                                                txType.isEmpty);
                                    final isTransactionRow =
                                        item.type == 'TRANSACTION';
                                    final dateStr = DateFormat('dd.MM.yyyy HH:mm')
                                        .format(item.date.toLocal());

                                    String detailText = item.paymentMethod ?? '-';
                                    if (!isTransactionRow &&
                                        item.quantity != null &&
                                        item.unitPrice != null) {
                                      detailText =
                                          '${item.quantity} Adet × ${currencyFormat.format(item.unitPrice)}';
                                    }

                                    return [
                                      Text(
                                        dateStr,
                                        style: ErpTheme.tabular(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color:
                                              AppColors.textSecondary(context),
                                        ),
                                      ),
                                      ErpStatusBadge(
                                        label: isTransactionRow
                                            ? (txType.isEmpty
                                                ? 'TAHSİLAT'
                                                : txType)
                                            : 'VERESİYE SATIŞ',
                                        color: isCreditReduction
                                            ? AppColors.successGreen
                                            : AppColors.dangerRed,
                                      ),
                                      Text(
                                        isTransactionRow
                                            ? (item.description ??
                                                (isCreditReduction
                                                    ? 'Tahsilat'
                                                    : 'Borçlandırma'))
                                            : (item.partName ??
                                                'Veresiye Satış'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                          color: AppColors.textPrimary(context),
                                          decoration:
                                              isCleared && !isCreditReduction
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                        ),
                                      ),
                                      Text(
                                        detailText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ErpTheme.tabular(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color:
                                              AppColors.textSecondary(context),
                                        ),
                                      ),
                                      Text(
                                        '${isCreditReduction ? "-" : "+"}${currencyFormat.format(item.amount)}',
                                        style: ErpTheme.tabular(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: isCreditReduction
                                              ? AppColors.successGreen
                                              : AppColors.dangerRed,
                                        ),
                                      ),
                                    ];
                                  },
                                ),
                              )
                            : ListView.separated(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                itemCount: summary.history.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final item = summary.history[index];
                                  final txType =
                                      item.transactionType?.toUpperCase() ?? '';
                                  final isCreditReduction =
                                      item.type == 'TRANSACTION' &&
                                          (txType == 'TAHSILAT' ||
                                              txType == 'IADE' ||
                                              txType.isEmpty);
                                  final isTransactionRow =
                                      item.type == 'TRANSACTION';
                                  final dateStr = DateFormat('dd.MM.yyyy HH:mm')
                                      .format(item.date.toLocal());

                                  String detailText = dateStr;
                                  if (!isTransactionRow &&
                                      item.quantity != null &&
                                      item.unitPrice != null) {
                                    detailText +=
                                        '  •  ${item.quantity} Adet × ₺${item.unitPrice}';
                                  }

                                  return Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: AppColors.surface(context),
                                      borderRadius: BorderRadius.circular(
                                        ErpTheme.cardRadius,
                                      ),
                                      border: Border.all(
                                        color: AppColors.border(context),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 34,
                                          height: 34,
                                          decoration: BoxDecoration(
                                            color: (isCreditReduction
                                                    ? AppColors.successGreen
                                                    : AppColors.dangerRed)
                                                .withValues(alpha: 0.1),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Icon(
                                            isCreditReduction
                                                ? Icons.arrow_downward_rounded
                                                : (isTransactionRow
                                                    ? Icons.arrow_upward_rounded
                                                    : Icons
                                                        .shopping_bag_outlined),
                                            size: 18,
                                            color: isCreditReduction
                                                ? AppColors.successGreen
                                                : AppColors.dangerRed,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                isTransactionRow
                                                    ? (item.description ??
                                                        (isCreditReduction
                                                            ? 'Tahsilat'
                                                            : 'Borçlandırma'))
                                                    : (item.partName ??
                                                        'Veresiye Satış'),
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 13.5,
                                                  color: AppColors.textPrimary(
                                                    context,
                                                  ),
                                                  decoration: isCleared &&
                                                          !isCreditReduction
                                                      ? TextDecoration
                                                          .lineThrough
                                                      : null,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                detailText,
                                                style: ErpTheme.tabular(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w500,
                                                  color:
                                                      AppColors.textSecondary(
                                                    context,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '${isCreditReduction ? "-" : "+"}${currencyFormat.format(item.amount)}',
                                          style: ErpTheme.tabular(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                            color: isCreditReduction
                                                ? AppColors.successGreen
                                                : AppColors.dangerRed,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                  ),
                ],
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => StateFeedbackWidget.error(
          error: err,
          onRetry: () =>
              ref.invalidate(customerHistoryProvider(widget.customer.id!)),
        ),
      ),
    );
  }
}
