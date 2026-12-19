import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_client.dart';
import '../models/pending_approval_model.dart';
import 'spare_part_provider.dart';

final agentStatusProvider = FutureProvider.autoDispose<AgentStatusInfo>((ref) async {
  Response response;
  try {
    response = await dioClient.get('/api/pricing/agent/status');
  } on DioException catch (e) {
    if (e.response?.statusCode == 404) {
      response = await dioClient.get('/pricing/agent/status');
    } else {
      rethrow;
    }
  }
  return AgentStatusInfo.fromJson(response.data as Map<String, dynamic>);
});

/// Tekli onay/ret gövdesi. Varsayılan onay yalnız piyasa referansını kaydeder;
/// marj koruma, alış fiyatı güncellenmiyorsa anlamsız olduğundan gönderilmez.
Map<String, dynamic> buildApprovalActionPayload({
  required String action,
  bool updateBuyPrice = false,
  bool applyToSellPrice = false,
  double? customSellPrice,
  String? note,
}) =>
    {
      'action': action,
      'update_buy_price': updateBuyPrice,
      'apply_to_sell_price': updateBuyPrice && applyToSellPrice,
      'custom_sell_price': customSellPrice,
      'note': note ?? '',
    };

class PendingApprovalsNotifier extends AsyncNotifier<List<PendingPriceApproval>> {
  @override
  Future<List<PendingPriceApproval>> build() async {
    return _fetchApprovals();
  }

  Future<List<PendingPriceApproval>> _fetchApprovals() async {
    Response response;
    try {
      // OPEN: geçerli öneriler + Bulunamadı + Hata (filtreler istemcide uygulanır)
      response = await dioClient.get(
        '/api/pricing/pending-approvals',
        queryParameters: {'status_filter': 'OPEN'},
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        response = await dioClient.get(
          '/pricing/pending-approvals',
          queryParameters: {'status_filter': 'OPEN'},
        );
      } else {
        rethrow;
      }
    }
    final data = response.data as List<dynamic>? ?? [];
    return data
        .map((e) => PendingPriceApproval.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _fetchApprovals());
    ref.invalidate(agentStatusProvider);
  }

  /// Sunucunun sonuç mesajını döndürür (hangi fiyatların değiştiğini söyler).
  Future<String?> takeAction({
    required int approvalId,
    required String action, // 'APPROVE' veya 'REJECT'
    bool updateBuyPrice = false,
    bool applyToSellPrice = false,
    double? customSellPrice,
    String? note,
  }) async {
    final payload = buildApprovalActionPayload(
      action: action,
      updateBuyPrice: updateBuyPrice,
      applyToSellPrice: applyToSellPrice,
      customSellPrice: customSellPrice,
      note: note,
    );
    Response response;
    try {
      response = await dioClient.post(
        '/api/pricing/pending-approvals/$approvalId/action',
        data: payload,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        response = await dioClient.post(
          '/pricing/pending-approvals/$approvalId/action',
          data: payload,
        );
      } else {
        rethrow;
      }
    }
    await refresh();
    ref.invalidate(sparePartsProvider);
    ref.invalidate(brandPartsProvider);
    ref.invalidate(criticalSparePartsProvider);
    final data = response.data;
    return data is Map ? data['message']?.toString() : null;
  }

  Future<Map<String, dynamic>> _postBulk(
    String action,
    Map<String, dynamic> payload,
  ) async {
    Response response;
    try {
      response = await dioClient.post(
        '/api/pricing/pending-approvals/$action',
        data: payload,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        response = await dioClient.post(
          '/pricing/pending-approvals/$action',
          data: payload,
        );
      } else {
        rethrow;
      }
    }
    await refresh();
    ref.invalidate(sparePartsProvider);
    final data = response.data;
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// Seçilenleri tek transaction ile onaylar (sunucu 0 TL ve açık onaysız sapmayı reddeder).
  Future<Map<String, dynamic>> bulkApprove(
    List<int> ids, {
    bool confirmOutliers = false,
    bool updateBuyPrice = false,
    bool updateSellPrice = false,
  }) =>
      _postBulk('bulk-approve', {
        'ids': ids,
        'confirm_outliers': confirmOutliers,
        'update_buy_price': updateBuyPrice,
        'update_sell_price': updateSellPrice,
      });

  Future<Map<String, dynamic>> bulkReject(List<int> ids, {String? note}) =>
      _postBulk('bulk-reject', {'ids': ids, 'note': note});

  Future<Map<String, dynamic>> bulkDelete(List<int> ids) =>
      _postBulk('bulk-delete', {'ids': ids});

  /// Ajanı tetikler ve arka plandaki tarama tamamlanana kadar durumu izler
  Future<String> triggerAgentRun({bool dryRun = false}) async {
    Response response;
    try {
      response = await dioClient.post(
        '/api/pricing/agent/run',
        queryParameters: {'dry_run': dryRun},
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        response = await dioClient.post(
          '/pricing/agent/run',
          queryParameters: {'dry_run': dryRun},
        );
      } else {
        rethrow;
      }
    }

    ref.invalidate(agentStatusProvider);

    // Arka plandaki ajan görevi bitene kadar kısa aralıklarla durumu kontrol et
    const pollDelay = Duration(seconds: 2);
    const maxPolls = 45; // Azami 90 saniye izleme
    for (int i = 0; i < maxPolls; i++) {
      await Future.delayed(pollDelay);
      try {
        final statusResp = await dioClient.get('/api/pricing/agent/status');
        final statusData = statusResp.data;
        if (statusData is Map<String, dynamic>) {
          final running = statusData['is_running'] == true;
          if (!running) {
            break;
          }
        }
      } catch (_) {
        break;
      }
    }

    await refresh();
    return response.data is Map && response.data['message'] != null
        ? response.data['message'].toString()
        : 'Fiyat Ajanı taraması başarıyla tamamlandı.';
  }
}

final pendingApprovalsProvider =
    AsyncNotifierProvider<PendingApprovalsNotifier, List<PendingPriceApproval>>(
  PendingApprovalsNotifier.new,
);
