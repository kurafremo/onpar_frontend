import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/dio_error_handler.dart';
import 'spare_part_provider.dart';
import 'supplier_provider.dart';

/// Asenkron Yapay Zeka Görev Telemetrisi (Job ID ve Polling Durumu)
class AiJobTelemetry {
  final String? jobId;
  final String status; // 'idle', 'pending', 'processing', 'completed', 'failed'
  final int pollCount;
  final int elapsedSeconds;

  const AiJobTelemetry({
    this.jobId,
    this.status = 'idle',
    this.pollCount = 0,
    this.elapsedSeconds = 0,
  });

  AiJobTelemetry copyWith({
    String? jobId,
    String? status,
    int? pollCount,
    int? elapsedSeconds,
  }) {
    return AiJobTelemetry(
      jobId: jobId ?? this.jobId,
      status: status ?? this.status,
      pollCount: pollCount ?? this.pollCount,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
    );
  }
}

class AiJobTelemetryNotifier extends Notifier<AiJobTelemetry> {
  @override
  AiJobTelemetry build() => const AiJobTelemetry();

  void updateTelemetry(AiJobTelemetry next) {
    state = next;
  }

  void reset() {
    state = const AiJobTelemetry();
  }
}

final aiJobTelemetryProvider =
    NotifierProvider<AiJobTelemetryNotifier, AiJobTelemetry>(
  AiJobTelemetryNotifier.new,
);

/// Yapay Zeka Dükkan ve Finans Raporu Sağlayıcısı (Asynchronous Task + 3s Polling Architecture)
class AiReportNotifier extends AsyncNotifier<String?> {
  Timer? _pollingTimer;
  bool _isCancelled = false;

  @override
  Future<String?> build() async {
    ref.onDispose(_stopPolling);
    return null;
  }

