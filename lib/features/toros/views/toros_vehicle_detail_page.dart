// lib/features/toros/views/toros_vehicle_detail_page.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../providers/toros_provider.dart';
import 'new_work_order_page.dart';
import 'toros_customer_detail_page.dart';
import 'work_order_detail_page.dart';
import 'work_order_edit_actions.dart';
import '../../spare_parts/providers/auth_provider.dart';

/// Araç Plaka Servis Geçmişi & Karnesi
class TorosVehicleDetailPage extends ConsumerWidget {
  final int? vehicleId;
  final String? plate;

  const TorosVehicleDetailPage({
    super.key,
    this.vehicleId,
    this.plate,
  }) : assert(vehicleId != null || plate != null);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = plate != null && plate!.trim().isNotEmpty
        ? ref.watch(torosVehicleHistoryByPlateProvider(plate!.trim()))
        : ref.watch(torosVehicleDetailProvider(vehicleId!));

    final currencyFormat = NumberFormat.currency(
      locale: 'tr_TR',
      symbol: '₺',
      decimalDigits: 2,
    );

    final isAdmin = ref.watch(authStateProvider)?.isAdmin ?? false;

    void refresh() {
      if (plate != null && plate!.trim().isNotEmpty) {
        ref.invalidate(torosVehicleHistoryByPlateProvider(plate!.trim()));
      } else if (vehicleId != null) {
        ref.invalidate(torosVehicleDetailProvider(vehicleId!));
      }
    }

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: Text(
          plate != null
              ? 'Servis Geçmişi • ${plate!.toUpperCase()}'
              : 'Araç Servis Karnesi',
        ),
        actions: [
          detailAsync.maybeWhen(
            data: (detail) => IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Araç Bilgilerini Düzenle',
              onPressed: () async {
                await VehicleEditActions.edit(context, ref, detail.vehicle);
                refresh();
              },
            ),
            orElse: () => const SizedBox.shrink(),
          ),
          if (isAdmin)
            detailAsync.maybeWhen(
              data: (detail) => IconButton(
                icon: const Icon(Icons.no_crash_outlined),
                tooltip: 'Araç / Plaka Sil (Arşive Taşı)',
                onPressed: () async {
                  final deleted = await VehicleEditActions.delete(
                    context,
                    ref,
                    detail.vehicle,
                  );
                  if (deleted && context.mounted) {
                    Navigator.of(context).maybePop();
                  }
                },
              ),
              orElse: () => const SizedBox.shrink(),
            ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: refresh,
          ),
        ],
      ),
      body: detailAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => StateFeedbackWidget.error(
          error: err,
          onRetry: refresh,
        ),
        data: (detail) {
          final v = detail.vehicle;
          final owner = detail.serviceCustomer;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── 1. ARAÇ KARNE BAŞLIK KARTI ──
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius:
                            BorderRadius.circular(ErpTheme.cardRadius),
                        border: Border.all(color: AppColors.border(context)),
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
                              ErpPlateBadge(plate: v.plateNumber),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    'TOPLAM SERVİS HARCAMASI',
                                    style: TextStyle(
                                      color: AppColors.textTertiary(context),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    currencyFormat.format(detail.totalSpent),
                                    style: ErpTheme.tabular(
                                      color: AppColors.successGreen,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 19,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            v.fullTitle,
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontWeight: FontWeight.w700,
                              fontSize: 16.5,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              ErpCodePill(
                                text: '${v.mileage} KM',
                                icon: Icons.speed_rounded,
                              ),
                              ErpCodePill(
                                text: '${detail.totalVisits} ZİYARET',
                                icon: Icons.history_rounded,
                              ),
                              if (v.fuelType != null)
                                ErpCodePill(
                                  text: v.fuelType!,
                                  icon: Icons.local_gas_station_outlined,
                                ),
                              if (v.color != null)
                                ErpCodePill(
                                  text: v.color!,
                                  icon: Icons.palette_outlined,
                                ),
                              if (v.vinNumber != null)
                                ErpCodePill(
                                  text: 'VIN: ${v.vinNumber}',
                                  icon: Icons.tag_rounded,
                                ),
                              if (v.engineCode != null)
                                ErpCodePill(
                                  text: 'MOTOR: ${v.engineCode}',
                                  icon: Icons.settings_outlined,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // ── 2. ARAÇ SAHİBİ & HIZLI İŞ EMRİ BARI ──
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius:
                            BorderRadius.circular(ErpTheme.cardRadius),
                        border: Border.all(color: AppColors.border(context)),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: owner != null
                                ? () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => TorosCustomerDetailPage(
                                          serviceCustomerId: owner.id,
                                        ),
                                      ),
                                    );
                                  }
                                : null,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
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
                                    color: AppColors.textPrimary(context),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      owner?.displayTitle ?? v.ownerDisplayName,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        color: AppColors.textPrimary(context),
                                      ),
                                    ),
                                    Text(
                                      owner?.phone ??
                                          v.serviceCustomerPhone ??
                                          'Telefon yok',
                                      style: ErpTheme.tabular(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.textSecondary(context),
                                      ),
                                    ),
                                  ],
                                ),
                                if (owner != null) ...[
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                    color: AppColors.textTertiary(context),
                                  ),
                                ],
                              ],
                            ),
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
                                    initialPlate: v.plateNumber,
                                    initialServiceCustomer: owner,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.add_task_rounded, size: 18),
                            label:
                                const Text('Bu Araç İçin Yeni İş Emri Aç'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // ── 3. KRONOLOJİK SERVİS GEÇMİŞİ ──
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Kronolojik Servis & Bakım Geçmişi',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        ErpCodePill(text: '${detail.workOrders.length} KAYIT'),
                      ],
                    ),
                    const SizedBox(height: 10),

                    if (detail.workOrders.isEmpty)
                      StateFeedbackWidget.empty(
                        icon: Icons.history_rounded,
                        title: 'Servis Kaydı Bulunmuyor',
                        message:
                            'Bu araç için henüz tamamlanmış veya açık iş emri yok.',
                      )
                    else
                      ...detail.workOrders.map((wo) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: AppColors.surface(context),
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            border: Border.all(color: AppColors.border(context)),
                          ),
                          child: InkWell(
                            borderRadius:
                                BorderRadius.circular(ErpTheme.cardRadius),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      WorkOrderDetailPage(workOrderId: wo.id),
                                ),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      ErpCodePill(text: wo.orderNumber),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          wo.serviceTypeTitleTr,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                            color:
                                                AppColors.textPrimary(context),
                                          ),
                                        ),
                                      ),
                                      if (wo.isUrgent) ...[
                                        const ErpStatusBadge(
                                          label: 'ACİL',
                                          color: AppColors.dangerRed,
                                        ),
                                        const SizedBox(width: 8),
                                      ],
                                      Text(
                                        currencyFormat.format(wo.grandTotal),
                                        style: ErpTheme.tabular(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                          color: AppColors.energeticOrange,
                                        ),
                                      ),
                                      // Servis geçmişi kaydı: Düzenle / Sil
                                      SizedBox(
                                        width: 32,
                                        height: 32,
                                        child: PopupMenuButton<String>(
                                          tooltip: 'Kaydı Düzenle / Sil',
                                          padding: EdgeInsets.zero,
                                          icon: Icon(
                                            Icons.more_vert_rounded,
                                            size: 18,
                                            color: AppColors.textSecondary(
                                              context,
                                            ),
                                          ),
                                          onSelected: (v) async {
                                            if (v == 'edit') {
                                              await WorkOrderEditActions.edit(
                                                context,
                                                ref,
                                                wo,
                                                isAdmin: isAdmin,
                                              );
                                            } else if (v == 'delete') {
                                              await WorkOrderEditActions.delete(
                                                context,
                                                ref,
                                                wo,
                                              );
                                            }
                                            refresh();
                                          },
                                          itemBuilder: (_) => [
                                            PopupMenuItem(
                                              value: 'edit',
                                              enabled:
                                                  wo.status != 'CANCELLED' &&
                                                  (wo.status != 'CLOSED' ||
                                                      isAdmin),
                                              child: const Text(
                                                'Kaydı Düzenle',
                                              ),
                                            ),
                                            if (isAdmin)
                                              const PopupMenuItem(
                                                value: 'delete',
                                                child: Text(
                                                  'Kaydı Sil',
                                                  style: TextStyle(
                                                    color: AppColors.dangerRed,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${wo.createdAt != null ? DateFormat("dd.MM.yyyy HH:mm").format(wo.createdAt!.toLocal()) : "-"}  •  ${wo.mileageIn ?? 0} KM  •  ${wo.statusTitleTr}${wo.nextServiceKm != null ? '  •  Sonraki bakım: ${wo.nextServiceKm} KM' : ''}',
                                    style: ErpTheme.tabular(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary(context),
                                    ),
                                  ),
                                  if (wo.complaints != null &&
                                      wo.complaints!.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      'Şikayet: ${wo.complaints}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textPrimary(context),
                                      ),
                                    ),
                                  ],
                                  if (wo.items.isNotEmpty) ...[
                                    const Divider(height: 16),
                                    ...wo.items.map((item) {
                                      final isPart = item.itemType == 'PART';
                                      return Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 4),
                                        child: Row(
                                          children: [
                                            ErpStatusBadge(
                                              label:
                                                  isPart ? 'PARÇA' : 'İŞÇİLİK',
                                              color: isPart
                                                  ? AppColors.accentBlue
                                                  : AppColors.energeticOrange,
                                              showDot: false,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                '${item.description} (×${item.quantity})',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      AppColors.textSecondary(
                                                    context,
                                                  ),
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            Text(
                                              currencyFormat
                                                  .format(item.totalPrice),
                                              style: ErpTheme.tabular(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.textPrimary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }),
                                    const SizedBox(height: 6),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Parça: ${currencyFormat.format(wo.totalPartsAmount)}  •  İşçilik: ${currencyFormat.format(wo.totalLaborAmount)}',
                                          style: ErpTheme.tabular(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                            color:
                                                AppColors.textTertiary(context),
                                          ),
                                        ),
                                        Text(
                                          'Toplam: ${currencyFormat.format(wo.grandTotal)}',
                                          style: ErpTheme.tabular(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color:
                                                AppColors.textPrimary(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
