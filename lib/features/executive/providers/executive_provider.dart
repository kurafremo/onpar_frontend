// lib/features/executive/providers/executive_provider.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../spare_parts/providers/spare_part_provider.dart';
import '../../toros/providers/toros_provider.dart';
import '../models/executive_dashboard_model.dart';
import '../repositories/executive_repository.dart';

final executiveRepositoryProvider = Provider<ExecutiveRepository>((ref) {
  return ExecutiveRepository();
});

/// Seçili dönem filtresi: today | week | month | all
class ExecutivePeriodNotifier extends Notifier<String> {
  @override
  String build() => 'today';

  void setPeriod(String period) {
    final p = period.toLowerCase();
    if (state != p) {
      state = p;
    }
  }
}

final executivePeriodProvider =
    NotifierProvider<ExecutivePeriodNotifier, String>(
  ExecutivePeriodNotifier.new,
);

/// Gelir grafiği gün seçici: 7 veya 30
class ExecutiveChartDaysNotifier extends Notifier<int> {
  @override
  int build() => 7;

  void setDays(int days) {
    if ((days == 7 || days == 30) && state != days) {
      state = days;
    }
  }
}

final executiveChartDaysProvider =
    NotifierProvider<ExecutiveChartDaysNotifier, int>(
  ExecutiveChartDaysNotifier.new,
);

/// GET /api/executive/summary?period=...
class ExecutiveSummaryNotifier
    extends AsyncNotifier<ExecutiveDashboardSummaryData> {
  @override
  Future<ExecutiveDashboardSummaryData> build() async {
    final period = ref.watch(executivePeriodProvider);
    final repo = ref.read(executiveRepositoryProvider);
    return repo.getSummary(period: period);
  }

  Future<void> refreshAll({bool silent = false}) async {
    final period = ref.read(executivePeriodProvider);
    final repo = ref.read(executiveRepositoryProvider);
    if (!silent) {
      state = const AsyncValue.loading();
    }
    state = await AsyncValue.guard(() => repo.getSummary(period: period));
    ref.invalidate(executiveAlertsProvider);
    ref.invalidate(executiveRevenueChartProvider);
  }

  Future<void> settleSingle(int txId) async {
    final repo = ref.read(executiveRepositoryProvider);
    await repo.settleIntercompanyTransaction(txId);
    ref.invalidate(torosMetricsProvider);
    ref.invalidate(salesDataVersionProvider);
    await refreshAll(silent: true);
  }

  Future<BulkSettleResult> settleAll() async {
    final repo = ref.read(executiveRepositoryProvider);
    final result = await repo.settleAllIntercompany();
    ref.invalidate(torosMetricsProvider);
    ref.invalidate(salesDataVersionProvider);
    await refreshAll(silent: true);
    return result;
  }

  Future<String> createManualVirman({
    required String direction,
    required double amount,
    String paymentMethod = 'Nakit',
    String? description,
  }) async {
    final repo = ref.read(executiveRepositoryProvider);
    final resp = await repo.createManualVirman(
      direction: direction,
      amount: amount,
      paymentMethod: paymentMethod,
      description: description,
    );
    ref.invalidate(torosMetricsProvider);
    await refreshAll(silent: true);
    return resp['message']?.toString() ?? 'Manuel kasa transferi tamamlandı.';
  }
}

final executiveDashboardProvider =
    AsyncNotifierProvider<ExecutiveSummaryNotifier, ExecutiveDashboardSummaryData>(
  ExecutiveSummaryNotifier.new,
);

/// GET /api/executive/charts/revenue?days=7|30
final executiveRevenueChartProvider =
    FutureProvider.autoDispose<ExecutiveRevenueChartData>((ref) async {
  final days = ref.watch(executiveChartDaysProvider);
  final repo = ref.watch(executiveRepositoryProvider);
  return repo.getRevenueChart(days: days);
});

/// GET /api/executive/alerts
final executiveAlertsProvider =
    FutureProvider.autoDispose<ExecutiveAlertsData>((ref) async {
  final repo = ref.watch(executiveRepositoryProvider);
  return repo.getAlerts();
});
