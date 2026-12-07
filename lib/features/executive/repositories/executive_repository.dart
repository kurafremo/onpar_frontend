// lib/features/executive/repositories/executive_repository.dart

import '../../../core/network/dio_client.dart';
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

class ExecutiveRepository {
  Future<ExecutiveDashboardSummaryData> getSummary({
    String period = 'today',
  }) async {
    final response = await dioClient.get(
      ExecutiveApiRoutes.summary,
      queryParameters: {'period': period.toLowerCase()},
    );
    return ExecutiveDashboardSummaryData.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  Future<ExecutiveRevenueChartData> getRevenueChart({int days = 7}) async {
    final response = await dioClient.get(
      ExecutiveApiRoutes.revenueChart,
      queryParameters: {'days': days},
    );
    return ExecutiveRevenueChartData.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  Future<ExecutiveAlertsData> getAlerts() async {
    final response = await dioClient.get(ExecutiveApiRoutes.alerts);
    return ExecutiveAlertsData.fromJson(response.data as Map<String, dynamic>);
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
