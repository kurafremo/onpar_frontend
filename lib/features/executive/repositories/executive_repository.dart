// lib/features/executive/repositories/executive_repository.dart

import 'package:dio/dio.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/in_flight.dart';
import '../models/executive_dashboard_model.dart';

class ExecutiveApiRoutes {
  static const String summary = '/api/executive/summary';
  static const String revenueChart = '/api/executive/charts/revenue';
  static const String alerts = '/api/executive/alerts';
  static const String settleAll = '/api/executive/intercompany/settle-all';
  static const String manualVirman = '/api/executive/intercompany/manual-virman';
  static String settleTorosIntercompany(int txId) =>
      '/api/toros/intercompany-transactions/$txId/settle';
}

/// Patron ekranı okumaları 30 sn'de bir arka planda da yenilenir: aynı anda tek istek gider ve
/// hata köşe bildirimi yerine ekranın kendi hata alanında gösterilir.
class ExecutiveRepository {
  Future<Map<String, dynamic>> _read(String path, [Map<String, dynamic>? query]) {
    return InFlightRequests.run('$path|$query', () async {
      final response = await dioClient.get(
        path,
        queryParameters: query,
        options: Options(extra: DioClient.silent),
      );
      return response.data as Map<String, dynamic>;
    });
  }

  Future<ExecutiveDashboardSummaryData> getSummary({
    String period = 'today',
  }) async {
    return ExecutiveDashboardSummaryData.fromJson(
      await _read(ExecutiveApiRoutes.summary, {'period': period.toLowerCase()}),
    );
  }

  Future<ExecutiveRevenueChartData> getRevenueChart({int days = 7}) async {
    return ExecutiveRevenueChartData.fromJson(
      await _read(ExecutiveApiRoutes.revenueChart, {'days': days}),
    );
  }

  Future<ExecutiveAlertsData> getAlerts() async {
    return ExecutiveAlertsData.fromJson(await _read(ExecutiveApiRoutes.alerts));
  }

  /// GÖREV 2: Gün Sonu Mahsuplaşma Modalı -> POST /api/toros/intercompany-transactions/{tx_id}/settle
  Future<Map<String, dynamic>> settleIntercompanyTransaction(int txId) async {
    final response = await dioClient.post(
      ExecutiveApiRoutes.settleTorosIntercompany(txId),
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<BulkSettleResult> settleAllIntercompany() async {
    final response = await dioClient.post(ExecutiveApiRoutes.settleAll);
    return BulkSettleResult.fromJson(response.data as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> createManualVirman({
    required String direction,
    required double amount,
    String paymentMethod = 'Nakit',
    String? description,
  }) async {
    final cleanDesc = description?.trim();
    final response = await dioClient.post(
      ExecutiveApiRoutes.manualVirman,
      data: {
        'direction': direction,
        'amount': amount,
        'payment_method': paymentMethod,
        if (cleanDesc != null && cleanDesc.isNotEmpty) 'description': cleanDesc,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }
}
