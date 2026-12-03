import 'package:flutter/material.dart';

/// Tracks the open screens so the mini player can sit on every screen except
/// the home screen (which has its own above the bottom bar), the settings
/// screens and the full player.
class MiniRouteWatch extends NavigatorObserver {
  static final List<Route<dynamic>> _stack = <Route<dynamic>>[];

  /// True when the app-wide mini player should be shown.
  static final ValueNotifier<bool> showGlobalMini = ValueNotifier<bool>(false);

  void _update() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      var show = _stack.length > 1;
      if (show) {
        final name = _stack.last.settings.name ?? '';
        if (name.startsWith('/settings') || name == '/now') show = false;
      }
      showGlobalMini.value = show;
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) {
      _stack.add(route);
      _update();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_stack.remove(route)) _update();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_stack.remove(route)) _update();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _stack.remove(oldRoute);
    if (newRoute is PageRoute) _stack.add(newRoute);
    _update();
  }
}
