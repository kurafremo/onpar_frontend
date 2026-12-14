/// Aynı anda istenen aynı okuma (GET) isteğini tekilleştirir: ikinci çağıran, süren isteğin
/// sonucunu paylaşır. Sonuç ÖNBELLEKLENMEZ; istek bitince kayıt silinir.
///
/// Her yazma isteğinden sonra [clear] çağrılır (bkz. `DioClient`): kayıttan hemen sonraki
/// yenileme, kayıttan önce başlamış bayat bir isteğe bağlanmaz.
class InFlightRequests {
  InFlightRequests._();

  static final Map<String, Future<Object?>> _pending = {};

  static Future<T> run<T>(String key, Future<T> Function() request) {
    final existing = _pending[key];
    if (existing is Future<T>) return existing;

    late final Future<T> future;
    future = request().whenComplete(() {
      if (identical(_pending[key], future)) _pending.remove(key);
    });
    _pending[key] = future;
    return future;
  }

  static void clear() => _pending.clear();
}
