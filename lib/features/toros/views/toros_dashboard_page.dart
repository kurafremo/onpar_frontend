import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/csv_export_service.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../../spare_parts/views/app_drawer.dart';
import '../models/work_order_model.dart';
import '../providers/toros_provider.dart';
import 'new_work_order_page.dart';
import 'toros_customers_page.dart';
import 'toros_vehicles_page.dart';
import 'work_order_detail_page.dart';

/// Toros Tamirhane & Servis İş Emirleri Yönetim Paneli
class TorosDashboardPage extends ConsumerStatefulWidget {
  const TorosDashboardPage({super.key});

  @override
  ConsumerState<TorosDashboardPage> createState() => _TorosDashboardPageState();
}

class _TorosDashboardPageState extends ConsumerState<TorosDashboardPage> {
  final TextEditingController _searchController = TextEditingController();
  final NumberFormat _currency =
      NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
  Timer? _searchDebounce;

  final List<Map<String, String>> _statusFilters = const [
    {'key': 'ALL', 'label': 'Tümü'},
    {'key': 'CREATED', 'label': 'Araç Kabul'},
    {'key': 'DIAGNOSTICS', 'label': 'Ekspertiz'},
    {'key': 'IN_PROGRESS', 'label': 'Tamirde'},
    {'key': 'AWAITING_PAYMENT', 'label': 'Ödeme Bekliyor'},
    {'key': 'CLOSED', 'label': 'Kapandı'},
  ];

