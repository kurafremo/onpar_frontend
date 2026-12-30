import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Yan menüde kendi satırı olan ve bir sekmenin içinde de açılabilen sayfalar.
enum ShellPage { criticalStock, pos, salesLedger, priceApprovals }

/// Menüde karşılığı olan sayfayı bu rotayla aç: yan menü vurgusu sayfayı adından tanır.
MaterialPageRoute<T> shellPageRoute<T>(ShellPage page, WidgetBuilder builder) =>
    MaterialPageRoute<T>(builder: builder, settings: RouteSettings(name: page.name));

/// OnPar sekmelerinin (Ana Panel, Katalog, POS) iç rota yığınları. Durum: her sekmede en üstte açık
/// olan menü sayfası; yoksa `null` (sekmenin kendi sayfası veya onun bir alt sayfası).
class ShellNavigationNotifier extends Notifier<List<ShellPage?>> {
  List<ShellRouteObserver> _tabs = const [];

  @override
  List<ShellPage?> build() => const [null, null, null];

  /// OnPar çalışma alanı kurulurken çağrılır; önceki kurulumdan kalan vurgu silinir.
  List<ShellRouteObserver> attach(int tabCount) {
    _tabs = List.generate(tabCount, (_) => ShellRouteObserver(_scheduleSync));
    _scheduleSync();
    return _tabs;
  }

  /// Bütün sekmelerdeki itilmiş sayfaları kapatır.
  void popAllToRoot() {
    for (final tab in _tabs) {
      tab.navigator?.popUntil((route) => route.isFirst);
    }
  }

  // Rota bildirimi widget ağacı kurulurken de gelebilir; durum çizimden sonra güncellenir.
  void _scheduleSync() {
    final source = _tabs;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!ref.mounted || !identical(source, _tabs)) return;
      final next = [for (final tab in _tabs) tab.openPage];
      if (!_sameAs(next)) state = next;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _sameAs(List<ShellPage?> next) {
    if (next.length != state.length) return false;
    for (var i = 0; i < next.length; i++) {
      if (next[i] != state[i]) return false;
    }
    return true;
  }
}

final shellNavigationProvider =
    NotifierProvider<ShellNavigationNotifier, List<ShellPage?>>(ShellNavigationNotifier.new);

/// Tek sekmenin rota yığınını izler.
class ShellRouteObserver extends NavigatorObserver {
  ShellRouteObserver(this._onChanged);

  final VoidCallback _onChanged;
  final List<Route<dynamic>> _stack = [];

  /// Adı bilinen en üstteki sayfa: fiş detayı gibi adsız alt sayfalar üst sayfasının vurgusunu korur.
  ShellPage? get openPage {
    for (final route in _stack.reversed) {
      final page = ShellPage.values.asNameMap()[route.settings.name];
      if (page != null) return page;
    }
    return null;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _onChanged();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => didRemove(route, previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _onChanged();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (index >= 0 && newRoute != null) _stack[index] = newRoute;
    _onChanged();
  }
}