  void _stopPolling() {
    _isCancelled = true;
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  Future<void> generateShopReport() async {
    _stopPolling();
    _isCancelled = false;
    state = const AsyncValue.loading();

    ref.read(aiJobTelemetryProvider.notifier).updateTelemetry(
          const AiJobTelemetry(
            jobId: null,
            status: 'pending',
            pollCount: 0,
            elapsedSeconds: 0,
          ),
        );

    try {
      final repository = ref.read(sparePartRepositoryProvider);

      List<dynamic> parts = [];
      try {
        parts = await repository.getSpareParts(query: '');
      } catch (_) {}

      List<dynamic> sales = [];
      try {
        sales = await repository.getSalesHistory();
      } catch (_) {}

      List<dynamic> suppliers = [];
      try {
        suppliers = await ref.read(supplierProvider.future);
      } catch (_) {}

      final partsInfo = parts
          .take(60)
          .map(
            (p) =>
                "- ${p.name} (Stok: ${p.stockQuantity}, Alış: ${p.buyPrice}₺, Satış: ${p.sellPrice}₺)",
          )
          .join('\n');
      final salesInfo = sales
          .take(50)
          .map((s) => "- ${s.quantity} adet ${s.partName} satıldı.")
          .join('\n');
      final suppliersInfo =
          suppliers.take(30).map((s) => "- ${s.name}").join('\n');

      final prompt = """
Sen On-Par Otomotiv B2B ERP sisteminin Baş Finans ve İşletme Analistisin.
Aşağıda dükkanımızın anlık verileri bulunmaktadır.

MEVCUT PARÇALAR (İlk 60):
${partsInfo.trim().isEmpty ? "Veritabanında hiç yedek parça bulunmamaktadır." : partsInfo}

SON SATIŞLAR (İlk 50):
${salesInfo.trim().isEmpty ? "Henüz hiç satış yapılmamıştır." : salesInfo}

TEDARİKÇİLER:
${suppliersInfo.trim().isEmpty ? "Kayıtlı tedarikçi bulunmamaktadır." : suppliersInfo}

ÖNEMLİ KURAL (SİSTEM MİMARİSİ): 
Eğer yukarıdaki veriler (parçalar ve satışlar) boşsa, KESİNLİKLE hayal gücünü kullanarak sahte veya uydurma analiz yapma. Raporu yazmayı reddet ve sadece şu mesajı ver: 
"Şu an sistemde analiz edilebilecek kayıtlı ürün veya satış bulunmamaktadır. Rapor oluşturabilmem için lütfen sisteme barkod ile parça ekleyin ve satış işlemi gerçekleştirin."

Eğer veriler BOŞ DEĞİLSE, lütfen şu başlıklar altında kurumsal, net ve aksiyon odaklı bir işletme raporu hazırla:
1. Genel Durum ve Stok Sağlığı
2. Kritik/Tükenmek Üzere Olan Ürünler & Sipariş Tavsiyesi
3. Satış Trendleri ve En Çok Kazandıran Parçalar
4. Tedarikçi İlişkileri & Fiyat/Maliyet İpuçları
5. Gelecek Hafta İçin 3 Kritik Eylem Önerisi
""";

      // 1. ADIM: Asenkron Görevi Başlat ve Job ID Al (524/503 Geçici Hata Korumalı)
      final Response startResponse = await _startReportJobWithRetry(prompt);

      final startData = startResponse.data;

      // Geriye dönük uyumluluk: Sunucu doğrudan sonucu döndürdüyse
      if (startData is Map &&
          startData['job_id'] == null &&
          (startData['report'] != null ||
              startData['data'] != null ||
              startData['result'] != null)) {
        final directResult =
            (startData['report'] ?? startData['data'] ?? startData['result'])
                .toString();
        ref.read(aiJobTelemetryProvider.notifier).updateTelemetry(
              const AiJobTelemetry(status: 'completed'),
            );
        state = AsyncValue.data(directResult);
        return;
      }

      final String? jobId =
          startData is Map ? startData['job_id']?.toString() : null;
      if (jobId == null || jobId.isEmpty) {
        throw Exception('Sunucudan geçerli bir görev kimliği (job_id) alınamadı.');
      }

      final initialStatus =
          (startData is Map ? startData['status']?.toString() : null) ??
              'pending';

      ref.read(aiJobTelemetryProvider.notifier).updateTelemetry(
            AiJobTelemetry(
              jobId: jobId,
              status: initialStatus,
              pollCount: 0,
              elapsedSeconds: 0,
            ),
          );

      // 2. ADIM: Her 3 Saniyede Bir Polling İle Görev Durumunu Sorgula
      await _pollJobUntilCompleted(jobId);
    } on DioException catch (e) {
      final errMsg = _humanizeAiError(DioErrorHandler.getErrorMessage(e));
      ref.read(aiJobTelemetryProvider.notifier).updateTelemetry(
            const AiJobTelemetry(status: 'failed'),
          );
      state = AsyncValue.error(errMsg, StackTrace.current);
    } catch (error, stackTrace) {
      ref.read(aiJobTelemetryProvider.notifier).updateTelemetry(
            const AiJobTelemetry(status: 'failed'),
          );
      state = AsyncValue.error(
        _humanizeAiError(DioErrorHandler.getErrorMessage(error)),
        stackTrace,
      );
    }
  }

  static String _humanizeAiError(String raw) {
    final trimmed = raw.trim();
    final lower = trimmed.toLowerCase();
    if (lower.contains('503') ||
        lower.contains('unavailable') ||
        lower.contains('overloaded') ||
        lower.contains('high demand')) {
      return 'Google yapay zeka sunucularında anlık yoğunluk yaşanıyor. Lütfen birkaç saniye bekleyip tekrar deneyin.';
    }
    if (lower.contains('429') ||
        lower.contains('resource_exhausted') ||
        lower.contains('quota')) {
      return 'Yapay zeka servis kotası anlık olarak doldu. Lütfen 30 saniye bekleyip tekrar deneyin.';
    }
    if (lower.contains('504') ||
        lower.contains('deadline_exceeded') ||
        lower.contains('timed out')) {
      return 'Yapay zeka analiz süresi zaman aşımına uğradı. Lütfen tekrar deneyin.';
    }
    if (lower.contains("{'error':") || lower.contains('{"error":')) {
      return 'Yapay zeka analizi sırasında geçici bir servis hatası oluştu. Lütfen tekrar deneyin.';
    }
    return trimmed;
  }

  Future<Response> _startReportJobWithRetry(String prompt) async {
    for (int attempt = 1; attempt <= 2; attempt++) {
      try {
        return await dioClient.post(
          '/api/ai/generate-report',
          data: {'prompt': prompt},
        );
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 404 || code == 307) {
          return await dioClient.post(
            '/ai/generate-report',
            data: {'prompt': prompt},
          );
        }
        final isTransientGateway =
            code == 502 || code == 503 || code == 504 || code == 524;
        if (isTransientGateway && attempt < 2) {
          await Future.delayed(const Duration(milliseconds: 1500));
          continue;
        }
        rethrow;
      }
    }
    throw Exception('Yapay zeka analiz görevi başlatılamadı.');
  }

