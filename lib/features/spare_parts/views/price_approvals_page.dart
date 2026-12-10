// lib/features/spare_parts/views/price_approvals_page.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../models/pending_approval_model.dart';
import '../providers/price_approvals_provider.dart';
import 'price_research_report.dart';
import 'supplier_price_import.dart';

/// Patron ve Yönetici Fiyat Değişiklik Onay Masası (Optimistic UI & State Locking)
class PriceApprovalsPage extends ConsumerStatefulWidget {
  const PriceApprovalsPage({super.key});

  @override
  ConsumerState<PriceApprovalsPage> createState() => _PriceApprovalsPageState();
}

class _PriceApprovalsPageState extends ConsumerState<PriceApprovalsPage> {
  bool isRunning = false;

  /// Onay/Ret çift tıklamasında aynı teklif iki kez işlenmesin (çift fiyat güncellemesi).
  bool _actionBusy = false;

  Future<void> _handleTriggerAgent() async {
    if (isRunning) return;
    setState(() => isRunning = true);

    AppSnackBar.showWarning(
      context,
      'Fiyat Ajanı Arka Planda Çalışıyor...',
    );

    try {
      final msg = await ref
          .read(pendingApprovalsProvider.notifier)
          .triggerAgentRun();
      if (mounted) {
        AppSnackBar.showSuccess(context, msg);
        await _showLastScanReport(silentIfEmpty: true);
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Ajan çalıştırılamadı: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) {
        setState(() => isRunning = false);
      }
    }
  }

  /// Son toplu taramanın ürün bazlı "Neden bulunamadı?" raporu.
  Future<void> _showLastScanReport({bool silentIfEmpty = false}) async {
    try {
      ref.invalidate(agentStatusProvider);
      final status = await ref.read(agentStatusProvider.future);
      if (!mounted) return;
      if (status.scanReport.isEmpty) {
        if (!silentIfEmpty) {
          AppSnackBar.showWarning(context, 'Henüz tarama raporu yok. Ajanı çalıştırın.');
        }
        return;
      }
      await showScanReportDialog(context, ref, status.scanReport);
    } catch (e) {
      if (mounted && !silentIfEmpty) {
        AppSnackBar.showError(context, 'Rapor alınamadı: ${DioErrorHandler.getErrorMessage(e)}');
      }
    }
  }

