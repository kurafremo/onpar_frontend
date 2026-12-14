// Geçici hata yeniden denemesi, sessiz arka plan istekleri ve mükerrer istek koruması.
import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_par/core/network/dio_client.dart';
import 'package:on_par/core/network/dio_error_handler.dart';
import 'package:on_par/core/network/in_flight.dart';
import 'package:on_par/main.dart' show noProviderRetry;

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.statuses, {this.headers = const {}});

  /// Sırayla dönen durum kodları; liste bitince sonuncusu tekrarlanır.
  final List<int> statuses;
  final Map<String, List<String>> headers;
  final List<String> paths = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final index = paths.length.clamp(0, statuses.length - 1);
    paths.add(options.path);
    return ResponseBody.fromString(
      '{"detail":"yanıt ${paths.length}"}',
      statuses[index],
      headers: {
        'content-type': ['application/json'],
        ...headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

DioException _error(String path, {String method = 'GET', int? status, DioExceptionType? type}) {
  final options = RequestOptions(path: path, method: method);
  return DioException(
    requestOptions: options,
    type: type ?? DioExceptionType.badResponse,
    response: status == null ? null : Response(requestOptions: options, statusCode: status),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    InFlightRequests.clear();
  });

  Future<int?> statusOf(Dio dio, String method, String path) async {
    try {
      final response = await dio
          .request(path, options: Options(method: method))
          .timeout(const Duration(seconds: 5));
      return response.statusCode;
    } on DioException catch (e) {
      return e.response?.statusCode;
    }
  }

  (Dio, _ScriptedAdapter) client(List<int> statuses, {Map<String, List<String>> headers = const {}}) {
    final adapter = _ScriptedAdapter(statuses, headers: headers);
    return (DioClient().instance..httpClientAdapter = adapter, adapter);
  }

  group('Yeniden deneme', () {
    test('geçici 502 sonrası ikinci deneme başarılıysa hata oluşmaz', () async {
      final (dio, adapter) = client([502, 200]);
      final watch = Stopwatch()..start();
      expect(await statusOf(dio, 'GET', '/api/x'), 200);
      expect(adapter.paths.length, 2);
      expect(watch.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 650)));
    });

    test('503 sürerse tam iki istek gider ve istek askıda kalmaz', () async {
      final (dio, adapter) = client([503]);
      expect(await statusOf(dio, 'GET', '/api/x'), 503);
      expect(adapter.paths.length, 2);
    });

    test('iki rota da 404 ise istek sonuçlanır; sonraki istekler de kilitlenmez', () async {
      final (dio, adapter) = client([404]);
      expect(await statusOf(dio, 'GET', '/api/x'), 404);
      expect(await statusOf(dio, 'GET', '/api/y'), 404);
      expect(adapter.paths, ['/api/x', '/x', '/api/y', '/y']);
    });

    test('satış kaydı 502/503 sonrası tekrar gönderilmez, 429 sonrası gönderilir', () async {
      for (final status in [502, 503]) {
        final (dio, adapter) = client([status]);
        expect(await statusOf(dio, 'POST', '/api/sales/bulk'), status);
        expect(adapter.paths.length, 1, reason: 'HTTP $status');
      }
      final (dio, adapter) = client([429, 200]);
      expect(await statusOf(dio, 'POST', '/api/sales/bulk'), 200);
      expect(adapter.paths.length, 2);
    });

    test('yazma isteği yanıt zaman aşımında tekrarlanmaz, bağlantı kurulamadıysa tekrarlanır', () {
      bool retry(String method, DioExceptionType type) =>
          DioClient.shouldRetry(_error('/api/sales', method: method, type: type));
      expect(retry('POST', DioExceptionType.receiveTimeout), isFalse);
      expect(retry('POST', DioExceptionType.connectionError), isFalse);
      expect(retry('POST', DioExceptionType.connectionTimeout), isTrue);
      expect(retry('GET', DioExceptionType.receiveTimeout), isTrue);
      expect(DioClient.shouldRetry(_error('/api/login', method: 'POST', status: 502)), isTrue);
      expect(DioClient.shouldRetry(_error('/api/x', status: 500)), isFalse);
    });

    test('sunucu uzun bekleme istiyorsa (Retry-After) 429 hemen tekrarlanmaz', () async {
      final (dio, adapter) = client([429], headers: {'retry-after': ['40']});
      expect(await statusOf(dio, 'POST', '/api/login'), 429);
      expect(adapter.paths.length, 1);
    });
  });

  test('arka plan, sessiz ve iptal edilen istekler uyarı göstermez', () {
    expect(DioClient.shouldNotify(_error('/api/spare-parts', status: 503)), isTrue);
    for (final path in ['/api/pricing/agent/status', '/pricing/agent/status', '/api/app/version']) {
      expect(DioClient.shouldNotify(_error(path, status: 503)), isFalse, reason: path);
    }
    expect(DioClient.shouldNotify(_error('/api/sales', type: DioExceptionType.cancel)), isFalse);
    final silent = _error('/api/executive/summary', status: 503);
    silent.requestOptions.extra.addAll(DioClient.silent);
    expect(DioClient.shouldNotify(silent), isFalse);
  });

  test('"meşgul" yalnız geçici kodlarda söylenir', () {
    expect(DioErrorHandler.serverErrorMessage(503), contains('meşgul'));
    expect(DioErrorHandler.serverErrorMessage(500), isNot(contains('meşgul')));
  });

  group('Mükerrer istek koruması', () {
    test('aynı anda istenen aynı veri tek istekle paylaşılır, bitince yeniden istenir', () async {
      var calls = 0;
      final gate = Completer<int>();
      Future<int> request() {
        calls++;
        return gate.future;
      }

      final all = [for (var i = 0; i < 3; i++) InFlightRequests.run('a', request)];
      expect(calls, 1);
      gate.complete(7);
      expect(await Future.wait(all), [7, 7, 7]);
      await InFlightRequests.run('a', request);
      expect(calls, 2);
    });

    test('hata paylaşılır ama kalıcılaşmaz', () async {
      Future<int> fail() async => throw StateError('x');
      final first = InFlightRequests.run('b', fail);
      final second = InFlightRequests.run('b', fail);
      await Future.wait([
        expectLater(first, throwsStateError),
        expectLater(second, throwsStateError),
      ]);
      expect(await InFlightRequests.run('b', () async => 1), 1);
    });

    test('yazma isteğinden sonra bayat okumaya bağlanılmaz', () async {
      final gate = Completer<int>();
      final stale = InFlightRequests.run('c', () => gate.future);
      final (dio, _) = client([200]);
      await statusOf(dio, 'POST', '/api/sales');
      expect(await InFlightRequests.run('c', () async => 2), 2);
      gate.complete(1);
      expect(await stale, 1);
    });

    test('hata veren sağlayıcı kendiliğinden tekrar çağrılmaz', () async {
      var calls = 0;
      final provider = FutureProvider<int>((ref) async {
        calls++;
        throw Exception('sunucu hatası');
      });
      final container = ProviderContainer(retry: noProviderRetry);
      addTearDown(container.dispose);
      container.listen(provider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expect(calls, 1);
    });
  });
}
