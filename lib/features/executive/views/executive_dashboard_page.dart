// lib/features/executive/views/executive_dashboard_page.dart

import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../spare_parts/providers/auth_provider.dart';
import '../../spare_parts/providers/price_approvals_provider.dart';
import '../../spare_parts/views/ai_report_page.dart';
import '../../spare_parts/views/app_drawer.dart';
import '../../spare_parts/views/audit_logs_page.dart';
import '../../spare_parts/views/critical_stock_page.dart';
import '../../spare_parts/views/new_sale_page.dart';
import '../../spare_parts/views/price_approvals_page.dart';
import '../../toros/providers/toros_provider.dart';
import '../../toros/views/new_work_order_page.dart';
import '../../toros/views/work_order_detail_page.dart';
import '../models/executive_dashboard_model.dart';
import '../providers/executive_provider.dart';

/// Faz 6: Patron Ekranı (Executive Dashboard)
/// Toros Tamirhane, OnPar Yedek Parça ve Çift Kasa / Virman (Mahsuplaşma)
/// operasyonlarını gerçek zamanlı takip ve tek tuşla yönetim paneli.
class ExecutiveDashboardPage extends ConsumerStatefulWidget {
  const ExecutiveDashboardPage({super.key});

  @override
  ConsumerState<ExecutiveDashboardPage> createState() =>
      _ExecutiveDashboardPageState();
}

