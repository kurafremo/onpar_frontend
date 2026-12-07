import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

bool _hasActiveConnection(List<ConnectivityResult> results) {
  return results.any(
    (result) =>
        result == ConnectivityResult.wifi ||
        result == ConnectivityResult.mobile ||
        result == ConnectivityResult.ethernet ||
        result == ConnectivityResult.vpn,
  );
}

/// Ağ durumunu hem ilk açılışta (checkConnectivity) hem de değişimlerde anlık dinleyen sağlayıcı
final networkConnectivityStreamProvider = StreamProvider<bool>((ref) async* {
  try {
    final initial = await Connectivity().checkConnectivity();
    yield _hasActiveConnection(initial);
  } catch (_) {
    yield true;
  }

  yield* Connectivity().onConnectivityChanged.map(_hasActiveConnection);
});

final isOnlineProvider = Provider<bool>((ref) {
  final connectivityAsync = ref.watch(networkConnectivityStreamProvider);
  return connectivityAsync.value ?? true;
});
