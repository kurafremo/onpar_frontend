// lib/features/toros/views/toros_customer_detail_page.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/balance_adjust_dialog.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../executive/providers/executive_provider.dart';
import '../../spare_parts/providers/auth_provider.dart';
import '../../spare_parts/providers/customer_provider.dart';
import '../../spare_parts/providers/spare_part_provider.dart';
import '../models/service_customer_model.dart';
import '../models/work_order_model.dart';
import '../providers/toros_provider.dart';
import 'new_work_order_page.dart';
import 'toros_vehicle_detail_page.dart';
import 'work_order_detail_page.dart';

class TorosCustomerDetailPage extends ConsumerStatefulWidget {
  final int serviceCustomerId;

  const TorosCustomerDetailPage({super.key, required this.serviceCustomerId});

  @override
  ConsumerState<TorosCustomerDetailPage> createState() =>
      _TorosCustomerDetailPageState();
}

class _TorosCustomerDetailPageState
    extends ConsumerState<TorosCustomerDetailPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final NumberFormat _currencyFormat = NumberFormat.currency(
    locale: 'tr_TR',
    symbol: '₺',
    decimalDigits: 2,
  );

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _showTransactionModal(ServiceCustomer customer, String txType) {
    final amountController = TextEditingController();
    final descController = TextEditingController();
    final roundingController = TextEditingController();
    String method = 'Nakit';
    String targetRegister = 'TOROS_KASA';
    bool isSaving = false;
    final isCollection = txType == 'TAHSILAT';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: AppColors.surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(ErpTheme.modalRadius),
        ),
        side: BorderSide(color: AppColors.border(context)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final isOnparKasa = targetRegister == 'ONPAR_KASA';
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              left: 20,
              right: 20,
              top: 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          isCollection
                              ? 'Toros Servis Cari Tahsilatı'
                              : 'Servis Cari Borçlandırma',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${customer.fullName} — Mevcut Bakiye: ${_currencyFormat.format(customer.balance)}',
                    style: ErpTheme.tabular(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                  Divider(height: 20, color: AppColors.border(context)),
                  TextField(
                    controller: amountController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: ErpTheme.tabular(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Tutar (₺)',
                      prefixIcon: Icon(Icons.currency_lira_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (isCollection) ...[
                    DropdownButtonFormField<String>(
                      initialValue: method,
                      decoration: const InputDecoration(
                        labelText: 'Ödeme Yöntemi',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Nakit', child: Text('Nakit')),
                        DropdownMenuItem(
                          value: 'Kredi Kartı',
                          child: Text('Kredi Kartı / POS'),
                        ),
                        DropdownMenuItem(
                          value: 'Havale/EFT',
                          child: Text('Havale / EFT'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setModalState(() => method = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Tahsilatın Gireceği Hedef Kasa',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            onTap: () => setModalState(
                              () => targetRegister = 'TOROS_KASA',
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: !isOnparKasa
                                    ? AppColors.energeticOrange
                                        .withValues(alpha: 0.12)
                                    : AppColors.surfaceSubtle(context),
                                borderRadius:
                                    BorderRadius.circular(ErpTheme.cardRadius),
                                border: Border.all(
                                  color: !isOnparKasa
                                      ? AppColors.energeticOrange
                                      : AppColors.border(context),
                                  width: !isOnparKasa ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.car_repair_rounded,
                                    size: 18,
                                    color: !isOnparKasa
                                        ? AppColors.energeticOrange
                                        : AppColors.textTertiary(context),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Toros Kasası',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        color: !isOnparKasa
                                            ? AppColors.energeticOrange
                                            : AppColors.textPrimary(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            onTap: () => setModalState(
                              () => targetRegister = 'ONPAR_KASA',
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isOnparKasa
                                    ? AppColors.accentBlue
                                        .withValues(alpha: 0.12)
                                    : AppColors.surfaceSubtle(context),
                                borderRadius:
                                    BorderRadius.circular(ErpTheme.cardRadius),
                                border: Border.all(
                                  color: isOnparKasa
                                      ? AppColors.accentBlue
                                      : AppColors.border(context),
                                  width: isOnparKasa ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.inventory_2_outlined,
                                    size: 18,
                                    color: isOnparKasa
                                        ? AppColors.accentBlue
                                        : AppColors.textTertiary(context),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'OnPar Kasası',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        color: isOnparKasa
                                            ? AppColors.accentBlue
                                            : AppColors.textPrimary(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: (isOnparKasa
                                ? AppColors.accentBlue
                                : AppColors.energeticOrange)
                            .withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: (isOnparKasa
                                  ? AppColors.accentBlue
                                  : AppColors.energeticOrange)
                              .withValues(alpha: 0.28),
                        ),
                      ),
                      child: Text(
                        isOnparKasa
                            ? 'OnPar Kasasına tahsilat: Varsa açık hesaptaki OnPar parça payı Satış Defterine işlenir, Toros servis payı için OnPar → Toros ters virman oluşturulur.'
                            : 'Toros Kasasına tahsilat: Tutar doğrudan Toros kasasına girer; açık hesap parça payı varsa Toros → OnPar virmanı güncellenir.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (isCollection) ...[
                    TextField(
                      controller: roundingController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'İskonto / Yuvarlama (₺)',
                        helperText: 'Kasaya girmez; müşteri borcundan düşülür.',
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: descController,
                    decoration: const InputDecoration(labelText: 'Açıklama'),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isCollection
                            ? (isOnparKasa
                                ? AppColors.accentBlue
                                : AppColors.successGreen)
                            : AppColors.dangerRed,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                              final amt = double.tryParse(
                                amountController.text.replaceAll(',', '.'),
                              );
                              if (amt == null || amt <= 0) {
                                AppSnackBar.showError(
                                  this.context,
                                  'Geçerli bir tutar girin.',
                                );
                                return;
                              }
                              setModalState(() => isSaving = true);
                              try {
                                await ref
                                    .read(torosRepositoryProvider)
                                    .addServiceCustomerTransaction(
                                      customer.id,
                                      transactionType: txType,
                                      amount: amt,
                                      paymentMethod: method,
                                      targetRegister: targetRegister,
                                      description: descController.text.trim(),
                                      discountAmount: isCollection
                                          ? double.tryParse(
                                              roundingController.text
                                                  .replaceAll(',', '.')
                                                  .trim(),
                                            )
                                          : null,
                                    );
                                ref.invalidate(
                                  serviceCustomerDetailProvider(
                                    widget.serviceCustomerId,
                                  ),
                                );
                                ref.invalidate(serviceCustomersProvider);
                                ref.invalidate(torosMetricsProvider);
                                ref.invalidate(salesDataVersionProvider);
                                ref.invalidate(executiveDashboardProvider);
                                ref.invalidate(executiveAlertsProvider);
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  AppSnackBar.showSuccess(
                                    this.context,
                                    isCollection
                                        ? (isOnparKasa
                                            ? 'Tahsilat OnPar Kasasına işlendi ve virman/defter senkronize edildi.'
                                            : 'Tahsilat işlendi ve Toros Kasası güncellendi.')
                                        : 'Cari borç kaydı işlendi.',
                                  );
                                }
                              } catch (e) {
                                if (mounted) {
                                  AppSnackBar.showError(
                                    this.context,
                                    'İşlem başarısız: ${DioErrorHandler.getErrorMessage(e)}',
                                  );
                                }
                              } finally {
                                if (ctx.mounted) {
                                  setModalState(() => isSaving = false);
                                }
                              }
                            },
                      icon: Icon(
                        isCollection
                            ? Icons.payments_outlined
                            : Icons.add_card_outlined,
                        size: 18,
                      ),
                      label: Text(
                        isCollection
                            ? (isOnparKasa
                                ? 'OnPar Kasasına Tahsilatı Kaydet'
                                : 'Toros Kasasına Tahsilatı Kaydet')
                            : 'Borçlandır',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showLinkOnparModal(ServiceCustomer customer) {
    int? selectedOnparId = customer.linkedOnparCustomerId;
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
        builder: (context, setModalState) {
          final onparAsync = ref.watch(customerProvider);
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Opsiyonel OnPar Cari Köprüsü',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Bu servis müşterisi aynı zamanda OnPar yedek parça veresiye müşterisiyse eşleştirebilirsiniz. Böylece iş emri tahsilatında Çift Kasa Virman aktif olur.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(height: 14),
                onparAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (e, _) => Text('OnPar carileri alınamadı: ${DioErrorHandler.getErrorMessage(e)}'),
                  data: (onparList) => DropdownButtonFormField<int?>(
                    initialValue: onparList.any((c) => c.id == selectedOnparId)
                        ? selectedOnparId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Bağlı OnPar Carisi',
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Bağlantı Yok (Tam Bağımsız)'),
                      ),
                      ...onparList.map(
                        (c) => DropdownMenuItem<int?>(
                          value: c.id,
                          child: Text(
                            '${c.name} (OnPar: ${_currencyFormat.format(c.onparBalance)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (val) =>
                        setModalState(() => selectedOnparId = val),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton(
                    onPressed: isSaving
                        ? null
                        : () async {
                            setModalState(() => isSaving = true);
                            try {
                              await ref
                                  .read(torosRepositoryProvider)
                                  .updateServiceCustomer(
                                    customer.id,
                                    linkedOnparCustomerId: selectedOnparId,
                                    unlinkOnparCustomer:
                                        selectedOnparId == null,
                                  );
                              ref.invalidate(
                                serviceCustomerDetailProvider(
                                  widget.serviceCustomerId,
                                ),
                              );
                              ref.invalidate(serviceCustomersProvider);
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) {
                                AppSnackBar.showSuccess(
                                  this.context,
                                  'OnPar cari köprüsü güncellendi.',
                                );
                              }
                            } catch (e) {
                              if (mounted) {
                                AppSnackBar.showError(
                                  this.context,
                                  'Güncellenemedi: ${DioErrorHandler.getErrorMessage(e)}',
                                );
                              }
                            } finally {
                              if (ctx.mounted) {
                                setModalState(() => isSaving = false);
                              }
                            }
                          },
                    child: const Text('Bağlantıyı Kaydet'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  bool _isDeletingCustomer = false;

  /// Yönetici: Toros servis müşterisini arşivler. Açık bakiye / açık iş emri varsa sunucu reddeder.
  Future<void> _confirmDeleteCustomer(ServiceCustomer c) async {
    final currency = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final hasBalance = c.balance.abs() >= 0.005;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        icon: Icon(
          hasBalance ? Icons.lock_outline_rounded : Icons.person_remove_rounded,
          color: hasBalance ? AppColors.warningAmber : AppColors.dangerRed,
        ),
        title: Text(hasBalance ? 'Müşteri silinemez' : 'Müşteriyi Sil'),
        content: Text(
          hasBalance
              ? '"${c.fullName}" müşterisinin ${currency.format(c.balance)} açık cari bakiyesi var. '
                    'Önce tahsilat/mahsup ile bakiyeyi kapatın.'
              : '"${c.fullName}" arşivlenecek. Servis geçmişi ve araç kayıtları korunur, '
                    'müşteri listelerde görünmez. Onaylıyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: Text(hasBalance ? 'Kapat' : 'Vazgeç'),
          ),
          if (!hasBalance)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.dangerRed,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Evet, Sil'),
            ),
        ],
      ),
    );
    if (ok != true || !mounted || _isDeletingCustomer) return;
    setState(() => _isDeletingCustomer = true);
    try {
      await ref.read(torosRepositoryProvider).deleteServiceCustomer(c.id);
      ref.invalidate(serviceCustomersProvider);
      if (!mounted) return;
      AppSnackBar.showSuccess(context, '"${c.fullName}" arşivlendi.');
      Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Müşteri silinemedi: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isDeletingCustomer = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync =
        ref.watch(serviceCustomerDetailProvider(widget.serviceCustomerId));
    final currentUser = ref.watch(authStateProvider);
    final canLinkOnPar = currentUser?.isAdmin ?? false;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Servis Müşteri Kartı'),
        actions: [
          detailAsync.maybeWhen(
            data: (detail) => canLinkOnPar
                ? IconButton(
                    icon: const Icon(Icons.link_rounded),
                    tooltip: 'Opsiyonel OnPar Cari Köprüsü',
                    onPressed: () => _showLinkOnparModal(detail.customer),
                  )
                : const SizedBox.shrink(),
            orElse: () => const SizedBox.shrink(),
          ),
          if (canLinkOnPar)
            detailAsync.maybeWhen(
              data: (detail) => IconButton(
                icon: const Icon(Icons.balance_rounded),
                tooltip: 'Cari Bakiye Düzelt (Borç/Alacak Ayarla)',
                onPressed: () async {
                  final done = await showBalanceAdjustDialog(
                    context,
                    customerName: detail.customer.fullName,
                    currentBalance: detail.customer.balance,
                    onSubmit: (nb, note) => ref
                        .read(torosRepositoryProvider)
                        .adjustServiceCustomerBalance(
                          detail.customer.id,
                          newBalance: nb,
                          note: note,
                        ),
                  );
                  if (done) {
                    ref.invalidate(
                      serviceCustomerDetailProvider(widget.serviceCustomerId),
                    );
                    ref.invalidate(serviceCustomersProvider);
                    if (context.mounted) {
                      AppSnackBar.showSuccess(context, 'Cari bakiye düzeltildi.');
                    }
                  }
                },
              ),
              orElse: () => const SizedBox.shrink(),
            ),
          if (canLinkOnPar)
            detailAsync.maybeWhen(
              data: (detail) => IconButton(
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.dangerRed,
                ),
                tooltip: 'Müşteriyi Sil (Arşivle)',
                onPressed: _isDeletingCustomer
                    ? null
                    : () => _confirmDeleteCustomer(detail.customer),
              ),
              orElse: () => const SizedBox.shrink(),
            ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () => ref.invalidate(
              serviceCustomerDetailProvider(widget.serviceCustomerId),
            ),
          ),
        ],
      ),
      body: detailAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => StateFeedbackWidget.error(
          error: err,
          onRetry: () => ref.invalidate(
            serviceCustomerDetailProvider(widget.serviceCustomerId),
          ),
        ),
        data: (detail) {
          final c = detail.customer;

          return LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 860;

              return Column(
                children: [
                  // ── ÜST MÜŞTERİ & BAKİYE PANELİ ──
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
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
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: AppColors.energeticOrange
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: AppColors.energeticOrange
                                      .withValues(alpha: 0.3),
                                ),
                              ),
                              child: Icon(
                                c.isCorporate
                                    ? Icons.business_outlined
                                    : Icons.person_outline_rounded,
                                color: AppColors.energeticOrange,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.displayTitle,
                                  style: TextStyle(
                                    color: AppColors.textPrimary(context),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                                Text(
                                  c.phone ?? 'Telefon kayıtlı değil',
                                  style: ErpTheme.tabular(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textSecondary(context),
                                  ),
                                ),
                                if (c.linkedOnparCustomerName != null) ...[
                                  const SizedBox(height: 4),
                                  ErpStatusBadge(
                                    label:
                                        'OnPar Köprü: ${c.linkedOnparCustomerName} (${_currencyFormat.format(c.linkedOnparBalance)})',
                                    color: AppColors.accentBlue,
                                    showDot: false,
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'TOROS SERVİS BAKİYESİ',
                                  style: TextStyle(
                                    color: AppColors.textTertiary(context),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                Text(
                                  _currencyFormat.format(c.balance),
                                  style: ErpTheme.tabular(
                                    color: c.balance > 0
                                        ? AppColors.dangerRed
                                        : AppColors.successGreen,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.successGreen,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () =>
                                  _showTransactionModal(c, 'TAHSILAT'),
                              icon: const Icon(
                                Icons.payments_outlined,
                                size: 16,
                              ),
                              label: const Text('Tahsilat'),
                            ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.energeticOrange,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => NewWorkOrderPage(
                                      initialServiceCustomer: c,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(
                                Icons.add_task_rounded,
                                size: 16,
                              ),
                              label: const Text('Yeni İş'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // ── 3 SEKMELİ DETAY GÖRÜNÜMÜ ──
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
                      tabs: [
                        Tab(text: 'Araçları (${detail.vehicles.length})'),
                        Tab(text: 'İş Emirleri (${detail.workOrders.length})'),
                        Tab(text: 'Cari (${detail.transactions.length})'),
                      ],
                    ),
                  ),

                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        // 1. ARAÇLARI
                        detail.vehicles.isEmpty
                            ? StateFeedbackWidget.empty(
                                icon: Icons.directions_car_outlined,
                                title: 'Kayıtlı Araç Yok',
                                message:
                                    'Bu müşteri için yeni iş emri açtığınızda aracı otomatik bağlanır.',
                              )
                            : isDesktop
                                ? Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: ErpDataTable(
                                      columns: const [
                                        ErpTableColumn(
                                          label: 'Plaka',
                                          fixedWidth: 155,
                                        ),
                                        ErpTableColumn(
                                          label: 'Marka / Model',
                                          flex: 3,
                                        ),
                                        ErpTableColumn(
                                          label: 'Son KM',
                                          fixedWidth: 130,
                                          alignment: Alignment.centerRight,
                                        ),
                                        ErpTableColumn(
                                          label: 'Servis Sayısı',
                                          fixedWidth: 120,
                                          alignment: Alignment.centerRight,
                                        ),
                                        ErpTableColumn(
                                          label: 'İşlem',
                                          fixedWidth: 130,
                                          alignment: Alignment.centerRight,
                                        ),
                                      ],
                                      items: detail.vehicles,
                                      onRowTap: (v) {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                TorosVehicleDetailPage(
                                              vehicleId: v.id,
                                            ),
                                          ),
                                        );
                                      },
                                      rowBuilder: (context, v, _) => [
                                        ErpPlateBadge(
                                          plate: v.plateNumber,
                                          compact: true,
                                        ),
                                        Text(
                                          v.fullTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                            color:
                                                AppColors.textPrimary(context),
                                          ),
                                        ),
                                        Text(
                                          '${v.mileage} KM',
                                          style: ErpTheme.tabular(
                                            fontSize: 13,
                                            color: AppColors.textSecondary(
                                              context,
                                            ),
                                          ),
                                        ),
                                        ErpCodePill(
                                          text: '${v.workOrderCount} SERVİS',
                                        ),
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            minimumSize: const Size(0, 30),
                                          ),
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    NewWorkOrderPage(
                                                  initialPlate: v.plateNumber,
                                                  initialServiceCustomer: c,
                                                ),
                                              ),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.add_rounded,
                                            size: 14,
                                          ),
                                          label: const Text(
                                            'İş Aç',
                                            style: TextStyle(fontSize: 12),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : ListView.separated(
                                    padding: const EdgeInsets.all(16),
                                    itemCount: detail.vehicles.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (_, idx) {
                                      final v = detail.vehicles[idx];
                                      return Container(
                                        decoration: BoxDecoration(
                                          color: AppColors.surface(context),
                                          borderRadius: BorderRadius.circular(
                                            ErpTheme.cardRadius,
                                          ),
                                          border: Border.all(
                                            color: AppColors.border(context),
                                          ),
                                        ),
                                        child: Material(
                                          type: MaterialType.transparency,
                                          child: ListTile(
                                            leading: ErpPlateBadge(
                                              plate: v.plateNumber,
                                              compact: true,
                                            ),
                                            title: Text(
                                              v.fullTitle,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13.5,
                                                color: AppColors.textPrimary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                            subtitle: Text(
                                              '${v.mileage} KM • ${v.workOrderCount} Servis',
                                              style: ErpTheme.tabular(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                                color: AppColors.textSecondary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                            trailing: IconButton(
                                              icon: const Icon(
                                                Icons.add_circle_outline_rounded,
                                                color: AppColors.energeticOrange,
                                              ),
                                              tooltip: 'Bu Araçla Yeni İş Emri Aç',
                                              onPressed: () {
                                                Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        NewWorkOrderPage(
                                                      initialPlate: v.plateNumber,
                                                      initialServiceCustomer: c,
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                            onTap: () {
                                              Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      TorosVehicleDetailPage(
                                                    vehicleId: v.id,
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      );
                                    },
                                  ),

                        // 2. İŞ EMİRLERİ
                        detail.workOrders.isEmpty
                            ? StateFeedbackWidget.empty(
                                icon: Icons.assignment_outlined,
                                title: 'İş Emri Geçmişi Yok',
                                message:
                                    'Henüz açılmış bir iş emri bulunmuyor.',
                              )
                            : isDesktop
                                ? Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: ErpDataTable<WorkOrder>(
                                      columns: const [
                                        ErpTableColumn(
                                          label: 'İş Emri No',
                                          fixedWidth: 140,
                                        ),
                                        ErpTableColumn(
                                          label: 'Plaka',
                                          fixedWidth: 150,
                                        ),
                                        ErpTableColumn(
                                          label: 'Servis Türü / Şikayet',
                                          flex: 3,
                                        ),
                                        ErpTableColumn(
                                          label: 'Durum',
                                          fixedWidth: 140,
                                        ),
                                        ErpTableColumn(
                                          label: 'Toplam (₺)',
                                          fixedWidth: 145,
                                          alignment: Alignment.centerRight,
                                        ),
                                      ],
                                      items: detail.workOrders,
                                      onRowTap: (o) {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => WorkOrderDetailPage(
                                              workOrderId: o.id,
                                            ),
                                          ),
                                        );
                                      },
                                      rowBuilder: (context, o, _) => [
                                        ErpCodePill(text: o.orderNumber),
                                        ErpPlateBadge(
                                          plate: o.plateNumber ?? '-',
                                          compact: true,
                                        ),
                                        Text(
                                          '${o.serviceTypeTitleTr}${o.complaints?.isNotEmpty == true ? " — ${o.complaints}" : ""}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: AppColors.textPrimary(
                                              context,
                                            ),
                                          ),
                                        ),
                                        ErpStatusBadge(
                                          label: o.statusTitleTr,
                                          color: AppColors.accentBlue,
                                        ),
                                        Text(
                                          _currencyFormat.format(o.grandTotal),
                                          style: ErpTheme.tabular(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                            color:
                                                AppColors.textPrimary(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : ListView.separated(
                                    padding: const EdgeInsets.all(16),
                                    itemCount: detail.workOrders.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (_, idx) {
                                      final o = detail.workOrders[idx];
                                      return Container(
                                        decoration: BoxDecoration(
                                          color: AppColors.surface(context),
                                          borderRadius: BorderRadius.circular(
                                            ErpTheme.cardRadius,
                                          ),
                                          border: Border.all(
                                            color: AppColors.border(context),
                                          ),
                                        ),
                                        child: Material(
                                          type: MaterialType.transparency,
                                          child: ListTile(
                                            title: Text(
                                              '${o.plateNumber ?? "-"} • ${o.orderNumber}',
                                              style: ErpTheme.tabular(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13.5,
                                                color: AppColors.textPrimary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                            subtitle: Text(
                                              '${o.serviceTypeTitleTr} • ${o.statusTitleTr}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            trailing: Text(
                                              _currencyFormat
                                                  .format(o.grandTotal),
                                              style: ErpTheme.tabular(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14,
                                                color: AppColors.textPrimary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                            onTap: () {
                                              Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      WorkOrderDetailPage(
                                                    workOrderId: o.id,
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      );
                                    },
                                  ),

                        // 3. CARİ HAREKETLER
                        detail.transactions.isEmpty
                            ? StateFeedbackWidget.empty(
                                icon: Icons.receipt_long_outlined,
                                title: 'Cari Hareket Yok',
                                message:
                                    'Servis tahsilatı veya açık hesap hareketleri burada listelenir.',
                              )
                            : isDesktop
                                ? Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: ErpDataTable<
                                        ServiceCustomerTransaction>(
                                      columns: const [
                                        ErpTableColumn(
                                          label: 'Tarih',
                                          fixedWidth: 145,
                                        ),
                                        ErpTableColumn(
                                          label: 'İşlem Türü',
                                          fixedWidth: 150,
                                        ),
                                        ErpTableColumn(
                                          label: 'Ödeme Yöntemi',
                                          fixedWidth: 140,
                                        ),
                                        ErpTableColumn(
                                          label: 'Açıklama',
                                          flex: 3,
                                        ),
                                        ErpTableColumn(
                                          label: 'Tutar (₺)',
                                          fixedWidth: 150,
                                          alignment: Alignment.centerRight,
                                        ),
                                      ],
                                      items: detail.transactions,
                                      rowBuilder: (context, tx, _) {
                                        final isDebt = tx.transactionType ==
                                            'BORCLANDIRMA';
                                        return [
                                          Text(
                                            tx.createdAt != null
                                                ? DateFormat('dd.MM.yyyy HH:mm')
                                                    .format(
                                                    tx.createdAt!.toLocal(),
                                                  )
                                                : '-',
                                            style: ErpTheme.tabular(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.textSecondary(
                                                context,
                                              ),
                                            ),
                                          ),
                                          ErpStatusBadge(
                                            label: tx.transactionType,
                                            color: isDebt
                                                ? AppColors.dangerRed
                                                : AppColors.successGreen,
                                          ),
                                          Text(
                                            tx.transactionType == 'TAHSILAT' &&
                                                    tx.isOnparKasa
                                                ? '${tx.paymentMethod} • OnPar Kasa'
                                                : tx.paymentMethod,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: tx.isOnparKasa
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: tx.isOnparKasa
                                                  ? AppColors.accentBlue
                                                  : AppColors.textSecondary(
                                                      context,
                                                    ),
                                            ),
                                          ),
                                          Text(
                                            tx.description ?? '-',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: AppColors.textPrimary(
                                                context,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '${isDebt ? "+" : "-"}${_currencyFormat.format(tx.amount)}',
                                            style: ErpTheme.tabular(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                              color: isDebt
                                                  ? AppColors.dangerRed
                                                  : AppColors.successGreen,
                                            ),
                                          ),
                                        ];
                                      },
                                    ),
                                  )
                                : ListView.separated(
                                    padding: const EdgeInsets.all(16),
                                    itemCount: detail.transactions.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (_, idx) {
                                      final tx = detail.transactions[idx];
                                      final isDebt =
                                          tx.transactionType == 'BORCLANDIRMA';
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
                                                    '${tx.transactionType} (${tx.paymentMethod}${tx.transactionType == 'TAHSILAT' && tx.isOnparKasa ? ' • OnPar Kasa' : ''})',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 13,
                                                      color:
                                                          AppColors.textPrimary(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    '${tx.description ?? "-"} • ${tx.createdAt != null ? DateFormat("dd.MM.yyyy HH:mm").format(tx.createdAt!.toLocal()) : ""}',
                                                    style: ErpTheme.tabular(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: AppColors
                                                          .textSecondary(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Text(
                                              '${isDebt ? "+" : "-"}${_currencyFormat.format(tx.amount)}',
                                              style: ErpTheme.tabular(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14,
                                                color: isDebt
                                                    ? AppColors.dangerRed
                                                    : AppColors.successGreen,
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