class _ExecutiveDashboardPageState
    extends ConsumerState<ExecutiveDashboardPage> {
  Timer? _autoRefreshTimer;
  bool _autoRefreshEnabled = true;
  bool _isTriggeringAgent = false;
  int _selectedActionTab = 0; // 0: Ödeme Bekleyenler, 1: Kritik Stok, 2: Bekleyen Virmanlar
  int? _inlineSettlingTxId;

  final NumberFormat _currency = NumberFormat.currency(
    locale: 'tr_TR',
    symbol: '₺',
    decimalDigits: 2,
  );
  final NumberFormat _currencyCompact = NumberFormat.currency(
    locale: 'tr_TR',
    symbol: '₺',
    decimalDigits: 0,
  );

  static const List<Map<String, String>> _periods = [
    {'key': 'today', 'label': 'Bugün'},
    {'key': 'week', 'label': 'Bu Hafta'},
    {'key': 'month', 'label': 'Bu Ay'},
    {'key': 'all', 'label': 'Tümü'},
  ];

  @override
  void initState() {
    super.initState();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_autoRefreshEnabled && mounted) {
        ref.read(executiveDashboardProvider.notifier).refreshAll(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  void _openTorosWithStatus(String status) {
    ref
        .read(workOrderFilterProvider.notifier)
        .update((s) => s.copyWith(status: status));
    ref
        .read(activeModuleProvider.notifier)
        .switchModule(ActiveErpModule.toros);
  }

  Future<void> _settleSingleInline(ExecutiveIntercompanyTxItem tx) async {
    if (_inlineSettlingTxId != null) return;
    setState(() => _inlineSettlingTxId = tx.id);
    try {
      await ref.read(executiveDashboardProvider.notifier).settleSingle(tx.id);
      if (mounted) {
        AppSnackBar.showSuccess(
          context,
          'Virman #${tx.id} (${_currency.format(tx.amount)}) mahsuplaşıldı.',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Mahsuplaşma hatası: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _inlineSettlingTxId = null);
    }
  }

  String _virmanTypeLabel(String rawType) {
    switch (rawType.toUpperCase()) {
      case 'INTERNAL_PARTS_USAGE_VIRMAN':
        return 'İç Parça Kullanımı';
      case 'REVERSE_TOROS_COLLECTION_VIRMAN':
        return 'OnPar Kasa Tahsilatı (Ters Virman)';
      case 'CROSS_COMPANY_COLLECTION_VIRMAN':
        return 'Çapraz Tahsilat';
      case 'MANUAL_VIRMAN':
        return 'Manuel Virman';
      default:
        return 'Şirketler Arası Virman';
    }
  }

  Future<bool> _showConfirmActionDialog({
    required String title,
    required String message,
    String confirmLabel = 'Onayla',
    Color confirmColor = AppColors.successGreen,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.corporateNavy,
          ),
        ),
        content: Text(message, style: const TextStyle(fontSize: 13.5)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: confirmColor,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dCtx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  // ===========================================================================
  // GÖREV 2: GÜN SONU MAHSUPLAŞMA MODALI (Çift Kasa & Virman Merkezi)
  // ===========================================================================
  void _showEndOfDaySettlementModal() {
    int? modalSettlingTxId;
    bool isBulkSettling = false;
    int modalTab = 0; // 0: Bekleyenler, 1: Son Mahsuplaşılanlar

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 680),
      backgroundColor: AppColors.surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(ErpTheme.modalRadius),
        ),
        side: BorderSide(color: AppColors.border(context)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return Consumer(
            builder: (context, modalRef, _) {
              final summaryAsync = modalRef.watch(executiveDashboardProvider);
              final alertsAsync = modalRef.watch(executiveAlertsProvider);

              final summary = summaryAsync.value;
              final alerts = alertsAsync.value;
              final pendingVirmans = alerts?.pendingVirmans ??
                  summary?.intercompany.pendingTransactions ??
                  const <ExecutiveIntercompanyTxItem>[];
              final recentSettled =
                  summary?.intercompany.recentSettledTransactions ??
                      const <ExecutiveIntercompanyTxItem>[];
              final pendingTotal = alerts?.pendingVirmansTotal ??
                  summary?.intercompany.pendingSettlementTotal ??
                  0.0;
              final torosKasa = summary?.intercompany.torosKasaBalance ?? 0.0;
              final onparKasa = summary?.intercompany.onparKasaBalance ?? 0.0;
              final netAfter =
                  summary?.intercompany.torosNetCashAfterVirman ??
                      (torosKasa - pendingTotal);

              return DraggableScrollableSheet(
                initialChildSize: 0.76,
                minChildSize: 0.45,
                maxChildSize: 0.92,
                expand: false,
                builder: (context, scrollCtrl) => Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.energeticOrange
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.swap_horizontal_circle_rounded,
                              color: AppColors.energeticOrange,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Gün Sonu Mahsuplaşma Merkezi',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary(context),
                                  ),
                                ),
                                Text(
                                  'Toros Kasası ↔ OnPar Kasası Virman & Mahsup',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Özet Çift Kasa Şeridi
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle(context),
                          borderRadius:
                              BorderRadius.circular(ErpTheme.cardRadius),
                          border: Border.all(color: AppColors.border(context)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _buildModalMetric(
                                'Toros Kasa',
                                _currency.format(torosKasa),
                                AppColors.textPrimary(context),
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 34,
                              color: AppColors.border(context),
                            ),
                            Expanded(
                              child: _buildModalMetric(
                                'OnPar Kasa',
                                _currency.format(onparKasa),
                                AppColors.accentBlue,
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 34,
                              color: AppColors.border(context),
                            ),
                            Expanded(
                              child: _buildModalMetric(
                                'Bekleyen Virman',
                                _currency.format(pendingTotal),
                                pendingTotal > 0
                                    ? AppColors.dangerRed
                                    : AppColors.successGreen,
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 34,
                              color: AppColors.border(context),
                            ),
                            Expanded(
                              child: _buildModalMetric(
                                'Toros Net',
                                _currency.format(netAfter),
                                netAfter < 0
                                    ? AppColors.dangerRed
                                    : AppColors.successGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Aksiyon Satırı: Manuel Virman + Tümünü Mahsuplaştır
                      Row(
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.textPrimary(context),
                              side: BorderSide(color: AppColors.border(context)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  ErpTheme.buttonRadius,
                                ),
                              ),
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _showManualVirmanModal();
                            },
                            icon: const Icon(Icons.add_card_rounded, size: 17),
                            label: const Text('Manuel Virman'),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: pendingVirmans.isNotEmpty
                                    ? AppColors.successGreen
                                    : Colors.grey.shade300,
                                foregroundColor: pendingVirmans.isNotEmpty
                                    ? Colors.white
                                    : Colors.grey.shade600,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: (pendingVirmans.isEmpty ||
                                      isBulkSettling)
                                  ? null
                                  : () async {
                                      final confirmed =
                                          await _showConfirmActionDialog(
                                        title: 'Toplu Mahsuplaşma Onayı',
                                        message:
                                            '${pendingVirmans.length} adet bekleyen virman (${_currency.format(pendingTotal)}) tek seferde mahsuplaştırılacak ve kasa bakiyeleri güncellenecektir. Devam edilsin mi?',
                                        confirmLabel: 'Tümünü Mahsuplaştır',
                                      );
                                      if (!confirmed || !ctx.mounted) return;

                                      setModalState(
                                        () => isBulkSettling = true,
                                      );
                                      try {
                                        final res = await modalRef
                                            .read(
                                              executiveDashboardProvider
                                                  .notifier,
                                            )
                                            .settleAll();
                                        if (mounted) {
                                          AppSnackBar.showSuccess(
                                            this.context,
                                            '${res.settledCount} adet virman (${_currency.format(res.settledTotal)}) mahsuplaşıldı.',
                                          );
                                        }
                                      } catch (e) {
                                        if (mounted) {
                                          AppSnackBar.showError(
                                            this.context,
                                            'Toplu mahsuplaşma hatası: ${DioErrorHandler.getErrorMessage(e)}',
                                          );
                                        }
                                      } finally {
                                        if (ctx.mounted) {
                                          setModalState(
                                            () => isBulkSettling = false,
                                          );
                                        }
                                      }
                                    },
                              icon: isBulkSettling
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.done_all_rounded,
                                      size: 18,
                                    ),
                              label: Text(
                                pendingVirmans.isEmpty
                                    ? 'Bekleyen Virman Yok'
                                    : 'Tümünü Mahsuplaştır (${pendingVirmans.length})',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Sekme Seçici: Bekleyen vs Son Mahsuplaşılanlar
                      Row(
                        children: [
                          ChoiceChip(
                            label: Text('Bekleyen (${pendingVirmans.length})'),
                            selected: modalTab == 0,
                            selectedColor: AppColors.energeticOrange,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: modalTab == 0
                                  ? Colors.white
                                  : AppColors.textPrimary(context),
                            ),
                            onSelected: (_) =>
                                setModalState(() => modalTab = 0),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: Text(
                              'Son Mahsuplaşılanlar (${recentSettled.length})',
                            ),
                            selected: modalTab == 1,
                            selectedColor: AppColors.successGreen,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: modalTab == 1
                                  ? Colors.white
                                  : AppColors.textPrimary(context),
                            ),
                            onSelected: (_) =>
                                setModalState(() => modalTab = 1),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Liste Alanı
                      Expanded(
                        child: modalTab == 1
                            ? (recentSettled.isEmpty
                                ? const Center(
                                    child: Text(
                                      'Henüz mahsuplaşılan virman geçmişi yok.',
                                      style: TextStyle(color: Colors.grey),
                                    ),
                                  )
                                : ListView.separated(
                                    controller: scrollCtrl,
                                    itemCount: recentSettled.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (context, index) {
                                      final tx = recentSettled[index];
                                      final settledDateStr =
                                          (tx.settledAt ?? tx.createdAt) != null
                                              ? DateFormat('dd.MM.yyyy HH:mm')
                                                  .format(
                                                    (tx.settledAt ??
                                                            tx.createdAt)!
                                                        .toLocal(),
                                                  )
                                              : '-';
                                      return Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: AppColors.successGreen
                                              .withValues(alpha: 0.08),
                                          borderRadius: BorderRadius.circular(
                                            ErpTheme.cardRadius,
                                          ),
                                          border: Border.all(
                                            color: AppColors.successGreen
                                                .withValues(alpha: 0.3),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.verified_rounded,
                                              color: AppColors.successGreen,
                                              size: 20,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '#${tx.id} • ${tx.sourceCompany} → ${tx.targetCompany} (${_virmanTypeLabel(tx.transactionType)})',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 12.5,
                                                      color: AppColors
                                                          .textPrimary(context),
                                                    ),
                                                  ),
                                                  Text(
                                                    '${tx.paymentMethod} • $settledDateStr${tx.workOrderNumber != null ? ' • #${tx.workOrderNumber}' : ''}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: AppColors
                                                          .textSecondary(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              _currency.format(tx.amount),
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w900,
                                                fontSize: 14,
                                                color: AppColors.successGreen,
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ))
                            : pendingVirmans.isEmpty
                                ? Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.verified_rounded,
                                          size: 52,
                                          color: AppColors.successGreen
                                              .withValues(alpha: 0.75),
                                        ),
                                        const SizedBox(height: 10),
                                        const Text(
                                          'Tüm virmanlar mahsuplaştırıldı!',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.bold,
                                            color: AppColors.corporateNavy,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        const Text(
                                          'Toros ve OnPar kasaları şu an tamamen dengede.',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : ListView.separated(
                                    controller: scrollCtrl,
                                    itemCount: pendingVirmans.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 10),
                                    itemBuilder: (context, index) {
                                      final tx = pendingVirmans[index];
                                      final isSettling =
                                          modalSettlingTxId == tx.id;
                                      final dateStr = tx.createdAt != null
                                          ? DateFormat('dd.MM.yyyy HH:mm')
                                              .format(tx.createdAt!.toLocal())
                                          : '-';

                                      return Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceSubtle(context),
                                          borderRadius: BorderRadius.circular(
                                            ErpTheme.cardRadius,
                                          ),
                                          border: Border.all(
                                            color: (tx.isTorosToOnpar
                                                    ? AppColors.energeticOrange
                                                    : AppColors.accentBlue)
                                                .withValues(alpha: 0.38),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 6,
                                                          vertical: 2,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: AppColors
                                                              .corporateNavy,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(5),
                                                        ),
                                                        child: Text(
                                                          '#${tx.id}',
                                                          style:
                                                              const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 10,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Flexible(
                                                        child: Container(
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            horizontal: 6,
                                                            vertical: 2,
                                                          ),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: (tx.isTorosToOnpar
                                                                    ? AppColors
                                                                        .energeticOrange
                                                                    : AppColors
                                                                        .accentBlue)
                                                                .withValues(
                                                              alpha: 0.14,
                                                            ),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                              5,
                                                            ),
                                                          ),
                                                          child: Text(
                                                            _virmanTypeLabel(
                                                              tx.transactionType,
                                                            ),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              color: tx
                                                                      .isTorosToOnpar
                                                                  ? AppColors
                                                                      .energeticOrange
                                                                  : AppColors
                                                                      .accentBlue,
                                                              fontSize: 10,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Expanded(
                                                        child: Text(
                                                          tx.customerName ??
                                                              '${tx.sourceCompany} → ${tx.targetCompany}',
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            fontSize: 13.5,
                                                            color: AppColors
                                                                .textPrimary(
                                                              context,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    '${tx.sourceCompany} → ${tx.targetCompany} • ${tx.paymentMethod} • $dateStr${tx.workOrderNumber != null ? ' • #${tx.workOrderNumber}' : ''}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: AppColors
                                                          .textSecondary(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                  if (tx.description != null &&
                                                      tx.description!
                                                          .isNotEmpty)
                                                    Text(
                                                      tx.description!,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: AppColors
                                                            .textTertiary(
                                                          context,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                Text(
                                                  _currency.format(tx.amount),
                                                  style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w900,
                                                    color: AppColors.dangerRed,
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                SizedBox(
                                                  height: 32,
                                                  child: ElevatedButton.icon(
                                                    style: ElevatedButton
                                                        .styleFrom(
                                                      backgroundColor: AppColors
                                                          .successGreen,
                                                      foregroundColor:
                                                          Colors.white,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 10,
                                                      ),
                                                      shape:
                                                          RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(8),
                                                      ),
                                                    ),
                                                    onPressed: isSettling
                                                        ? null
                                                        : () async {
                                                            setModalState(
                                                              () =>
                                                                  modalSettlingTxId =
                                                                      tx.id,
                                                            );
                                                            try {
                                                              await modalRef
                                                                  .read(
                                                                    executiveDashboardProvider
                                                                        .notifier,
                                                                  )
                                                                  .settleSingle(
                                                                    tx.id,
                                                                  );
                                                              if (mounted) {
                                                                AppSnackBar
                                                                    .showSuccess(
                                                                  this.context,
                                                                  'Virman #${tx.id} mahsuplaşıldı.',
                                                                );
                                                              }
                                                            } catch (e) {
                                                              if (mounted) {
                                                                AppSnackBar
                                                                    .showError(
                                                                  this.context,
                                                                  'Hata: ${DioErrorHandler.getErrorMessage(e)}',
                                                                );
                                                              }
                                                            } finally {
                                                              if (ctx.mounted) {
                                                                setModalState(
                                                                  () =>
                                                                      modalSettlingTxId =
                                                                          null,
                                                                );
                                                              }
                                                            }
                                                          },
                                                    icon: isSettling
                                                        ? const SizedBox(
                                                            width: 13,
                                                            height: 13,
                                                            child:
                                                                CircularProgressIndicator(
                                                              strokeWidth: 2,
                                                              color:
                                                                  Colors.white,
                                                            ),
                                                          )
                                                        : const Icon(
                                                            Icons.check_rounded,
                                                            size: 15,
                                                          ),
                                                    label: const Text(
                                                      'Mahsuplaştır',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildModalMetric(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  void _showManualVirmanModal() {
    String direction = 'TOROS_TO_ONPAR';
    String paymentMethod = 'Nakit';
    final amountController = TextEditingController();
    final descController = TextEditingController();
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: AppColors.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final isTorosToOnpar = direction == 'TOROS_TO_ONPAR';
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              top: 20,
              left: 20,
              right: 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Manuel Kasa Virmanı / Transfer',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.corporateNavy,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildDirectionOption(
                          title: 'Toros → OnPar',
                          subtitle: 'Toros kasadan çıkış',
                          isSelected: isTorosToOnpar,
                          color: AppColors.energeticOrange,
                          onTap: () =>
                              setModalState(() => direction = 'TOROS_TO_ONPAR'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildDirectionOption(
                          title: 'OnPar → Toros',
                          subtitle: 'Toros kasaya takviye',
                          isSelected: !isTorosToOnpar,
                          color: AppColors.accentBlue,
                          onTap: () =>
                              setModalState(() => direction = 'ONPAR_TO_TOROS'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: amountController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Tutar (₺)',
                            prefixIcon: const Icon(Icons.currency_lira),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: paymentMethod,
                          decoration: InputDecoration(
                            labelText: 'Yöntem',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Nakit',
                              child: Text('Nakit'),
                            ),
                            DropdownMenuItem(
                              value: 'Havale/EFT',
                              child: Text('Havale / EFT'),
                            ),
                            DropdownMenuItem(
                              value: 'Kredi Kartı',
                              child: Text('Kredi Kartı'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setModalState(() => paymentMethod = v);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descController,
                    decoration: InputDecoration(
                      labelText: 'Açıklama (Opsiyonel)',
                      hintText: 'Örn: Gün sonu nakit virmanı',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.corporateNavy,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: isSubmitting
                          ? null
                          : () async {
                              final amount = double.tryParse(
                                amountController.text.replaceAll(',', '.'),
                              );
                              if (amount == null || amount <= 0) {
                                AppSnackBar.showError(
                                  this.context,
                                  'Geçerli bir tutar giriniz.',
                                );
                                return;
                              }
                              final dirLabel = isTorosToOnpar
                                  ? 'Toros Kasası → OnPar Kasası'
                                  : 'OnPar Kasası → Toros Kasası';
                              final confirmed = await _showConfirmActionDialog(
                                title: 'Manuel Virman Onayı',
                                message:
                                    '$dirLabel yönünde ${_currency.format(amount)} ($paymentMethod) transfer kaydedilecektir. Onaylıyor musunuz?',
                                confirmLabel: 'Transferi Onayla',
                                confirmColor: AppColors.corporateNavy,
                              );
                              if (!confirmed || !ctx.mounted) return;
                              setModalState(() => isSubmitting = true);
                              try {
                                final msg = await ref
                                    .read(executiveDashboardProvider.notifier)
                                    .createManualVirman(
                                      direction: direction,
                                      amount: amount,
                                      paymentMethod: paymentMethod,
                                      description: descController.text,
                                    );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  AppSnackBar.showSuccess(this.context, msg);
                                }
                              } catch (e) {
                                if (mounted) {
                                  AppSnackBar.showError(
                                    this.context,
                                    'Transfer başarısız: ${DioErrorHandler.getErrorMessage(e)}',
                                  );
                                }
                              } finally {
                                if (ctx.mounted) {
                                  setModalState(() => isSubmitting = false);
                                }
                              }
                            },
                      icon: const Icon(Icons.send_rounded),
                      label: Text(
                        isSubmitting ? 'İşleniyor...' : 'Virmanı Kaydet',
                        style: const TextStyle(fontWeight: FontWeight.bold),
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

  Widget _buildDirectionOption({
    required String title,
    required String subtitle,
    required bool isSelected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: 0.12)
              : AppColors.surfaceSubtle(context),
          borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
          border: Border.all(
            color: isSelected ? color : AppColors.border(context),
            width: isSelected ? 1.6 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: isSelected ? color : AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _triggerPricingAgent() async {
    if (_isTriggeringAgent) return;
    setState(() => _isTriggeringAgent = true);
    try {
      final msg = await ref
          .read(pendingApprovalsProvider.notifier)
          .triggerAgentRun(dryRun: false);
      await ref
          .read(executiveDashboardProvider.notifier)
          .refreshAll(silent: true);
      if (mounted) {
        AppSnackBar.showSuccess(context, msg);
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Fiyat ajanı başlatılamadı: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isTriggeringAgent = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider);
    final selectedPeriod = ref.watch(executivePeriodProvider);
    final chartDays = ref.watch(executiveChartDaysProvider);
    final summaryAsync = ref.watch(executiveDashboardProvider);
    final chartAsync = ref.watch(executiveRevenueChartProvider);
    final alertsAsync = ref.watch(executiveAlertsProvider);

    final isDesktopShell = MediaQuery.sizeOf(context).width >= 960;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      drawer: isDesktopShell ? null : const AppDrawer(),
      appBar: AppBar(
        automaticallyImplyLeading: !isDesktopShell,
        elevation: 0,
        centerTitle: false,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.corporateNavy,
                borderRadius: BorderRadius.circular(5),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    color: AppColors.energeticOrange,
                    size: 13,
                  ),
                  SizedBox(width: 4),
                  Text(
                    'PATRON',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                      letterSpacing: 0.6,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'Executive Dashboard',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (!isDesktopShell)
            IconButton(
              icon: Icon(
                ref.watch(themeModeProvider) == ThemeMode.dark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
              ),
              tooltip: 'Açık / Koyu Tema',
              onPressed: () =>
                  ref.read(themeModeProvider.notifier).toggleTheme(),
            ),
          Tooltip(
            message: _autoRefreshEnabled
                ? 'Canlı Yenileme Açık (30sn)'
                : 'Canlı Yenileme Kapalı',
            child: InkWell(
              onTap: () =>
                  setState(() => _autoRefreshEnabled = !_autoRefreshEnabled),
              borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 11),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _autoRefreshEnabled
                      ? AppColors.successGreen.withValues(alpha: 0.10)
                      : AppColors.surfaceSubtle(context),
                  borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                  border: Border.all(
                    color: _autoRefreshEnabled
                        ? AppColors.successGreen.withValues(alpha: 0.3)
                        : AppColors.border(context),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _autoRefreshEnabled
                            ? AppColors.successGreen
                            : AppColors.textMuted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _autoRefreshEnabled ? 'CANLI' : 'DURAKLAT',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: _autoRefreshEnabled
                            ? AppColors.successGreen
                            : AppColors.textTertiary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () =>
                ref.read(executiveDashboardProvider.notifier).refreshAll(),
          ),
        ],
      ),
      body: summaryAsync.when(
        loading: () => const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: AppColors.corporateNavy),
              SizedBox(height: 14),
              Text(
                'Patron Ekranı verileri hazırlanıyor...',
                style: TextStyle(color: AppColors.textDark, fontSize: 13),
              ),
            ],
          ),
        ),
        error: (err, _) => StateFeedbackWidget.error(
          error: err,
          customTitle: 'Patron Paneli Yüklenemedi',
          onRetry: () =>
              ref.read(executiveDashboardProvider.notifier).refreshAll(),
        ),
        data: (summary) => LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 880;
            final isTablet = constraints.maxWidth >= 600;
            final hPad = isWide ? 28.0 : 16.0;

            return RefreshIndicator(
              color: AppColors.corporateNavy,
              onRefresh: () => ref
                  .read(executiveDashboardProvider.notifier)
                  .refreshAll(silent: true),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 40),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1360),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. ÜST KARŞILAMA + DÖNEM FİLTRESİ (Bugün / Bu Hafta / Bu Ay / Tümü)
                        _buildTopPeriodBanner(
                          summary,
                          user?.username ?? 'Patron',
                          selectedPeriod,
                          isWide,
                        ),
                        const SizedBox(height: 18),

                        // 2. 4 ANA FİNANSAL KPI KARTI (RESPONSIVE GRID)
                        _buildPrimaryKpiGrid(
                          summary,
                          isWide: isWide,
                          isTablet: isTablet,
                        ),
                        const SizedBox(height: 20),

                        // 3. GELİR KARŞILAŞTIRMA GRAFİĞİ (fl_chart 7 / 30 Gün) + HIZLI AKSİYONLAR
                        if (isWide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 7,
                                child: _buildRevenueChartCard(
                                  chartAsync,
                                  chartDays,
                                ),
                              ),
                              const SizedBox(width: 18),
                              Expanded(
                                flex: 4,
                                child: _buildQuickExecutiveActionsCard(summary),
                              ),
                            ],
                          )
                        else ...[
                          _buildRevenueChartCard(chartAsync, chartDays),
                          const SizedBox(height: 16),
                          _buildQuickExecutiveActionsCard(summary),
                        ],
                        const SizedBox(height: 20),

                        // 4. OPERASYONEL AKSİYON MERKEZİ (Ödeme Bekleyenler / Kritik Stok / Virmanlar)
                        _buildOperationalActionCenter(alertsAsync, isWide),
                        const SizedBox(height: 20),

                        // 5. İKİ ŞİRKET DETAY KARTLARI + CANLI DENETİM AKIŞI
                        if (isWide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _buildCompanyDetailComparison(summary),
                              ),
                              const SizedBox(width: 18),
                              Expanded(
                                child: _buildLiveAuditFeedCard(
                                  summary.recentActivities,
                                ),
                              ),
                            ],
                          )
                        else ...[
                          _buildCompanyDetailComparison(summary),
                          const SizedBox(height: 16),
                          _buildLiveAuditFeedCard(summary.recentActivities),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // ===========================================================================
  // 1. ÜST KARŞILAMA & DÖNEM FİLTRESİ
  // ===========================================================================
  Widget _buildTopPeriodBanner(
    ExecutiveDashboardSummaryData data,
    String username,
    String selectedPeriod,
    bool isWide,
  ) {
    final c = data.consolidated;
    final updatedStr =
        DateFormat('HH:mm:ss', 'tr_TR').format(data.generatedAt.toLocal());

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isWide ? 18 : 14),
      decoration: BoxDecoration(
        color: AppColors.corporateNavy,
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: const Color(0xFF1E293B), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hoş geldiniz, $username',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Konsolide Ciro: ${_currency.format(c.totalRevenue)} • Son Güncelleme: $updatedStr',
                    style: ErpTheme.tabular(
                      color: const Color(0xFF94A3B8),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _periods.map((p) {
                  final isSel = selectedPeriod == p['key'];
                  return ChoiceChip(
                    label: Text(
                      p['label']!,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                        color: isSel ? Colors.white : const Color(0xFFCBD5E1),
                      ),
                    ),
                    selected: isSel,
                    selectedColor: AppColors.energeticOrange,
                    backgroundColor: const Color(0xFF1E293B),
                    side: BorderSide(
                      color: isSel
                          ? AppColors.energeticOrange
                          : const Color(0xFF334155),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                    ),
                    showCheckmark: false,
                    onSelected: (selected) {
                      if (selected) {
                        ref
                            .read(executivePeriodProvider.notifier)
                            .setPeriod(p['key']!);
                      }
                    },
                  );
                }).toList(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildHeroStatPill(
                'OnPar Kasa',
                _currencyCompact.format(c.onparKasaBalance),
                AppColors.accentBlue,
              ),
              _buildHeroStatPill(
                'Toplam Kasa',
                _currencyCompact.format(c.totalCashBalance),
                AppColors.energeticOrange,
              ),
              _buildHeroStatPill(
                'Toplam Alacak',
                _currencyCompact.format(c.totalReceivables),
                AppColors.warningAmber,
              ),
              _buildHeroStatPill(
                'Tedarikçi Borcu',
                _currencyCompact.format(c.totalSupplierPayables),
                AppColors.dangerRed,
              ),
              _buildHeroStatPill(
                'Bugün Mahsuplaşılan',
                _currencyCompact.format(c.settledTodayTotal),
                AppColors.successGreen,
              ),
              _buildHeroStatPill(
                'Net Pozisyon',
                _currencyCompact.format(c.netWorkingPosition),
                c.netWorkingPosition >= 0
                    ? AppColors.successGreen
                    : AppColors.dangerRed,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroStatPill(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            '$label: ',
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
          ),
          Text(
            value,
            style: ErpTheme.tabular(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 2. 4 ANA FİNANSAL KPI KARTI (RESPONSIVE GRID)
  // ===========================================================================
  Widget _buildPrimaryKpiGrid(
    ExecutiveDashboardSummaryData data, {
    required bool isWide,
    required bool isTablet,
  }) {
    final toros = data.toros;
    final onpar = data.onpar;
    final ic = data.intercompany;
    final hasPendingVirman = ic.pendingSettlementTotal > 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = isWide ? 4 : (isTablet ? 2 : 1);
        const spacing = 14.0;
        final cardWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            // KPI 1: TOROS TAMİRHANE CİROSU
            _buildKpiCard(
              width: cardWidth,
              title: 'Toros Tamirhane Cirosu',
              value: _currency.format(toros.periodRevenue),
              icon: Icons.car_repair_rounded,
              accentColor: AppColors.energeticOrange,
              badgeText: toros.urgentActiveCount > 0
                  ? '${toros.urgentActiveCount} ACİL'
                  : '${toros.activeWorkOrdersCount} Aktif',
              badgeColor: toros.urgentActiveCount > 0
                  ? AppColors.dangerRed
                  : AppColors.energeticOrange,
              subLines: [
                'İşçilik: ${_currencyCompact.format(toros.periodLaborRevenue)} • Parça: ${_currencyCompact.format(toros.periodPartsRevenue)}',
                'Tahsilat: ${_currencyCompact.format(toros.periodCollectedAmount)} • Cari Alacak: ${_currencyCompact.format(toros.torosCustomersReceivable)}',
              ],
              onTap: () => ref
                  .read(activeModuleProvider.notifier)
                  .switchModule(ActiveErpModule.toros),
            ),

            // KPI 2: ONPAR YEDEK PARÇA CİROSU (Çift Ciro Korumalı Net Dış Ciro + İç Virman Kırılımı)
            _buildKpiCard(
              width: cardWidth,
              title: 'OnPar Yedek Parça Cirosu',
              value: _currency.format(onpar.periodRevenue),
              icon: Icons.inventory_2_rounded,
              accentColor: AppColors.accentBlue,
              badgeText: '${onpar.lowStockTotalCount} Kritik Stok',
              badgeColor: onpar.lowStockTotalCount > 0
                  ? AppColors.dangerRed
                  : AppColors.successGreen,
              subLines: [
                if (onpar.internalVirmanRevenue > 0)
                  'Toros İç Virman Satışı: ${_currencyCompact.format(onpar.internalVirmanRevenue)} (Çift ciro hariç)'
                else
                  'Stok Değeri: ${_currencyCompact.format(onpar.inventoryCostValue)} / ${_currencyCompact.format(onpar.inventoryRetailValue)}',
                'Veresiye Alacak: ${_currencyCompact.format(onpar.customersReceivable)} • ${onpar.periodItemsSold} ad.',
              ],
              onTap: () => ref
                  .read(activeModuleProvider.notifier)
                  .switchModule(ActiveErpModule.onPar),
            ),

            // KPI 3: TOROS KASA BAKİYESİ
            _buildKpiCard(
              width: cardWidth,
              title: 'Toros Kasa Bakiyesi',
              value: _currency.format(ic.torosKasaBalance),
              icon: Icons.account_balance_wallet_rounded,
              accentColor: AppColors.successGreen,
              badgeText: 'ANLIK NAKİT',
              badgeColor: AppColors.successGreen,
              subLines: [
                'OnPar Kasa: ${_currencyCompact.format(ic.onparKasaBalance)} • Toplam: ${_currencyCompact.format(ic.totalCashBalance)}',
                'Virman Sonrası Toros Net: ${_currency.format(ic.torosNetCashAfterVirman)}',
              ],
              onTap: _showEndOfDaySettlementModal,
            ),

            // KPI 4: BEKLEYEN ŞİRKETLER ARASI VİRMAN (ÇİFT YÖNLÜ) -> GÜN SONU MAHSUPLAŞMA MODALI
            _buildKpiCard(
              width: cardWidth,
              title: 'Bekleyen Şirketler Arası Virman',
              value: _currency.format(ic.pendingSettlementTotal),
              icon: Icons.swap_horizontal_circle_rounded,
              accentColor: hasPendingVirman
                  ? AppColors.dangerRed
                  : AppColors.successGreen,
              badgeText: hasPendingVirman
                  ? '${ic.pendingSettlementCount} İŞLEM • MAHSUPLAŞTIR ›'
                  : 'DENGEDE',
              badgeColor: hasPendingVirman
                  ? AppColors.energeticOrange
                  : AppColors.successGreen,
              highlighted: hasPendingVirman,
              subLines: [
                hasPendingVirman
                    ? (ic.pendingOnparToTorosTotal > 0
                        ? 'T→O: ${_currencyCompact.format(ic.pendingTorosToOnparTotal)} • O→T: ${_currencyCompact.format(ic.pendingOnparToTorosTotal)}'
                        : 'Gün sonu mahsuplaşması için karta dokunun')
                    : 'Bekleyen şirketler arası virman borcu yok',
                'Toplam Mahsuplaşılan: ${_currencyCompact.format(ic.settledTotal)}',
              ],
              onTap: _showEndOfDaySettlementModal,
            ),
          ],
        );
      },
    );
  }

  Widget _buildKpiCard({
    required double width,
    required String title,
    required String value,
    required IconData icon,
    required Color accentColor,
    required String badgeText,
    required Color badgeColor,
    required List<String> subLines,
    bool highlighted = false,
    VoidCallback? onTap,
  }) {
    return SizedBox(
      width: width,
      child: Material(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
          child: Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
              border: Border.all(
                color: highlighted
                    ? AppColors.energeticOrange
                    : AppColors.border(context),
                width: highlighted ? 1.4 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(ErpTheme.buttonRadius),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Icon(icon, color: accentColor, size: 17),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: ErpStatusBadge(
                          label: badgeText,
                          color: badgeColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: ErpTheme.tabular(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: highlighted
                          ? AppColors.dangerRed
                          : AppColors.textPrimary(context),
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                for (final line in subLines)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ErpTheme.tabular(
                        fontSize: 11,
                        color: highlighted
                            ? AppColors.energeticOrange
                            : AppColors.textTertiary(context),
                        fontWeight:
                            highlighted ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // 3A. GELİR KARŞILAŞTIRMA GRAFİĞİ (fl_chart — 7 Gün Bar / 30 Gün Line)
  // ===========================================================================
  Widget _buildRevenueChartCard(
    AsyncValue<ExecutiveRevenueChartData> chartAsync,
    int selectedDays,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gelir Karşılaştırma Grafiği',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.corporateNavy,
                      ),
                    ),
                    Text(
                      'Toros Tamirhane vs. OnPar Yedek Parça',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment<int>(value: 7, label: Text('7 Gün')),
                  ButtonSegment<int>(value: 30, label: Text('30 Gün')),
                ],
                selected: {selectedDays},
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  textStyle: WidgetStateProperty.all(
                    const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                  ),
                ),
                onSelectionChanged: (selection) {
                  if (selection.isNotEmpty) {
                    ref
                        .read(executiveChartDaysProvider.notifier)
                        .setDays(selection.first);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          chartAsync.when(
            loading: () => const SizedBox(
              height: 220,
              child: Center(
                child: CircularProgressIndicator(
                  color: AppColors.corporateNavy,
                ),
              ),
            ),
            error: (err, _) => SizedBox(
              height: 180,
              child: Center(
                child: Text(
                  'Grafik yüklenemedi: ${DioErrorHandler.getErrorMessage(err)}',
                  style: const TextStyle(color: AppColors.dangerRed),
                ),
              ),
            ),
            data: (chartData) {
              return Column(
                children: [
                  SizedBox(
                    height: 215,
                    child: chartData.days <= 7
                        ? _buildSevenDayBarChart(chartData)
                        : _buildThirtyDayLineChart(chartData),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 18,
                    runSpacing: 6,
                    children: [
                      _ChartLegend(
                        color: AppColors.energeticOrange,
                        label:
                            'Toros: ${_currencyCompact.format(chartData.torosPeriodTotal)}',
                      ),
                      _ChartLegend(
                        color: AppColors.accentBlue,
                        label:
                            'OnPar: ${_currencyCompact.format(chartData.onparPeriodTotal)}',
                      ),
                      _ChartLegend(
                        color: AppColors.corporateNavy,
                        label:
                            'Toplam: ${_currencyCompact.format(chartData.combinedPeriodTotal)}',
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSevenDayBarChart(ExecutiveRevenueChartData chartData) {
    final pts = chartData.points;
    double maxY = 100.0;
    for (final p in pts) {
      if (p.torosTotal > maxY) maxY = p.torosTotal;
      if (p.onparTotal > maxY) maxY = p.onparTotal;
    }
    maxY = maxY * 1.22;

    return BarChart(
      BarChartData(
        maxY: maxY,
        alignment: BarChartAlignment.spaceAround,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: Colors.grey.shade200, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (val, meta) => Text(
                _formatShortK(val),
                style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (val, meta) {
                final idx = val.toInt();
                if (idx < 0 || idx >= pts.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    pts[idx].label,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => AppColors.corporateNavy,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              if (group.x < 0 || group.x >= pts.length) return null;
              final pt = pts[group.x];
              final isToros = rodIndex == 0;
              return BarTooltipItem(
                '${pt.date}\n${isToros ? 'Toros' : 'OnPar'}: ${_currency.format(rod.toY)}\nToplam: ${_currency.format(pt.combinedTotal)}',
                const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              );
            },
          ),
        ),
        barGroups: List.generate(pts.length, (idx) {
          final p = pts[idx];
          return BarChartGroupData(
            x: idx,
            barsSpace: 4,
            barRods: [
              BarChartRodData(
                toY: p.torosTotal,
                width: 11,
                color: AppColors.energeticOrange,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(4),
                ),
              ),
              BarChartRodData(
                toY: p.onparTotal,
                width: 11,
                color: AppColors.accentBlue,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(4),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _buildThirtyDayLineChart(ExecutiveRevenueChartData chartData) {
    final pts = chartData.points;
    double maxY = 100.0;
    for (final p in pts) {
      if (p.torosTotal > maxY) maxY = p.torosTotal;
      if (p.onparTotal > maxY) maxY = p.onparTotal;
    }
    maxY = maxY * 1.22;

    return LineChart(
      LineChartData(
        minY: 0,
        maxY: maxY,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: Colors.grey.shade200, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (val, meta) => Text(
                _formatShortK(val),
                style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 5,
              reservedSize: 28,
              getTitlesWidget: (val, meta) {
                final idx = val.toInt();
                if (idx < 0 || idx >= pts.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    pts[idx].label,
                    style: TextStyle(fontSize: 10, color: Colors.grey.shade700),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          enabled: true,
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppColors.corporateNavy,
            getTooltipItems: (touchedSpots) {
              if (pts.isEmpty) return [];
              return touchedSpots.map((spot) {
                final idx = spot.x.toInt().clamp(0, pts.length - 1);
                final isToros = spot.barIndex == 0;
                return LineTooltipItem(
                  '${pts[idx].label} • ${isToros ? 'Toros' : 'OnPar'}: ${_currencyCompact.format(spot.y)}',
                  TextStyle(
                    color: isToros
                        ? const Color(0xFFFDBA74)
                        : const Color(0xFF93C5FD),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                );
              }).toList();
            },
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            isCurved: true,
            preventCurveOverShooting: true,
            color: AppColors.energeticOrange,
            barWidth: 2.8,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: AppColors.energeticOrange.withValues(alpha: 0.12),
            ),
            spots: List.generate(
              pts.length,
              (i) => FlSpot(i.toDouble(), pts[i].torosTotal),
            ),
          ),
          LineChartBarData(
            isCurved: true,
            preventCurveOverShooting: true,
            color: AppColors.accentBlue,
            barWidth: 2.8,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: AppColors.accentBlue.withValues(alpha: 0.12),
            ),
            spots: List.generate(
              pts.length,
              (i) => FlSpot(i.toDouble(), pts[i].onparTotal),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 3B. TEK TUŞLA PATRON HIZLI AKSİYONLARI
  // ===========================================================================
  Widget _buildQuickExecutiveActionsCard(ExecutiveDashboardSummaryData data) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tek Tuşla Patron Aksiyonları',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: AppColors.corporateNavy,
            ),
          ),
          const SizedBox(height: 12),
          _buildQuickActionTile(
            title: 'Gün Sonu Mahsuplaşma (Virman)',
            subtitle: data.intercompany.pendingSettlementCount > 0
                ? '${data.intercompany.pendingSettlementCount} bekleyen • ${_currencyCompact.format(data.intercompany.pendingSettlementTotal)}'
                : 'Manuel transfer & virman kayıtları',
            icon: Icons.swap_horizontal_circle_rounded,
            color: AppColors.energeticOrange,
            onTap: _showEndOfDaySettlementModal,
          ),
          const SizedBox(height: 8),
          _buildQuickActionTile(
            title: _isTriggeringAgent
                ? 'AI Fiyat Ajanı Çalışıyor...'
                : 'AI Fiyat & Fırsat Ajanını Başlat',
            subtitle:
                '${data.onpar.pendingPriceApprovalsCount} fiyat onayı • ${data.onpar.activeOpportunitiesCount} fırsat',
            icon: Icons.smart_toy_rounded,
            color: Colors.teal,
            isLoading: _isTriggeringAgent,
            onTap: _triggerPricingAgent,
          ),
          const SizedBox(height: 8),
          _buildQuickActionTile(
            title: 'Fiyat Onay Masası',
            subtitle: 'Zero-Touch bekleyen fiyat teklifleri',
            icon: Icons.verified_rounded,
            color: AppColors.accentBlue,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const PriceApprovalsPage()),
            ),
          ),
          const SizedBox(height: 8),
          _buildQuickActionTile(
            title: 'Yapay Zeka İşletme Raporu',
            subtitle: 'Kârlılık, stok ve strateji analizi',
            icon: Icons.insights_rounded,
            color: AppColors.corporateNavy,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AiReportPage()),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const NewSalePage()),
                  ),
                  icon: const Icon(Icons.point_of_sale_rounded, size: 16),
                  label: const Text('Hızlı Satış', overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const NewWorkOrderPage()),
                  ),
                  icon: const Icon(Icons.add_task_rounded, size: 16),
                  label: const Text('Araç Kabul', overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    bool isLoading = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: isLoading ? null : onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.backgroundLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: isLoading
                  ? Padding(
                      padding: const EdgeInsets.all(8),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: color,
                      ),
                    )
                  : Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.corporateNavy,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.grey, size: 18),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // 4. OPERASYONEL AKSİYON MERKEZİ (GET /api/executive/alerts)
  // ===========================================================================
  Widget _buildOperationalActionCenter(
    AsyncValue<ExecutiveAlertsData> alertsAsync,
    bool isWide,
  ) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isWide ? 22 : 16),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Operasyonel Aksiyon Merkezi',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.corporateNavy,
                      ),
                    ),
                    Text(
                      'Ödeme bekleyen iş emirleri, kritik stoklar ve bekleyen virmanlar',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (_selectedActionTab == 1)
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CriticalStockPage(),
                    ),
                  ),
                  child: const Text('Tüm Stoklar'),
                )
              else if (_selectedActionTab == 0)
                TextButton(
                  onPressed: () => _openTorosWithStatus('AWAITING_PAYMENT'),
                  child: const Text('Toros Paneli'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          alertsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(
                  color: AppColors.corporateNavy,
                ),
              ),
            ),
            error: (err, _) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Aksiyon listesi yüklenemedi: ${DioErrorHandler.getErrorMessage(err)}',
                style: const TextStyle(color: AppColors.dangerRed),
              ),
            ),
            data: (alerts) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildActionTabChip(
                        index: 0,
                        label:
                            'Ödeme Bekleyen İş Emirleri (${alerts.awaitingPaymentCount})',
                        icon: Icons.payments_rounded,
                        color: Colors.amber.shade800,
                      ),
                      _buildActionTabChip(
                        index: 1,
                        label:
                            'Kritik Stok Uyarıları (${alerts.criticalStockCount})',
                        icon: Icons.warning_amber_rounded,
                        color: AppColors.dangerRed,
                      ),
                      _buildActionTabChip(
                        index: 2,
                        label:
                            'Bekleyen Virmanlar (${alerts.pendingVirmansCount})',
                        icon: Icons.swap_horiz_rounded,
                        color: AppColors.energeticOrange,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_selectedActionTab == 0)
                    _buildAwaitingPaymentList(alerts.awaitingPaymentWorkOrders)
                  else if (_selectedActionTab == 1)
                    _buildCriticalStockList(alerts.criticalStockParts)
                  else
                    _buildPendingVirmansInlineList(alerts.pendingVirmans),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActionTabChip({
    required int index,
    required String label,
    required IconData icon,
    required Color color,
  }) {
    final isSelected = _selectedActionTab == index;
    return InkWell(
      onTap: () => setState(() => _selectedActionTab = index),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? color : AppColors.backgroundLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? color : Colors.grey.shade300,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: isSelected ? Colors.white : color,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? Colors.white : AppColors.corporateNavy,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAwaitingPaymentList(List<AwaitingPaymentWorkOrderAlert> orders) {
    if (orders.isEmpty) {
      return _buildEmptyActionBox(
        'Ödeme bekleyen iş emri bulunmuyor.',
        Icons.check_circle_outline_rounded,
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: orders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, idx) {
        final wo = orders[idx];
        return InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => WorkOrderDetailPage(workOrderId: wo.id),
            ),
          ).then(
            (_) => ref
                .read(executiveDashboardProvider.notifier)
                .refreshAll(silent: true),
          ),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.backgroundLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: wo.isUrgent
                    ? AppColors.dangerRed.withValues(alpha: 0.4)
                    : Colors.amber.shade300,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: ErpPlateBadge(
                        plate: wo.plateNumber ?? 'PLAKASIZ',
                        compact: true,
                      ),
                    ),
                    if (wo.isUrgent)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.dangerRed.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text(
                          'ACİL',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: AppColors.dangerRed,
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _currency.format(wo.remainingAmount),
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                              color: Colors.amber.shade900,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.grey,
                      size: 18,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${wo.customerName} • ${wo.orderNumber}${wo.vehicleInfo != null ? ' (${wo.vehicleInfo})' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Top: ${_currencyCompact.format(wo.grandTotal)}',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCriticalStockList(List<CriticalStockPartAlert> parts) {
    if (parts.isEmpty) {
      return _buildEmptyActionBox(
        'Kritik stok seviyesinde parça bulunmuyor.',
        Icons.inventory_2_outlined,
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: parts.length > 10 ? 10 : parts.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, idx) {
        final part = parts[idx];
        final isOut = part.isOutOfStock;
        final badgeColor =
            isOut ? AppColors.dangerRed : AppColors.energeticOrange;

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.backgroundLight,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isOut
                      ? Icons.remove_shopping_cart_rounded
                      : Icons.warning_amber_rounded,
                  color: badgeColor,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      part.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: AppColors.corporateNavy,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${part.brand ?? 'Markasız'} • OEM: ${part.oemCode ?? '-'} • Satış: ${_currency.format(part.sellPrice)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isOut
                      ? 'TÜKENDİ (0)'
                      : '${part.stockQuantity} / ${part.minStockAlert} ADET',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPendingVirmansInlineList(
    List<ExecutiveIntercompanyTxItem> virmans,
  ) {
    if (virmans.isEmpty) {
      return _buildEmptyActionBox(
        'Bekleyen şirketler arası virman bulunmuyor.',
        Icons.verified_rounded,
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: virmans.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, idx) {
        final tx = virmans[idx];
        final isBusy = _inlineSettlingTxId == tx.id;
        final dateStr = tx.createdAt != null
            ? DateFormat('dd.MM.yyyy HH:mm').format(tx.createdAt!.toLocal())
            : '-';

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceSubtle(context),
            borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
            border: Border.all(
              color: (tx.isTorosToOnpar
                      ? AppColors.energeticOrange
                      : AppColors.accentBlue)
                  .withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '#${tx.id} • ${tx.sourceCompany} → ${tx.targetCompany} (${_virmanTypeLabel(tx.transactionType)})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${tx.customerName != null ? "${tx.customerName} • " : ""}${tx.paymentMethod} • $dateStr${tx.workOrderNumber != null ? " • #${tx.workOrderNumber}" : ""}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _currency.format(tx.amount),
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                  color: AppColors.dangerRed,
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 32,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.successGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: isBusy ? null : () => _settleSingleInline(tx),
                  child: isBusy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Mahsuplaştır',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmptyActionBox(String message, IconData icon) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: AppColors.successGreen, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textPrimary(context),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 5A. ŞİRKET DETAY KARŞILAŞTIRMASI (OVERFLOW-SAFE)
  // ===========================================================================
  Widget _buildCompanyDetailComparison(ExecutiveDashboardSummaryData data) {
    final t = data.toros;
    final o = data.onpar;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Şirket Bazlı Operasyon Özeti',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: AppColors.corporateNavy,
            ),
          ),
          const Divider(height: 22),
          _buildSafeInfoRow(
            'Toros Atölye Durumu',
            'Kabul:${t.createdCount} • Ekspertiz:${t.diagnosticsCount} • Tamir:${t.inProgressCount} • Ödeme:${t.awaitingPaymentCount}',
          ),
          _buildSafeInfoRow(
            'Toros Servis CRM',
            '${t.torosCustomersCount} müşteri • ${t.torosVehiclesCount} araç',
          ),
          _buildSafeInfoRow(
            'OnPar Satış Kırılımı',
            'Peşin ${_currencyCompact.format(o.periodCashRevenue)} / Veresiye ${_currencyCompact.format(o.periodCreditRevenue)}',
          ),
          _buildSafeInfoRow(
            'OnPar Tahmini Brüt Kâr',
            _currency.format(o.estimatedGrossProfit),
            valueColor: AppColors.successGreen,
          ),
          _buildSafeInfoRow(
            'Toplam Aktif Parça Kataloğu',
            '${o.totalPartsCount} SKU (${o.outOfStockCount} tükendi)',
          ),
        ],
      ),
    );
  }

  Widget _buildSafeInfoRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: valueColor ?? AppColors.corporateNavy,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 5B. CANLI PERSONEL & SİSTEM DENETİM AKIŞI
  // ===========================================================================
  Widget _buildLiveAuditFeedCard(List<ExecutiveActivityItem> activities) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Canlı İşlem Akışı',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.corporateNavy,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AuditLogsPage()),
                ),
                child: const Text('Tüm Kayıtlar'),
              ),
            ],
          ),
          if (activities.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'Henüz sistem hareketi yok.',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: activities.length > 5 ? 5 : activities.length,
              separatorBuilder: (_, _) => const Divider(height: 12),
              itemBuilder: (context, idx) {
                final item = activities[idx];
                final timeStr = item.createdAt != null
                    ? DateFormat('dd.MM HH:mm').format(item.createdAt!.toLocal())
                    : '';
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: _activityColor(item.action),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${item.username} • ${item.action}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.corporateNavy,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                timeStr,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            ],
                          ),
                          if (item.details != null && item.details!.isNotEmpty)
                            Text(
                              item.details!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textDark,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  String _formatShortK(double val) {
    if (val >= 1000000) return '${(val / 1000000).toStringAsFixed(1)}M';
    if (val >= 1000) return '${(val / 1000).toStringAsFixed(1)}K';
    return val.toStringAsFixed(0);
  }

  Color _activityColor(String action) {
    final a = action.toUpperCase();
    if (a.contains('VIRMAN') || a.contains('SETTLED')) {
      return AppColors.energeticOrange;
    }
    if (a.contains('SALE') || a.contains('PAYMENT') || a.contains('TAHSILAT')) {
      return AppColors.successGreen;
    }
    if (a.contains('DELETE') || a.contains('REJECT')) {
      return AppColors.dangerRed;
    }
    return AppColors.accentBlue;
  }
}

class _ChartLegend extends StatelessWidget {
  final Color color;
  final String label;
  const _ChartLegend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.corporateNavy,
          ),
        ),
      ],
    );
  }
}