  void _showApprovalDialog(PendingPriceApproval item) {
    bool applyToSellPrice = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.verified_outlined, color: AppColors.successGreen, size: 20),
              SizedBox(width: 8),
              Expanded(child: Text('Fiyatı Onayla')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.partName,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: AppColors.textPrimary(dialogCtx),
                ),
              ),
              if (item.oemCode != null && item.oemCode!.isNotEmpty) ...[
                const SizedBox(height: 6),
                ErpCodePill(text: 'OEM: ${item.oemCode}'),
              ],
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Mevcut Alış:',
                    style: TextStyle(color: AppColors.textSecondary(dialogCtx)),
                  ),
                  Text(
                    '₺${item.currentPrice.toStringAsFixed(2)}',
                    style: ErpTheme.tabular(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(dialogCtx),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Yeni Tespit Edilen Alış:',
                    style: TextStyle(color: AppColors.textSecondary(dialogCtx)),
                  ),
                  Text(
                    '₺${item.marketPrice.toStringAsFixed(2)}',
                    style: ErpTheme.tabular(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.energeticOrange,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Satış fiyatını kar marjını koruyarak güncelle',
                  style: TextStyle(fontSize: 13),
                ),
                value: applyToSellPrice,
                onChanged: (val) {
                  setDialogState(() => applyToSellPrice = val ?? true);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Vazgeç'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (_actionBusy) return;
                _actionBusy = true;
                Navigator.pop(ctx);
                try {
                  await ref.read(pendingApprovalsProvider.notifier).takeAction(
                        approvalId: item.id,
                        action: 'APPROVE',
                        applyToSellPrice: applyToSellPrice,
                      );
                  if (mounted) {
                    AppSnackBar.showSuccess(
                      context,
                      'Fiyat başarıyla güncellendi.',
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    AppSnackBar.showError(
                      context,
                      'İşlem başarısız: ${DioErrorHandler.getErrorMessage(e)}',
                    );
                  }
                } finally {
                  _actionBusy = false;
                }
              },
              child: const Text('Fiyatı Güncelle'),
            ),
          ],
        ),
      ),
    );
  }

  void _showRejectDialog(PendingPriceApproval item) {
    final noteController = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.cancel_outlined, color: AppColors.dangerRed, size: 20),
            SizedBox(width: 8),
            Text('Fiyat Teklifini Reddet'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.marketPrice <= 0 || item.status == 'NOT_FOUND'
                  ? '${item.partName} için piyasa fiyatı bulunamadı kaydını listeden kaldırmak istiyor musunuz?'
                  : '${item.partName} için önerilen ₺${item.marketPrice.toStringAsFixed(2)} fiyat teklifini reddetmek istediğinize emin misiniz?',
              style: const TextStyle(fontSize: 13.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteController,
              decoration: const InputDecoration(
                labelText: 'Ret Sebebi (İsteğe Bağlı)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              if (_actionBusy) return;
              _actionBusy = true;
              final noteText = noteController.text;
              Navigator.pop(ctx);
              try {
                await ref.read(pendingApprovalsProvider.notifier).takeAction(
                      approvalId: item.id,
                      action: 'REJECT',
                      note: noteText,
                    );
                if (mounted) {
                  AppSnackBar.showSuccess(
                    context,
                    'Kayıt onay masasından kaldırıldı.',
                  );
                }
              } catch (e) {
                if (mounted) {
                  AppSnackBar.showError(
                    context,
                    'İşlem başarısız: ${DioErrorHandler.getErrorMessage(e)}',
                  );
                }
              } finally {
                _actionBusy = false;
              }
            },
            child: const Text('Kaldır / Reddet'),
          ),
        ],
      ),
    ).whenComplete(noteController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final approvalsAsync = ref.watch(pendingApprovalsProvider);
    final agentStatusAsync = ref.watch(agentStatusProvider);
    final serverRunning = agentStatusAsync.value?.isRunning ?? false;
    final effectiveRunning = isRunning || serverRunning;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Fiyat Onay Masası'),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.travel_explore_rounded, size: 18),
            label: const Text('Şimdi Fiyat Tara'),
            onPressed: () => showManualPriceResearch(context, ref),
          ),
          TextButton.icon(
            icon: const Icon(Icons.upload_file_rounded, size: 18),
            label: const Text('Toptancı Excel / CSV Yükle'),
            onPressed: () => showSupplierPriceImport(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.assignment_outlined),
            tooltip: 'Son Tarama Raporu (Neden bulunamadı?)',
            onPressed: () => _showLastScanReport(),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: effectiveRunning
                ? null
                : () => ref.read(pendingApprovalsProvider.notifier).refresh(),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 860;

          return Column(
            children: [
              // ── KALICI DURUM UYARISI ──
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: effectiveRunning
                    ? Container(
                        key: const ValueKey('agent_running_banner'),
                        width: double.infinity,
                        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.warningAmber.withValues(alpha: 0.12),
                          borderRadius:
                              BorderRadius.circular(ErpTheme.cardRadius),
                          border: Border.all(
                            color:
                                AppColors.warningAmber.withValues(alpha: 0.4),
                          ),
                        ),
                        child: const Row(
                          children: [
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.warningAmber,
                              ),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Fiyat Ajanı Arka Planda Çalışıyor...',
                                style: TextStyle(
                                  color: AppColors.warningAmber,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),

              // ── 1. OTONOM FİYAT AJANI KONTROL BARI ──
              Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                  border: Border.all(color: AppColors.border(context)),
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
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: AppColors.energeticOrange
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: AppColors.energeticOrange
                                  .withValues(alpha: 0.3),
                            ),
                          ),
                          child: const Icon(
                            Icons.precision_manufacturing_outlined,
                            color: AppColors.energeticOrange,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Otonom Fiyat Ajanı',
                                  style: TextStyle(
                                    color: AppColors.textPrimary(context),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ErpStatusBadge(
                                  label:
                                      effectiveRunning ? 'ÇALIŞIYOR' : 'HAZIR',
                                  color: effectiveRunning
                                      ? AppColors.warningAmber
                                      : AppColors.successGreen,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Gemini Resmi Arama • LLM Hakem • Toptancı Listesi',
                              style: TextStyle(
                                color: AppColors.textSecondary(context),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    ElevatedButton.icon(
                      onPressed: effectiveRunning ? null : _handleTriggerAgent,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.energeticOrange,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor:
                            AppColors.energeticOrange.withValues(alpha: 0.45),
                        disabledForegroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(ErpTheme.buttonRadius),
                        ),
                      ),
                      icon: effectiveRunning
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.play_arrow_rounded, size: 18),
                      label: Text(
                        effectiveRunning
                            ? 'Fiyat Ajanı Çalışıyor...'
                            : 'Ajanı Şimdi Çalıştır',
                      ),
                    ),
                  ],
                ),
              ),

              // ── 2. ONAY BEKLEYEN LİSTE BAŞLIĞI ──
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Onay Bekleyen Fiyatlar',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    approvalsAsync.maybeWhen(
                      data: (items) => ErpCodePill(text: '${items.length} PARÇA'),
                      orElse: () => const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: approvalsAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (err, _) => StateFeedbackWidget.error(
                    error: err,
                    onRetry: () =>
                        ref.read(pendingApprovalsProvider.notifier).refresh(),
                  ),
                  data: (items) {
                    if (items.isEmpty) {
                      return StateFeedbackWidget.empty(
                        icon: Icons.verified_outlined,
                        title: 'Bekleyen Onay Yok',
                        message:
                            'Piyasa fiyatları tarandığında güvenlik duvarına takılan veya değişen ürünler burada listelenir.',
                      );
                    }

                    if (isDesktop) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: ErpDataTable<PendingPriceApproval>(
                          columns: const [
                            ErpTableColumn(label: 'Parça Adı', flex: 3),
                            ErpTableColumn(label: 'OEM Kodu', flex: 2),
                            ErpTableColumn(label: 'Kaynak', flex: 2),
                            ErpTableColumn(
                              label: 'Mevcut Alış',
                              fixedWidth: 125,
                              alignment: Alignment.centerRight,
                            ),
                            ErpTableColumn(
                              label: 'Piyasa Önerisi',
                              fixedWidth: 135,
                              alignment: Alignment.centerRight,
                            ),
                            ErpTableColumn(
                              label: 'Değişim',
                              fixedWidth: 105,
                              alignment: Alignment.centerRight,
                            ),
                            ErpTableColumn(
                              label: 'Karar',
                              fixedWidth: 175,
                              alignment: Alignment.centerRight,
                            ),
                          ],
                          items: items,
                          rowBuilder: (context, item, _) {
                            final isNotFound = item.status == 'NOT_FOUND' ||
                                item.marketPrice <= 0;
                            final isIncrease = item.changePercentage >= 0;
                            return [
                              Text(
                                item.partName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                  color: AppColors.textPrimary(context),
                                ),
                              ),
                              item.oemCode != null && item.oemCode!.isNotEmpty
                                  ? ErpCodePill(text: item.oemCode!)
                                  : Text(
                                      '-',
                                      style: TextStyle(
                                        color: AppColors.textTertiary(context),
                                      ),
                                    ),
                              PriceSourceSummary(item: item),
                              Text(
                                '₺${item.currentPrice.toStringAsFixed(2)}',
                                style: ErpTheme.tabular(
                                  fontSize: 13,
                                  color: AppColors.textPrimary(context),
                                ),
                              ),
                              Text(
                                isNotFound
                                    ? 'Bulunamadı'
                                    : '₺${item.marketPrice.toStringAsFixed(2)}',
                                style: ErpTheme.tabular(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: isNotFound
                                      ? AppColors.textTertiary(context)
                                      : AppColors.energeticOrange,
                                ),
                              ),
                              ErpStatusBadge(
                                label: isNotFound
                                    ? 'VERİ YOK'
                                    : '${isIncrease ? '+' : ''}%${item.changePercentage.toStringAsFixed(1)}',
                                color: isNotFound
                                    ? AppColors.warningAmber
                                    : (isIncrease
                                        ? AppColors.dangerRed
                                        : AppColors.successGreen),
                                showDot: false,
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.dangerRed,
                                      side: const BorderSide(
                                        color: AppColors.dangerRed,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: const Size(0, 30),
                                    ),
                                    onPressed: () => _showRejectDialog(item),
                                    child: Text(
                                      isNotFound ? 'Yoksay' : 'Reddet',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: const Size(0, 30),
                                    ),
                                    onPressed: isNotFound
                                        ? null
                                        : () => _showApprovalDialog(item),
                                    child: const Text(
                                      'Onayla',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ];
                          },
                        ),
                      );
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final isNotFound = item.status == 'NOT_FOUND' ||
                            item.marketPrice <= 0;
                        final isIncrease = item.changePercentage >= 0;

                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surface(context),
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            border: Border.all(color: AppColors.border(context)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.partName,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14.5,
                                            color:
                                                AppColors.textPrimary(context),
                                          ),
                                        ),
                                        if (item.oemCode != null &&
                                            item.oemCode!.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          ErpCodePill(
                                            text: 'OEM: ${item.oemCode}',
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  ErpStatusBadge(
                                    label: isNotFound
                                        ? 'VERİ YOK'
                                        : '${isIncrease ? '+' : ''}%${item.changePercentage.toStringAsFixed(1)}',
                                    color: isNotFound
                                        ? AppColors.warningAmber
                                        : (isIncrease
                                            ? AppColors.dangerRed
                                            : AppColors.successGreen),
                                    showDot: false,
                                  ),
                                ],
                              ),
                              const Divider(height: 20),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Mevcut Alış',
                                        style: TextStyle(
                                          color:
                                              AppColors.textTertiary(context),
                                          fontSize: 11,
                                        ),
                                      ),
                                      Text(
                                        '₺${item.currentPrice.toStringAsFixed(2)}',
                                        style: ErpTheme.tabular(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    color: AppColors.textTertiary(context),
                                    size: 18,
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        'Piyasa Önerisi',
                                        style: TextStyle(
                                          color:
                                              AppColors.textTertiary(context),
                                          fontSize: 11,
                                        ),
                                      ),
                                      Text(
                                        isNotFound
                                            ? 'Fiyat Bulunamadı'
                                            : '₺${item.marketPrice.toStringAsFixed(2)}',
                                        style: ErpTheme.tabular(
                                          fontSize: isNotFound ? 13 : 15.5,
                                          fontWeight: FontWeight.w800,
                                          color: isNotFound
                                              ? AppColors.textTertiary(context)
                                              : AppColors.energeticOrange,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              if (item.hasEvidence ||
                                  (item.sourceSite != null &&
                                      item.sourceSite!.isNotEmpty)) ...[
                                const SizedBox(height: 8),
                                PriceSourceSummary(item: item, expanded: true),
                              ],
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppColors.dangerRed,
                                        side: const BorderSide(
                                          color: AppColors.dangerRed,
                                        ),
                                      ),
                                      onPressed: () => _showRejectDialog(item),
                                      child: Text(
                                        isNotFound ? 'Yoksay' : 'Reddet',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: ElevatedButton(
                                      onPressed: isNotFound
                                          ? null
                                          : () => _showApprovalDialog(item),
                                      child: const Text('Onayla'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
