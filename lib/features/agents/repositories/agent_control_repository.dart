import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';

typedef Json = Map<String, dynamic>;

/// Sayfalı liste yanıtı (`total` + `items`).
class AgentPage {
  const AgentPage(this.total, this.items);

  final int total;
  final List<Json> items;

  factory AgentPage.fromJson(Json json) =>
      AgentPage((json['total'] as num?)?.toInt() ?? 0, jsonList(json['items']));
}

Json jsonMap(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Json> jsonList(Object? v) => v is List ? [for (final e in v) if (e is Map) jsonMap(e)] : const [];

/// Ajan Kontrol Merkezi uçları (yalnız Patron/Yönetici). Hatalar ekranda gösterilir, bu yüzden okumalar sessizdir.
class AgentControlRepository {
  static const _base = '/api/admin/agents';
  static const _zeroCleanup = '/api/pricing/pending-approvals/zero-price-cleanup';

  Future<Json> _get(String path, [Json? query]) async {
    final res = await dioClient.get(path, queryParameters: query, options: Options(extra: DioClient.silent));
    return jsonMap(res.data);
  }

  Future<String> _message(Future<Response<dynamic>> call, String fallback) async =>
      '${jsonMap((await call).data)['message'] ?? fallback}';

  Future<Json> metrics(int days) => _get('$_base/metrics', {'days': days});

  Future<Json> diagnostics(int days) => _get('$_base/diagnostics', {'days': days});

  /// Teşhis + Bulunamadı ürün ayrıntıları + site puanları (hassas değerler sunucuda ayıklanır).
  Future<Json> diagnosticsExport(int days) => _get('$_base/diagnostics/export', {'days': days});

  Future<AgentPage> domains() async => AgentPage.fromJson(await _get('$_base/domains'));

  Future<String> resetCooldown(String domain) => _message(
      dioClient.post('$_base/domains/${Uri.encodeComponent(domain)}/reset-cooldown'), 'Bekleme kaldırıldı.');

  Future<String> resetScore(String domain) =>
      _message(dioClient.post('$_base/domains/${Uri.encodeComponent(domain)}/reset-score'), 'Puan sıfırlandı.');

  Future<AgentPage> feedbackLogs({
    int offset = 0,
    int limit = 50,
    String? agent,
    String? decision,
    String? errorType,
    int? days,
  }) async =>
      AgentPage.fromJson(await _get('$_base/feedback-logs', {
        'limit': limit,
        'offset': offset,
        'agent_name': ?agent,
        'decision': ?decision,
        'error_type': ?errorType,
        'days': ?days,
      }));

  Future<AgentPage> barcodes({int offset = 0, int limit = 50, String query = ''}) async =>
      AgentPage.fromJson(await _get(
          '$_base/memory/barcodes', {'limit': limit, 'offset': offset, if (query.isNotEmpty) 'q': query}));

  Future<String> deleteBarcode(int id) =>
      _message(dioClient.delete('$_base/memory/barcodes/$id'), 'Kayıt hafızadan silindi.');

  Future<AgentPage> supplierAliases({int offset = 0, int limit = 50, String query = ''}) async =>
      AgentPage.fromJson(await _get(
          '$_base/memory/supplier-aliases', {'limit': limit, 'offset': offset, if (query.isNotEmpty) 'q': query}));

  Future<String> deleteSupplierAlias(int id) =>
      _message(dioClient.delete('$_base/memory/supplier-aliases/$id'), 'Kayıt hafızadan silindi.');

  /// 0 TL kayıtlarının önizlemesi; sunucuda hiçbir şey değişmez.
  Future<Json> previewZeroPrice() => _get(_zeroCleanup);

  /// Kayıtlar silinmez, REDDEDİLDİ olarak kapatılır. Dönüş: kapatılan kayıt sayısı.
  Future<int> cleanZeroPrice() async {
    final res = await dioClient.post(_zeroCleanup, data: {'confirm': true, 'mode': 'reject'});
    return (jsonMap(res.data)['count'] as num?)?.toInt() ?? 0;
  }
}

final agentControlRepositoryProvider = Provider<AgentControlRepository>((ref) => AgentControlRepository());
