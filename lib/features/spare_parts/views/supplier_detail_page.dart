// lib/features/spare_parts/views/supplier_detail_page.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../models/spare_part_model.dart';
import '../models/supplier_model.dart';
import '../providers/supplier_provider.dart';

class SupplierDetailPage extends ConsumerStatefulWidget {
  final Supplier supplier;
  const SupplierDetailPage({super.key, required this.supplier});

  @override
  ConsumerState<SupplierDetailPage> createState() => _SupplierDetailPageState();
}

class _SupplierDetailPageState extends ConsumerState<SupplierDetailPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
  final dateFormat = DateFormat('dd.MM.yyyy HH:mm', 'tr_TR');

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _makePhoneCall(String phoneNumber) async {
    final cleanPhone = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');
    final Uri launchUri = Uri(scheme: 'tel', path: cleanPhone);
    if (await canLaunchUrl(launchUri)) {
      await launchUrl(launchUri);
    } else if (mounted) {
      AppSnackBar.showError(
        context,
        'Arama başlatılamadı. Numarayı kontrol edin.',
      );
    }
  }

  Future<void> _openWhatsApp(String phoneNumber) async {
    var cleanPhone = phoneNumber.replaceAll(RegExp(r'[^\d]'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '90${cleanPhone.substring(1)}';
    } else if (!cleanPhone.startsWith('90')) {
      cleanPhone = '90$cleanPhone';
    }

    final Uri uri = Uri.parse('https://wa.me/$cleanPhone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      AppSnackBar.showError(context, 'WhatsApp açılamadı.');
    }
  }

  void _copyIban(String iban) {
    Clipboard.setData(ClipboardData(text: iban));
    AppSnackBar.showSuccess(context, 'IBAN panoya kopyalandı: $iban');
  }

  InputDecoration _fieldDec(BuildContext context, String label, IconData icon) =>
      InputDecoration(
        labelText: label,
        prefixIcon:
            Icon(icon, color: AppColors.textSecondary(context), size: 18),
      );

  void _showPaymentModal(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final amountController = TextEditingController();
    final docController = TextEditingController();
    final descController = TextEditingController();
    String selectedMethod = 'Havale/EFT';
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
      builder: (ctx) => StatefulBuilder(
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
                        Row(
                          children: [
                            const Icon(
                              Icons.payments_outlined,
                              color: AppColors.successGreen,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Ödeme Yap (Tediye)',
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
                    if (widget.supplier.iban != null &&
                        widget.supplier.iban!.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle(context),
                          borderRadius:
                              BorderRadius.circular(ErpTheme.cardRadius),
                          border: Border.all(color: AppColors.border(context)),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.account_balance_outlined,
                              color: AppColors.textSecondary(context),
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.supplier.bankName ?? 'Banka Hesabı',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                  Text(
                                    widget.supplier.iban!,
                                    style: ErpTheme.tabular(
                                      fontSize: 12,
                                      fontFamily: 'Consolas',
                                      color: AppColors.textSecondary(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              tooltip: 'Kopyala',
                              onPressed: () => _copyIban(widget.supplier.iban!),
                            ),
                          ],
                        ),
                      ),
                    TextFormField(
                      controller: amountController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: _fieldDec(
                        context,
                        'Ödeme Tutarı (₺) *',
                        Icons.currency_lira_rounded,
                      ),
                      style: ErpTheme.tabular(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Tutar giriniz';
                        }
                        final num = double.tryParse(val.replaceAll(',', '.'));
                        if (num == null || num <= 0) {
                          return 'Geçerli bir tutar giriniz';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedMethod,
                      decoration: _fieldDec(
                        context,
                        'Ödeme Yöntemi',
                        Icons.credit_card_outlined,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'Havale/EFT',
                          child: Text('Havale / EFT'),
                        ),
                        DropdownMenuItem(value: 'Nakit', child: Text('Nakit')),
                        DropdownMenuItem(
                          value: 'Kredi Kartı',
                          child: Text('Kredi Kartı'),
                        ),
                        DropdownMenuItem(
                          value: 'Çek/Senet',
                          child: Text('Çek / Senet'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setModalState(() => selectedMethod = val);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: docController,
                      style: ErpTheme.tabular(
                        fontSize: 13.5,
                        color: AppColors.textPrimary(context),
                      ),
                      decoration: _fieldDec(
                        context,
                        'Dekont / Fiş No',
                        Icons.receipt_long_outlined,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: descController,
                      decoration:
                          _fieldDec(context, 'Açıklama', Icons.notes_rounded),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.successGreen,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: isSaving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) return;
                                setModalState(() => isSaving = true);
                                try {
                                  final amount = double.parse(
                                    amountController.text
                                        .trim()
                                        .replaceAll(',', '.'),
                                  );
                                  await ref
                                      .read(supplierProvider.notifier)
                                      .addTransaction(
                                        supplierId: widget.supplier.id!,
                                        amount: amount,
                                        transactionType: 'ODEME',
                                        paymentMethod: selectedMethod,
                                        documentNo:
                                            docController.text.trim().isEmpty
                                                ? null
                                                : docController.text.trim(),
                                        description:
                                            descController.text.trim().isEmpty
                                                ? 'Ödeme yapıldı'
                                                : descController.text.trim(),
                                      );
                                  if (context.mounted) {
                                    Navigator.pop(context);
                                    AppSnackBar.showSuccess(
                                      context,
                                      'Ödeme başarıyla kaydedildi! Borç güncellendi.',
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    AppSnackBar.showError(
                                      context,
                                      'Ödeme kaydedilemedi: ${DioErrorHandler.getErrorMessage(e)}',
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
                            : const Text('ÖDEMEYİ KAYDET'),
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

  void _showInvoiceModal(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final amountController = TextEditingController();
    final docController = TextEditingController();
    final descController = TextEditingController();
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
      builder: (ctx) => StatefulBuilder(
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
                        Row(
                          children: [
                            const Icon(
                              Icons.inventory_2_outlined,
                              color: AppColors.energeticOrange,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Mal / Fatura Girişi',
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
                    TextFormField(
                      controller: amountController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: _fieldDec(
                        context,
                        'Fatura / Alım Tutarı (₺) *',
                        Icons.currency_lira_rounded,
                      ),
                      style: ErpTheme.tabular(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Tutar giriniz';
                        }
                        final num = double.tryParse(val.replaceAll(',', '.'));
                        if (num == null || num <= 0) {
                          return 'Geçerli bir tutar giriniz';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: docController,
                      style: ErpTheme.tabular(
                        fontSize: 13.5,
                        color: AppColors.textPrimary(context),
                      ),
                      decoration: _fieldDec(
                        context,
                        'Fatura / İrsaliye No *',
                        Icons.receipt_long_outlined,
                      ),
                      validator: (val) => val == null || val.trim().isEmpty
                          ? 'Fatura no giriniz'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: descController,
                      decoration: _fieldDec(
                        context,
                        'Açıklama / Alınan Parçalar',
                        Icons.notes_rounded,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.energeticOrange,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: isSaving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) return;
                                setModalState(() => isSaving = true);
                                try {
                                  final amount = double.parse(
                                    amountController.text
                                        .trim()
                                        .replaceAll(',', '.'),
                                  );
                                  await ref
                                      .read(supplierProvider.notifier)
                                      .addTransaction(
                                        supplierId: widget.supplier.id!,
                                        amount: amount,
                                        transactionType: 'MAL_ALIMI',
                                        paymentMethod: 'Açık Hesap',
                                        documentNo: docController.text.trim(),
                                        description:
                                            descController.text.trim().isEmpty
                                                ? 'Mal/Fatura alımı kaydedildi'
                                                : descController.text.trim(),
                                      );
                                  if (context.mounted) {
                                    Navigator.pop(context);
                                    AppSnackBar.showSuccess(
                                      context,
                                      'Mal girişi kaydedildi! Cari borç güncellendi.',
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    AppSnackBar.showError(
                                      context,
                                      'Kayıt başarısız: ${DioErrorHandler.getErrorMessage(e)}',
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
                            : const Text('FATURAYI KAYDET (BORÇLANDIR)'),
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

  void _showReturnModal(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final amountController = TextEditingController();
    final docController = TextEditingController();
    final descController = TextEditingController();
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
      builder: (ctx) => StatefulBuilder(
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
                        Row(
                          children: [
                            const Icon(
                              Icons.assignment_return_outlined,
                              color: AppColors.accentBlue,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Parça İadesi (Borçtan Düş)',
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
                    TextFormField(
                      controller: amountController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: _fieldDec(
                        context,
                        'İade Tutarı (₺) *',
                        Icons.currency_lira_rounded,
                      ),
                      style: ErpTheme.tabular(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Tutar giriniz';
                        }
                        final num = double.tryParse(val.replaceAll(',', '.'));
                        if (num == null || num <= 0) {
                          return 'Geçerli bir tutar giriniz';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: docController,
                      style: ErpTheme.tabular(
                        fontSize: 13.5,
                        color: AppColors.textPrimary(context),
                      ),
                      decoration: _fieldDec(
                        context,
                        'İade / İrsaliye No',
                        Icons.receipt_long_outlined,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: descController,
                      decoration: _fieldDec(
                        context,
                        'İade Nedeni / Parça',
                        Icons.notes_rounded,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.accentBlue,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: isSaving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) return;
                                setModalState(() => isSaving = true);
                                try {
                                  final amount = double.parse(
                                    amountController.text
                                        .trim()
                                        .replaceAll(',', '.'),
                                  );
                                  await ref
                                      .read(supplierProvider.notifier)
                                      .addTransaction(
                                        supplierId: widget.supplier.id!,
                                        amount: amount,
                                        transactionType: 'IADE',
                                        paymentMethod: 'İade',
                                        documentNo:
                                            docController.text.trim().isEmpty
                                                ? null
                                                : docController.text.trim(),
                                        description:
                                            descController.text.trim().isEmpty
                                                ? 'Parça iadesi yapıldı'
                                                : descController.text.trim(),
                                      );
                                  if (context.mounted) {
                                    Navigator.pop(context);
                                    AppSnackBar.showSuccess(
                                      context,
                                      'İade kaydedildi! Tedarikçi borcundan düşüldü.',
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    AppSnackBar.showError(
                                      context,
                                      'Kayıt başarısız: ${DioErrorHandler.getErrorMessage(e)}',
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
                            : const Text('İADEYİ KAYDET'),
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
    final historyAsync =
        ref.watch(supplierHistoryProvider(widget.supplier.id ?? '0'));
    final partsAsync =
        ref.watch(supplierPartsProvider(widget.supplier.id ?? '0'));

    final double currentBalance = historyAsync.maybeWhen(
      data: (data) => data.currentBalance,
      orElse: () => widget.supplier.balance,
    );

    final Color balanceColor = currentBalance > 0
        ? AppColors.dangerRed
        : (currentBalance < 0 ? AppColors.accentBlue : AppColors.successGreen);
    final String balanceLabel = currentBalance > 0
        ? 'TEDARİKÇİYE OLAN BORCUMUZ'
        : (currentBalance < 0
            ? 'TEDARİKÇİDEN ALACAĞIMIZ'
            : 'CARİ BAKİYE (KAPALI)');

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: Text(widget.supplier.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () {
              ref.invalidate(
                supplierHistoryProvider(widget.supplier.id ?? '0'),
              );
              ref.invalidate(supplierPartsProvider(widget.supplier.id ?? '0'));
            },
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 860;

          return Column(
            children: [
              // ── 1. FİNANSAL CARİ & AKSİYON PANELİ ──
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  border: Border(
                    bottom: BorderSide(color: AppColors.border(context)),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ErpStatusBadge(
                              label: balanceLabel,
                              color: balanceColor,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              currencyFormat.format(currentBalance.abs()),
                              style: ErpTheme.tabular(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                color: balanceColor,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (widget.supplier.phone != null &&
                                widget.supplier.phone!.isNotEmpty) ...[
                              OutlinedButton.icon(
                                icon: const Icon(
                                  Icons.phone_outlined,
                                  size: 16,
                                ),
                                label: const Text('Ara'),
                                onPressed: () =>
                                    _makePhoneCall(widget.supplier.phone!),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(
                                  Icons.chat_bubble_outline_rounded,
                                  size: 16,
                                ),
                                label: const Text('WhatsApp'),
                                onPressed: () =>
                                    _openWhatsApp(widget.supplier.phone!),
                              ),
                            ],
                            if (widget.supplier.iban != null &&
                                widget.supplier.iban!.isNotEmpty)
                              OutlinedButton.icon(
                                icon: const Icon(Icons.copy_rounded, size: 16),
                                label: const Text('IBAN'),
                                onPressed: () =>
                                    _copyIban(widget.supplier.iban!),
                              ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.successGreen,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(
                                Icons.payments_outlined,
                                size: 16,
                              ),
                              label: const Text('Ödeme Yap'),
                              onPressed: () => _showPaymentModal(context),
                            ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.energeticOrange,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(
                                Icons.inventory_2_outlined,
                                size: 16,
                              ),
                              label: const Text('Fatura / Mal'),
                              onPressed: () => _showInvoiceModal(context),
                            ),
                            OutlinedButton(
                              onPressed: () => _showReturnModal(context),
                              child: const Text('İade'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ── 2. SEKMELER ──
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  border: Border(
                    bottom: BorderSide(color: AppColors.border(context)),
                  ),
                ),
                child: TabBar(
                  controller: _tabController,
                  labelColor: AppColors.textPrimary(context),
                  unselectedLabelColor: AppColors.textSecondary(context),
                  indicatorColor: AppColors.energeticOrange,
                  indicatorWeight: 2.5,
                  tabs: const [
                    Tab(text: 'Cari Hareketler (Ekstre)'),
                    Tab(text: 'Tedarikçinin Parçaları'),
                  ],
                ),
              ),

              // ── 3. SEKME İÇERİKLERİ ──
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    // SEKME 1: EKSTRE
                    historyAsync.when(
                      data: (summary) {
                        if (summary.history.isEmpty) {
                          return StateFeedbackWidget.empty(
                            icon: Icons.receipt_long_outlined,
                            title: 'Henüz Cari Hareket Yok',
                            message:
                                'Bu tedarikçiyle henüz fatura veya ödeme hareketi gerçekleşmedi.',
                            actionLabel: 'Ödeme Yap',
                            actionIcon: Icons.payments_outlined,
                            onAction: () => _showPaymentModal(context),
                          );
                        }

                        if (isDesktop) {
                          return Padding(
                            padding: const EdgeInsets.all(16),
                            child: ErpDataTable(
                              columns: const [
                                ErpTableColumn(
                                  label: 'Tarih',
                                  fixedWidth: 145,
                                ),
                                ErpTableColumn(
                                  label: 'İşlem Türü',
                                  fixedWidth: 160,
                                ),
                                ErpTableColumn(label: 'Açıklama', flex: 3),
                                ErpTableColumn(
                                  label: 'Yöntem / Belge',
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
                                final isPayment =
                                    item.transactionType == 'ODEME';
                                final isPurchase =
                                    item.transactionType == 'MAL_ALIMI';
                                final isReturn = item.transactionType == 'IADE';

                                Color badgeColor = AppColors.textMuted;
                                String badgeText = item.transactionType;
                                if (isPayment) {
                                  badgeColor = AppColors.successGreen;
                                  badgeText = 'ÖDEME (TEDİYE)';
                                } else if (isPurchase) {
                                  badgeColor = AppColors.dangerRed;
                                  badgeText = 'MAL ALIMI';
                                } else if (isReturn) {
                                  badgeColor = AppColors.accentBlue;
                                  badgeText = 'İADE';
                                }

                                final docMeta = [
                                  if (item.paymentMethod != null)
                                    item.paymentMethod!,
                                  if (item.documentNo != null &&
                                      item.documentNo!.isNotEmpty)
                                    'Belge: ${item.documentNo}',
                                ].join(' • ');

                                return [
                                  Text(
                                    dateFormat.format(item.date),
                                    style: ErpTheme.tabular(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary(context),
                                    ),
                                  ),
                                  ErpStatusBadge(
                                    label: badgeText,
                                    color: badgeColor,
                                  ),
                                  Text(
                                    item.description ??
                                        'Açıklama belirtilmemiş',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                  Text(
                                    docMeta.isEmpty ? '-' : docMeta,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ErpTheme.tabular(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary(context),
                                    ),
                                  ),
                                  Text(
                                    '${isPayment || isReturn ? "-" : "+"}${currencyFormat.format(item.amount)}',
                                    style: ErpTheme.tabular(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                      color: isPayment || isReturn
                                          ? AppColors.successGreen
                                          : AppColors.dangerRed,
                                    ),
                                  ),
                                ];
                              },
                            ),
                          );
                        }

                        return RefreshIndicator(
                          onRefresh: () async => ref.refresh(
                            supplierHistoryProvider(widget.supplier.id!),
                          ),
                          child: ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: summary.history.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final item = summary.history[index];
                              final isPayment = item.transactionType == 'ODEME';
                              final isPurchase =
                                  item.transactionType == 'MAL_ALIMI';
                              final isReturn = item.transactionType == 'IADE';

                              Color badgeColor = AppColors.textMuted;
                              String badgeText = item.transactionType;
                              if (isPayment) {
                                badgeColor = AppColors.successGreen;
                                badgeText = 'ÖDEME (TEDİYE)';
                              } else if (isPurchase) {
                                badgeColor = AppColors.dangerRed;
                                badgeText = 'MAL ALIMI';
                              } else if (isReturn) {
                                badgeColor = AppColors.accentBlue;
                                badgeText = 'İADE';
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              ErpStatusBadge(
                                                label: badgeText,
                                                color: badgeColor,
                                              ),
                                              Text(
                                                dateFormat.format(item.date),
                                                style: ErpTheme.tabular(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: AppColors.textTertiary(
                                                    context,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            item.description ??
                                                'Açıklama belirtilmemiş',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13.5,
                                              color: AppColors.textPrimary(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      '${isPayment || isReturn ? "-" : "+"}${currencyFormat.format(item.amount)}',
                                      style: ErpTheme.tabular(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        color: isPayment || isReturn
                                            ? AppColors.successGreen
                                            : AppColors.dangerRed,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        );
                      },
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (err, _) => StateFeedbackWidget.error(
                        error: err,
                        onRetry: () => ref.refresh(
                          supplierHistoryProvider(widget.supplier.id!),
                        ),
                      ),
                    ),

                    // SEKME 2: PARÇALAR
                    partsAsync.when(
                      data: (parts) {
                        if (parts.isEmpty) {
                          return StateFeedbackWidget.empty(
                            icon: Icons.inventory_2_outlined,
                            title: 'Tedarikçiye Bağlı Parça Yok',
                            message:
                                'Bu tedarikçiyle eşleştirilmiş herhangi bir yedek parça bulunmuyor.',
                            actionLabel: 'Yeni Fatura / Parça Gir',
                            actionIcon: Icons.add_rounded,
                            onAction: () => _showInvoiceModal(context),
                          );
                        }

                        if (isDesktop) {
                          return Padding(
                            padding: const EdgeInsets.all(16),
                            child: ErpDataTable<SparePart>(
                              columns: const [
                                ErpTableColumn(label: 'Parça Adı', flex: 3),
                                ErpTableColumn(label: 'OEM / Barkod', flex: 2),
                                ErpTableColumn(
                                  label: 'Alış Fiyatı',
                                  fixedWidth: 130,
                                  alignment: Alignment.centerRight,
                                ),
                                ErpTableColumn(
                                  label: 'Satış Fiyatı',
                                  fixedWidth: 130,
                                  alignment: Alignment.centerRight,
                                ),
                                ErpTableColumn(
                                  label: 'Stok',
                                  fixedWidth: 100,
                                  alignment: Alignment.centerRight,
                                ),
                              ],
                              items: parts,
                              rowBuilder: (context, part, _) {
                                final isCritical =
                                    part.stockQuantity <=
                                        part.criticalStockLevel;
                                return [
                                  Text(
                                    part.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                  ErpCodePill(
                                    text: part.oemCode?.isNotEmpty == true
                                        ? part.oemCode!
                                        : (part.barcode ?? '-'),
                                  ),
                                  Text(
                                    currencyFormat.format(part.buyPrice),
                                    style: ErpTheme.tabular(
                                      fontSize: 13,
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                  Text(
                                    currencyFormat.format(part.sellPrice),
                                    style: ErpTheme.tabular(
                                      fontSize: 13,
                                      color: AppColors.textSecondary(context),
                                    ),
                                  ),
                                  ErpStatusBadge(
                                    label: '${part.stockQuantity} ADET',
                                    color: isCritical
                                        ? AppColors.dangerRed
                                        : AppColors.successGreen,
                                  ),
                                ];
                              },
                            ),
                          );
                        }

                        return RefreshIndicator(
                          onRefresh: () async => ref.refresh(
                            supplierPartsProvider(widget.supplier.id!),
                          ),
                          child: ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: parts.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final part = parts[index];
                              final isCritical = part.stockQuantity <=
                                  part.criticalStockLevel;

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
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            part.name,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13.5,
                                              color: AppColors.textPrimary(
                                                context,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'OEM: ${part.oemCode ?? "-"} • Alış: ${currencyFormat.format(part.buyPrice)}',
                                            style: ErpTheme.tabular(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.textSecondary(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    ErpStatusBadge(
                                      label: '${part.stockQuantity} ADET',
                                      color: isCritical
                                          ? AppColors.dangerRed
                                          : AppColors.successGreen,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        );
                      },
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (err, _) => StateFeedbackWidget.error(
                        error: err,
                        onRetry: () => ref.refresh(
                          supplierPartsProvider(widget.supplier.id!),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