  Future<void> _pollJobUntilCompleted(String jobId) async {
    const pollInterval = Duration(seconds: 3);
    const maxAttempts = 100; // Maksimum ~5 dakika (100 * 3sn)
    int attempt = 0;
    int transientGatewayErrors = 0;

    while (!_isCancelled && attempt < maxAttempts) {
      await Future.delayed(pollInterval);
      if (_isCancelled) return;

      attempt++;
      final elapsed = attempt * 3;

      Response statusResponse;
      try {
        statusResponse = await dioClient.get(
          '/api/ai/generate-report/status/$jobId',
        );
        transientGatewayErrors = 0;
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        final isTransientGateway =
            code == 502 || code == 503 || code == 504 || code == 524;
        if (code == 404) {
          statusResponse = await dioClient.get(
            '/ai/generate-report/status/$jobId',
          );
          transientGatewayErrors = 0;
        } else if ((DioErrorHandler.isConnectionError(e) ||
                (isTransientGateway && transientGatewayErrors < 3)) &&
            attempt < maxAttempts) {
          if (isTransientGateway) transientGatewayErrors++;
          // Anlık ağ veya 502/503 geçit dalgalanmasında polling'i kırma, sonraki turda tekrar dene
          continue;
        } else {
          rethrow;
        }
      }

      final payload = statusResponse.data;
      if (payload is! Map) continue;

      final currentStatus =
          (payload['status']?.toString() ?? 'processing').toLowerCase();

      ref.read(aiJobTelemetryProvider.notifier).updateTelemetry(
            AiJobTelemetry(
              jobId: jobId,
              status: currentStatus,
              pollCount: attempt,
              elapsedSeconds: elapsed,
            ),
          );

      if (currentStatus == 'completed') {
        final reportContent = (payload['result'] ??
                payload['report'] ??
                payload['data'] ??
                payload['content'] ??
                '')
            .toString();
        state = AsyncValue.data(reportContent);
        return;
      } else if (currentStatus == 'failed') {
        final errorDetail = _humanizeAiError(
          payload['error']?.toString() ?? 'Yapay zeka analizi tamamlanamadı.',
        );
        throw Exception(errorDetail);
      }
      // 'pending' veya 'processing' ise döngü 3 saniye sonra tekrar sorar
    }

    if (!_isCancelled) {
      throw Exception(
        'Yapay zeka analizi beklenenden uzun sürdü. Lütfen tekrar deneyin.',
      );
    }
  }
}

final aiReportProvider = AsyncNotifierProvider<AiReportNotifier, String?>(
  AiReportNotifier.new,
);
