import 'dart:async';
import 'package:material_ui/material_ui.dart';

class RefreshBus {
  RefreshBus._();
  static final RefreshBus instance = RefreshBus._();

  static const Set<String> outsideSchedules = {
    'home_tab',
    'student_profile',
    'degree_progress',
    'notifications',
    'printer',
    'calendar',
    'alarms',
    'materials',
    'prerequisites',
    'quiet_mode_settings_changed',
    'app_lock_settings_changed',
    'home_card_settings_changed',
  };

  String? _reason;
  String? get reason => _reason;

  final _controller = StreamController<String?>.broadcast();
  Stream<String?> get stream => _controller.stream;

  bool isReason(String value) => _reason == value;
  bool isAnyReason(Iterable<String> values) => values.contains(_reason);

  void notify({String? reason}) {
    _reason = reason;
    _controller.add(reason);
  }
}

mixin RefreshBusState<T extends StatefulWidget> on State<T> {
  final Map<void Function(), StreamSubscription<String?>> _subscribers = {};

  String? get refreshBusReason => RefreshBus.instance.reason;
  bool isRefreshingFrom(String r) => RefreshBus.instance.isReason(r);
  bool isRefreshingFromAny(Iterable<String> r) =>
      RefreshBus.instance.isAnyReason(r);

  void safeSetState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  void bindRefreshBus(void Function() handler) {
    if (_subscribers.containsKey(handler)) return;
    _subscribers[handler] = RefreshBus.instance.stream.listen((reason) {
      RefreshBus.instance._reason = reason;
      handler();
    });
  }

  void unbindRefreshBus(void Function() handler) {
    final sub = _subscribers.remove(handler);
    sub?.cancel();
  }

  @override
  void dispose() {
    for (final sub in _subscribers.values) {
      sub.cancel();
    }
    _subscribers.clear();
    super.dispose();
  }
}
