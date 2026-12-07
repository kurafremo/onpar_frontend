import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';
import '../models/vehicle_model.dart';
import '../providers/toros_provider.dart';
import 'new_work_order_page.dart';
import 'toros_vehicle_detail_page.dart';

/// Toros Kayıtlı Araçlar & Servis Karnesi Tablosu
class TorosVehiclesPage extends ConsumerStatefulWidget {
  const TorosVehiclesPage({super.key});

  @override
  ConsumerState<TorosVehiclesPage> createState() => _TorosVehiclesPageState();
}

class _TorosVehiclesPageState extends ConsumerState<TorosVehiclesPage> {
  final TextEditingController _searchController = TextEditingController();
  final NumberFormat _kmFormat = NumberFormat.decimalPattern('tr_TR');
  Timer? _searchDebounce;
  String _query = '';

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vehiclesAsync = ref.watch(torosVehiclesProvider(_query));
    final isWide = MediaQuery.sizeOf(context).width >= 860;

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Araçlar & Servis Geçmişi'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () => ref.invalidate(torosVehiclesProvider(_query)),
          ),
          if (isWide)
            Padding(
              padding: const EdgeInsets.only(right: 14, left: 6),
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const NewWorkOrderPage(),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.energeticOrange,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.add_task_rounded, size: 17),
                label: const Text('Araç Kabul Et'),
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
              label: const Text('Araç Kabul Et'),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const NewWorkOrderPage()),
                );
              },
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
              controller: _searchController,
              style: TextStyle(
                fontSize: 13.5,
                color: AppColors.textPrimary(context),
                fontFeatures: ErpTheme.tabularFigures,
              ),
              decoration: InputDecoration(
                hintText: 'Plaka, Marka, Model, Şasi (VIN) veya Müşteri ara...',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 17),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
              ),
              onChanged: (v) {
                _searchDebounce?.cancel();
                _searchDebounce = Timer(const Duration(milliseconds: 320), () {
                  if (!mounted) return;
                  setState(() => _query = v.trim());
                });
              },
            ),
          ),
          Expanded(
            child: vehiclesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => StateFeedbackWidget.error(
                error: err,
                onRetry: () => ref.invalidate(torosVehiclesProvider(_query)),
              ),
              data: (vehicles) {
                if (vehicles.isEmpty) {
                  return StateFeedbackWidget.empty(
                    icon: Icons.directions_car_outlined,
                    title: 'Kayıtlı Araç Bulunamadı',
                    message:
                        'Yeni iş emri açtığınızda araçlar burada plaka karnesiyle listelenir.',
                  );
                }

                if (isWide) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: ErpDataTable<Vehicle>(
                      items: vehicles,
                      onRowTap: (v) => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => TorosVehicleDetailPage(
                            vehicleId: v.id,
                            plate: v.plateNumber,
                          ),
                        ),
                      ),
                      columns: const [
                        ErpTableColumn(label: 'Plaka', fixedWidth: 140),
                        ErpTableColumn(label: 'Araç Marka / Model', flex: 3),
                        ErpTableColumn(label: 'Yakıt / Şasi No', flex: 3),
                        ErpTableColumn(label: 'Araç Sahibi', flex: 2),
                        ErpTableColumn(
                          label: 'Son Kilometre',
                          fixedWidth: 132,
                          alignment: Alignment.centerRight,
                        ),
                        ErpTableColumn(
                          label: 'Servis Kaydı',
                          fixedWidth: 112,
                          alignment: Alignment.centerRight,
                        ),
                        ErpTableColumn(
                          label: 'Son Giriş',
                          fixedWidth: 110,
                          alignment: Alignment.centerRight,
                        ),
                      ],
                      rowBuilder: (ctx, v, _) {
                        return [
                          ErpPlateBadge(plate: v.plateNumber, compact: true),
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(
                              v.fullTitle,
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
                              '${v.fuelType ?? "-"} • ${v.vinNumber?.isNotEmpty == true ? v.vinNumber! : "Şasi Belirtilmedi"}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ErpTheme.tabular(
                                fontSize: 12,
                                color: AppColors.textTertiary(ctx),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              v.ownerDisplayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary(ctx),
                              ),
                            ),
                          ),
                          Text(
                            '${_kmFormat.format(v.mileage)} KM',
                            style: ErpTheme.tabular(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(ctx),
                            ),
                          ),
                          ErpStatusBadge(
                            label: '${v.workOrderCount} Servis',
                            color: AppColors.accentBlue,
                            showDot: false,
                          ),
                          Text(
                            v.lastServiceDate != null
                                ? DateFormat('dd.MM.yyyy')
                                    .format(v.lastServiceDate!.toLocal())
                                : '-',
                            style: ErpTheme.tabular(
                              fontSize: 12,
                              color: AppColors.textSecondary(ctx),
                            ),
                          ),
                        ];
                      },
                      footer: Text(
                        'Toplam Kayıtlı Araç: ${vehicles.length}',
                        style: ErpTheme.tabular(
                          fontSize: 11.5,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 84),
                  itemCount: vehicles.length,
                  itemBuilder: (context, idx) {
                    final v = vehicles[idx];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius:
                            BorderRadius.circular(ErpTheme.cardRadius),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => TorosVehicleDetailPage(
                                vehicleId: v.id,
                                plate: v.plateNumber,
                              ),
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
                                    plate: v.plateNumber,
                                    compact: true,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      v.fullTitle,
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
                                    label: '${v.workOrderCount} Servis',
                                    color: AppColors.energeticOrange,
                                    showDot: false,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    v.ownerDisplayName,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary(context),
                                    ),
                                  ),
                                  Text(
                                    '${_kmFormat.format(v.mileage)} KM',
                                    style: ErpTheme.tabular(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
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
}
