import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:preconnect/tools/drafts.dart';

class LastScreen extends NavigatorObserver {
  LastScreen._();

  static LastScreen instance = LastScreen._();

  @visibleForTesting
  static LastScreen fresh() => instance = LastScreen._();

  static const String _screensKey = 'screens';
  static const String _scrollKey = 'scroll';
  static const Duration _window = Duration(seconds: 15);

  Widget? Function(String name, String value)? pageFor;
  final List<Route<dynamic>> _routes = [];
  late List<String> _waiting = _saved(_screensKey);
  late List<String> _scroll = _saved(_scrollKey);
  late final DateTime _until = DateTime.now().add(_window);
  String? _reopening;

  static List<String> _saved(String key) => [
    for (final line in Drafts.instance.read(key).split('\n'))
      if (line.isNotEmpty) line,
  ];

  static String? _idOf(Route<dynamic> route) => switch (route.settings) {
    RouteSettings(name: null, arguments: final String id) => id,
    _ => null,
  };

  static (String, String) _split(String id) {
    final at = id.indexOf(':');
    return at < 0 ? (id, '') : (id.substring(0, at), id.substring(at + 1));
  }

  static Future<T?> open<T>(BuildContext context, String id, Widget page) =>
      Navigator.of(context).push<T>(
        _ScreenRoute<T>(
          instant: instance._reopening == id,
          settings: RouteSettings(arguments: id),
          builder: (_) => instance.keepScroll(id, page),
        ),
      );

  static void reopen(
    BuildContext context,
    String name,
    void Function(String value) open,
  ) {
    final id = instance._waiting.firstOrNull;
    if (id == null || _split(id).$1 != name) return;
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted ||
          instance._waiting.firstOrNull != id ||
          DateTime.now().isAfter(instance._until) ||
          !(ModalRoute.isCurrentOf(context) ?? false)) {
        return;
      }
      instance._take(id);
      open(_split(id).$2);
    });
  }

  bool isOpen(String id) =>
      _routes.isNotEmpty && _routes.last.isCurrent && _idOf(_routes.last) == id;

  void restore() {
    final id = _waiting.firstOrNull;
    final navigator = this.navigator;
    if (id == null || navigator == null || _reopening != null) return;
    final (name, value) = _split(id);
    final page = pageFor?.call(name, value);
    if (page == null) return;
    _take(id);
    unawaited(open<void>(navigator.context, id, page));
  }

  void _take(String id) {
    _waiting.removeAt(0);
    _reopening = id;
  }

  void forget() {
    _reopening = null;
    _scroll = const [];
    if (_waiting.isEmpty) return;
    _waiting = [];
    _save();
  }

  void _save() => Drafts.instance.write(
    _screensKey,
    [..._routes.map(_idOf).nonNulls, ..._waiting].join('\n'),
    now: true,
  );

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute) return;
    if (previousRoute != null) {
      final id = _idOf(route);
      if (id != null && (id == _reopening || id == _waiting.firstOrNull)) {
        if (_reopening == null) _waiting.removeAt(0);
        _reopening = null;
        WidgetsBinding.instance.addPostFrameCallback((_) => restore());
      } else {
        forget();
      }
    }
    _routes.add(route);
    _save();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) forget();
    didRemove(route, previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_routes.remove(route)) _save();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _routes.remove(oldRoute);
    if (newRoute is PageRoute) _routes.add(newRoute);
    _save();
  }

  Widget keepScroll(String id, Widget page) =>
      NotificationListener<Notification>(
        onNotification: (notification) {
          switch (notification) {
            case ScrollMetricsNotification(depth: 0, :final metrics)
                when metrics.axisDirection == AxisDirection.down:
              _restoreScroll(id, metrics, notification.context);
            case ScrollStartNotification(depth: 0, :final metrics)
                when metrics.axis == Axis.vertical:
              _scroll = const [];
            case ScrollEndNotification(depth: 0, :final metrics)
                when metrics.axisDirection == AxisDirection.down:
              Drafts.instance.write(
                _scrollKey,
                metrics.pixels <= 0 ? '' : '$id\n${metrics.pixels.round()}',
              );
          }
          return false;
        },
        child: page,
      );

  void _restoreScroll(String id, ScrollMetrics metrics, BuildContext context) {
    if (_scroll.length != 2 || _scroll.first != id) return;
    final offset = double.tryParse(_scroll.last) ?? 0;
    if (metrics.maxScrollExtent < offset) return;
    _scroll = const [];
    if (DateTime.now().isAfter(_until)) return;
    Scrollable.maybeOf(context)?.position.jumpTo(offset);
  }
}

class _ScreenRoute<T> extends MaterialPageRoute<T> {
  _ScreenRoute({
    required super.builder,
    required super.settings,
    required this.instant,
  });

  final bool instant;

  @override
  Duration get transitionDuration =>
      instant ? Duration.zero : super.transitionDuration;
}