  Color _getStatusColor(String status) {
    switch (status) {
      case 'CREATED':
      case 'DIAGNOSTICS':
        return AppColors.accentBlue;
      case 'IN_PROGRESS':
        return AppColors.energeticOrange;
      case 'AWAITING_PAYMENT':
        return AppColors.warningAmber;
      case 'CLOSED':
        return AppColors.successGreen;
      case 'CANCELLED':
        return AppColors.dangerRed;
      default:
        return AppColors.textMuted;
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final metricsAsync = ref.watch(torosMetricsProvider);
    final ordersAsync = ref.watch(workOrdersProvider);
    final currentFilter = ref.watch(workOrderFilterProvider);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 860;
    final isDesktopShell = width >= 960;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      drawer: isDesktopShell ? null : const AppDrawer(),
      appBar: AppBar(
        automaticallyImplyLeading: !isDesktopShell,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.energeticOrange,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'TOROS',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'Oto Servis & İş Emirleri',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          ordersAsync.maybeWhen(
            data: (orders) {
              if (orders.isEmpty) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(
                  Icons.table_view_outlined,
                  color: AppColors.successGreen,
                ),
                tooltip: 'İş Emirlerini Excel / CSV Dışa Aktar',
                onPressed: () {
                  final headers = [
                    'İş Emri No',
                    'Plaka',
                    'Araç',
                    'Müşteri',
                    'Usta',
                    'Durum',
                    'Ödeme Durumu',
                    'Genel Toplam (TL)',
                    'Ödenen (TL)',
                  ];
                  final rows = orders.map((o) {
                    return [
                      o.orderNumber,
                      o.plateNumber ?? '',
                      o.vehicleInfo ?? '',
                      o.customerName ?? 'Misafir',
                      o.mechanicName ?? '-',
                      o.statusTitleTr,
                      o.paymentStatusTitleTr,
                      o.grandTotal.toStringAsFixed(2),
                      o.paidAmount.toStringAsFixed(2),
                    ];
                  }).toList();
                  CsvExportService.exportAndNotify(
                    context,
                    baseFileName:
                        'Toros_Is_Emirleri_${DateFormat('yyyyMMdd').format(DateTime.now())}',
                    headers: headers,
                    rows: rows,
                  );
                },
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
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
          IconButton(
            icon: const Icon(Icons.contacts_outlined),
            tooltip: 'Servis Müşterileri',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const TorosCustomersPage()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.directions_car_outlined),
            tooltip: 'Araçlar & Servis Geçmişi',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const TorosVehiclesPage()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () => ref.read(workOrdersProvider.notifier).refresh(),
          ),
          if (isWide)
            Padding(
              padding: const EdgeInsets.only(right: 14, left: 6),
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const NewWorkOrderPage(),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.energeticOrange,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.add_task_rounded, size: 17),
                label: const Text('Yeni İş Emri'),
              ),
            ),
        ],
      ),
      floatingActionButton: isWide
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AppColors.energeticOrange,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_task_rounded, size: 20),
              label: const Text('Yeni İş Emri'),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const NewWorkOrderPage(),
                  ),
                );
              },
            ),
      body: Column(
        children: [
          // 1. ÖZET METRİK ŞERİDİ (1px keskin kenarlık, tabular rakamlar)
          metricsAsync.maybeWhen(
            data: (metrics) => Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: AppColors.surface(context),
                border: Border(
                  bottom: BorderSide(color: AppColors.border(context)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _buildMetricCell(
                      context,
                      label: 'Aktif İş Emirleri',
                      value: '${metrics.activeWorkOrdersCount}',
                      dotColor: AppColors.accentBlue,
                    ),
                  ),
                  Container(width: 1, height: 34, color: AppColors.border(context)),
                  Expanded(
                    child: _buildMetricCell(
                      context,
                      label: 'Tamirde / Lifte',
                      value: '${metrics.inProgressCount}',
                      dotColor: AppColors.energeticOrange,
                    ),
                  ),
                  Container(width: 1, height: 34, color: AppColors.border(context)),
                  Expanded(
                    child: _buildMetricCell(
                      context,
                      label: 'Ödeme Bekleyen',
                      value: '${metrics.awaitingPaymentCount}',
                      dotColor: AppColors.warningAmber,
                    ),
                  ),
                  Container(width: 1, height: 34, color: AppColors.border(context)),
                  Expanded(
                    child: _buildMetricCell(
                      context,
                      label: 'Bugün Servis Cirosu',
                      value: _currency.format(metrics.todayRevenue),
                      dotColor: AppColors.successGreen,
                    ),
                  ),
                ],
              ),
            ),
            orElse: () => const SizedBox.shrink(),
          ),

          // 2. ARAMA VE DURUM FİLTRE ÇUBUĞU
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
                    hintText: 'Plaka, İş Emri No, Müşteri veya Telefon ara...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 17),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                              ref.read(workOrderFilterProvider.notifier).update(
                                    (s) => s.copyWith(search: ''),
                                  );
                            },
                          )
                        : null,
                  ),
                  onChanged: (val) {
                    setState(() {});
                    _searchDebounce?.cancel();
                    _searchDebounce =
                        Timer(const Duration(milliseconds: 320), () {
                      if (!mounted) return;
                      ref.read(workOrderFilterProvider.notifier).update(
                            (s) => s.copyWith(search: val.trim()),
                          );
                    });
                  },
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 32,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _statusFilters.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final filter = _statusFilters[index];
                      final isSelected = currentFilter.status == filter['key'];
                      final isDark = AppColors.isDark(context);

                      return InkWell(
                        onTap: () {
                          ref.read(workOrderFilterProvider.notifier).update(
                                (s) => s.copyWith(status: filter['key']),
                              );
                        },
                        borderRadius:
                            BorderRadius.circular(ErpTheme.buttonRadius),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? (isDark
                                    ? AppColors.energeticOrange
                                    : AppColors.corporateNavy)
                                : AppColors.bg(context),
                            borderRadius:
                                BorderRadius.circular(ErpTheme.buttonRadius),
                            border: Border.all(
                              color: isSelected
                                  ? Colors.transparent
                                  : AppColors.border(context),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            filter['label']!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected
                                  ? Colors.white
                                  : AppColors.textSecondary(context),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),

          // 3. İŞ EMİRLERİ TABLOSU (MASAÜSTÜ) / KOMPAKT LİSTE (MOBİL)
          Expanded(
            child: ordersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => StateFeedbackWidget.error(
                error: err,
                onRetry: () => ref.read(workOrdersProvider.notifier).refresh(),
              ),
              data: (orders) {
                if (orders.isEmpty) {
                  return StateFeedbackWidget.empty(
                    icon: Icons.assignment_outlined,
                    title: 'Kayıtlı İş Emri Bulunamadı',
                    message:
                        'Yeni araç kabulü yapmak için "Yeni İş Emri" butonuna tıklayın.',
                  );
                }

                if (isWide) {
                  final totalOpenAmount = orders.fold<double>(
                    0,
                    (sum, o) => sum + o.grandTotal,
                  );
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: ErpDataTable<WorkOrder>(
                      items: orders,
                      onRowTap: (order) => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              WorkOrderDetailPage(workOrderId: order.id),
                        ),
                      ),
                      columns: const [
                        ErpTableColumn(label: 'İş Emri No', fixedWidth: 128),
                        ErpTableColumn(label: 'Plaka', fixedWidth: 136),
                        ErpTableColumn(label: 'Araç & Şikayet', flex: 4),
                        ErpTableColumn(label: 'Müşteri', flex: 2),
                        ErpTableColumn(label: 'Usta', flex: 2),
                        ErpTableColumn(label: 'Durum', fixedWidth: 138),
                        ErpTableColumn(
                          label: 'Toplam (₺)',
                          fixedWidth: 118,
                          alignment: Alignment.centerRight,
                        ),
                        ErpTableColumn(
                          label: 'Kalan (₺)',
                          fixedWidth: 116,
                          alignment: Alignment.centerRight,
                        ),
                      ],
                      rowBuilder: (ctx, order, _) {
                        final statusColor = _getStatusColor(order.status);
                        final remaining = order.remainingAmount > 0
                            ? order.remainingAmount
                            : (order.grandTotal - order.paidAmount)
                                .clamp(0.0, double.infinity);

                        return [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: ErpCodePill(text: order.orderNumber),
                              ),
                              if (order.isUrgent) ...[
                                const SizedBox(width: 4),
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: AppColors.dangerRed,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          ErpPlateBadge(
                            plate: order.plateNumber ??
                                order.vehiclePlate ??
                                'PLAKASIZ',
                            compact: true,
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  order.vehicleInfo ?? 'Araç Kaydı',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary(ctx),
                                  ),
                                ),
                                Text(
                                  (order.complaint != null &&
                                          order.complaint!.trim().isNotEmpty)
                                      ? order.complaint!
                                      : order.serviceTypeTitleTr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textTertiary(ctx),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              order.customerName ??
                                  order.guestCustomerName ??
                                  'Misafir',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary(ctx),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              order.mechanicName ?? 'Atanmadı',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textTertiary(ctx),
                              ),
                            ),
                          ),
                          ErpStatusBadge(
                            label: order.statusTitleTr,
                            color: statusColor,
                          ),
                          Text(
                            _currency.format(order.grandTotal),
                            style: ErpTheme.tabular(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(ctx),
                            ),
                          ),
                          Text(
                            _currency.format(remaining),
                            style: ErpTheme.tabular(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: remaining > 0.01
                                  ? AppColors.dangerRed
                                  : AppColors.successGreen,
                            ),
                          ),
                        ];
                      },
                      footer: Row(
                        children: [
                          Text(
                            'Toplam Kayıt: ${orders.length} İş Emri',
                            style: ErpTheme.tabular(
                              fontSize: 11.5,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Liste Toplamı: ${_currency.format(totalOpenAmount)}',
                            style: ErpTheme.tabular(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 88),
                  itemCount: orders.length,
                  itemBuilder: (context, index) {
                    final order = orders[index];
                    final statusColor = _getStatusColor(order.status);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius:
                            BorderRadius.circular(ErpTheme.cardRadius),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  WorkOrderDetailPage(workOrderId: order.id),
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
                                  ErpPlateBadge(
                                    plate: order.plateNumber ??
                                        order.vehiclePlate ??
                                        'PLAKASIZ',
                                    compact: true,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      order.vehicleInfo ?? 'Araç Bilinmiyor',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        color: AppColors.textPrimary(context),
                                      ),
                                    ),
                                  ),
                                  ErpStatusBadge(
                                    label: order.statusTitleTr,
                                    color: statusColor,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${order.orderNumber} • ${order.customerName ?? "Misafir"}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ErpTheme.tabular(
                                        fontSize: 12,
                                        color: AppColors.textSecondary(context),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _currency.format(order.grandTotal),
                                    style: ErpTheme.tabular(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14.5,
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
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

  Widget _buildMetricCell(
    BuildContext context, {
    required String label,
    required String value,
    required Color dotColor,
  }) {
    return Padding(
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
                    fontWeight: FontWeight.w600,
                    color: AppColors.textTertiary(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ErpTheme.tabular(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary(context),
            ),
          ),
        ],
      ),
    );
  }
}
