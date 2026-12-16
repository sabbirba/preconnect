import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/tools/app_icons.dart';

class NativeMenuOption {
  const NativeMenuOption({
    required this.label,
    required this.onSelected,
    this.subtitle,
    this.checked = false,
  });

  final String label;
  final String? subtitle;
  final bool checked;
  final VoidCallback onSelected;
}

class NativeAction {
  const NativeAction({
    required this.label,
    this.icon,
    this.text,
    this.onTap,
    this.selected = false,
    this.loading = false,
    this.menu,
    this.menuTitle,
  });

  final String label;
  final IconData? icon;
  final String? text;
  final VoidCallback? onTap;
  final bool selected;
  final bool loading;
  final List<NativeMenuOption>? menu;
  final String? menuTitle;
}

class NativeHeader {
  const NativeHeader({
    required this.title,
    this.subtitle = '',
    this.subtitleColor,
    this.onBack,
    this.onTitleTap,
    this.actions = const [],
  });

  final String title;
  final String subtitle;
  final Color? subtitleColor;
  final VoidCallback? onBack;
  final VoidCallback? onTitleTap;
  final List<NativeAction> actions;
}

class NativeShell {
  NativeShell._();

  static const _channel = MethodChannel('preconnect/shell');
  static final Map<IconData, String> _symbols = {
    Icons.sync_rounded: 'arrow.clockwise',
    Icons.logout: 'rectangle.portrait.and.arrow.right',
    Icons.help_outline_rounded: 'questionmark.circle',
    Icons.open_in_new_rounded: 'arrow.up.right.square',
    Icons.history_rounded: 'clock.arrow.circlepath',
    Icons.picture_as_pdf_outlined: 'doc.richtext',
    Icons.done_all_rounded: 'checkmark.circle',
    Icons.search_rounded: 'magnifyingglass',
    Icons.delete_outline_rounded: 'trash',
    Icons.add_circle_outline_rounded: 'plus.circle',
    Icons.add_rounded: 'plus',
    Icons.settings_outlined: 'gearshape',
    Icons.ios_share_rounded: 'square.and.arrow.up',
    Icons.star_rounded: 'star.fill',
    Icons.star_outline_rounded: 'star',
    Icons.person_outline_rounded: 'person',
    Icons.filter_list_rounded: 'line.3.horizontal.decrease',
    Icons.download_for_offline_outlined: 'arrow.down.circle',
    Icons.download_for_offline_rounded: 'arrow.down.circle.fill',
    Icons.calendar_month_rounded: 'calendar',
    Icons.block_rounded: 'nosign',
    Icons.dark_mode_outlined: 'moon',
    Icons.wb_sunny_outlined: 'sun.max',
    Icons.delete_sweep_outlined: 'trash',
    Icons.edit_outlined: 'pencil',
    Icons.info_outline_rounded: 'info.circle',
    Icons.notifications_none_rounded: 'bell',
    Icons.notifications_off_outlined: 'bell.slash',
    Icons.refresh_rounded: 'arrow.clockwise',
    Icons.science_outlined: 'flask',
    Icons.swap_horiz_rounded: 'arrow.left.arrow.right',
    Icons.tune_rounded: 'slider.horizontal.3',
  };

  static bool enabled = false;
  static final ValueNotifier<double> barHeight = ValueNotifier(54);

  static NativeHeader? _header;
  static final List<PopupRoute<dynamic>> _modals = [];
  static final NavigatorObserver observer = _ModalObserver();
  static bool _dark = false;
  static bool _scheduled = false;
  static ModalRoute<dynamic>? _route;
  static double _offset = 0;
  static double _width = 0;
  static String? _sent;
  static VoidCallback? _back;
  static VoidCallback? _titleTap;
  static VoidCallback? onShortcut;
  static List<NativeAction> _actions = const [];

  static Future<void> init() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      enabled = await _channel.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      enabled = false;
    }
    if (!enabled) return;
    _channel.setMethodCallHandler(_handle);
    unawaited(_channel.invokeMethod<void>('update', {'header': null}));
  }

  static void page(BuildContext context, NativeHeader? header) {
    if (!enabled) return;
    if (!TickerMode.valuesOf(context).enabled) return;
    final route = ModalRoute.of(context);
    if (!(route?.isCurrent ?? true)) return;
    _follow(route);
    _header = header;
    _dark = Theme.of(context).brightness == Brightness.dark;
    _width = MediaQuery.sizeOf(context).width;
    _schedule();
  }

  static Future<bool> alert({
    required String title,
    required String message,
    required String cancel,
    required String confirm,
    bool destructive = false,
  }) async {
    final result = await _channel.invokeMethod<bool>('alert', {
      'title': title,
      'message': message,
      'cancel': cancel,
      'confirm': confirm,
      'destructive': destructive,
    });
    return result ?? false;
  }

  static void toast(String message) {
    _channel
        .invokeMethod<void>('toast', {'message': message})
        .catchError((_) {});
  }

  static Future<int?> select({
    String? title,
    required List<({String label, String? subtitle, bool checked})> options,
    Rect? anchor,
  }) {
    return _channel.invokeMethod<int>('select', {
      'title': title,
      'options': [
        for (final option in options)
          {
            'label': option.label,
            'subtitle': option.subtitle,
            'checked': option.checked,
          },
      ],
      'rect': _rect(anchor),
    });
  }

  static Map<String, double>? _rect(Rect? rect) => rect == null
      ? null
      : {'x': rect.left, 'y': rect.top, 'w': rect.width, 'h': rect.height};

  static Future<int?> menu({
    required List<({String label, IconData icon, bool destructive})> items,
    required Rect anchor,
  }) {
    return _channel.invokeMethod<int>('menu', {
      'rect': _rect(anchor),
      'items': [
        for (final item in items)
          {
            'label': item.label,
            'symbol': _symbols[item.icon] ?? appSymbolName(item.icon),
            'destructive': item.destructive,
          },
      ],
    });
  }

  static Future<DateTime?> date({
    required DateTime initial,
    required DateTime first,
    required DateTime last,
  }) async {
    final picked = await _channel.invokeMethod<int>('date', {
      'initial': initial.millisecondsSinceEpoch,
      'first': first.millisecondsSinceEpoch,
      'last': last.millisecondsSinceEpoch,
    });
    if (picked == null) return null;
    final date = DateTime.fromMillisecondsSinceEpoch(picked);
    return DateTime(date.year, date.month, date.day);
  }

  static Future<({int hour, int minute})?> time({
    required int hour,
    required int minute,
  }) async {
    final result = await _channel.invokeMapMethod<String, int>('time', {
      'hour': hour,
      'minute': minute,
    });
    if (result == null) return null;
    return (hour: result['hour'] ?? hour, minute: result['minute'] ?? minute);
  }

  static void _modal(Route<dynamic> route, bool added) {
    if (route is! PopupRoute) return;
    added ? _modals.add(route) : _modals.remove(route);
    if (!enabled) return;
    final color = _modals.lastOrNull?.barrierColor;
    _channel
        .invokeMethod<void>('dim', {'color': color?.toARGB32() ?? 0})
        .catchError((_) {});
  }

  static void clear() {
    if (!enabled) return;
    _follow(null);
    _header = null;
    _schedule();
  }

  static void _follow(ModalRoute<dynamic>? route) {
    if (route != null && identical(route, _route)) return;
    _route?.animation?.removeListener(_onRouteMoved);
    _route = route;
    _offset = 0;
    route?.animation?.addListener(_onRouteMoved);
  }

  static void _onRouteMoved() {
    final route = _route;
    final navigator = route?.navigator;
    if (route == null || navigator == null || !route.isCurrent) return;
    if (!navigator.userGestureInProgress && _offset == 0) return;
    slide(
      (1 - route.animation!.value) * MediaQuery.sizeOf(navigator.context).width,
    );
  }

  static void slide(double offset) {
    if (!enabled || offset == _offset) return;
    _offset = offset;
    _sent = null;
    _channel.invokeMethod<void>('slide', {'x': offset}).catchError((_) {});
  }

  static void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      _flush();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  static void _flush() {
    final header = _header;
    _back = header?.onBack;
    _titleTap = header?.onTitleTap;
    _actions = header?.actions ?? const [];
    final spec = <String, Object?>{
      'dark': _dark,
      'x': _offset,
      'width': _width,
      'header': header == null
          ? null
          : {
              'title': header.title,
              'subtitle': header.subtitle,
              'subtitleColor': header.subtitleColor?.toARGB32(),
              'back': header.onBack != null,
              'titleTap': header.onTitleTap != null,
              'actions': [
                for (var i = 0; i < header.actions.length; i++)
                  _encode(i, header.actions[i]),
              ],
            },
    };
    final json = jsonEncode(spec);
    if (json == _sent) return;
    _sent = json;
    _channel.invokeMethod<void>('update', spec).catchError((_) {});
  }

  static Map<String, Object?> _encode(int index, NativeAction action) {
    final icon = action.icon;
    final glyph = appIconData(icon);
    return {
      'id': '$index',
      'label': action.label,
      'text': action.text,
      'enabled': action.onTap != null || action.menu != null,
      'selected': action.selected,
      'loading': action.loading,
      'symbol': icon == null ? null : _symbols[icon] ?? appSymbolName(icon),
      'icon': glyph == null
          ? null
          : {
              'codePoint': glyph.codePoint,
              'family': glyph.fontFamily,
              'package': glyph.fontPackage,
            },
      'title': action.menuTitle,
      'menu': action.menu == null
          ? null
          : [
              for (var i = 0; i < action.menu!.length; i++)
                {
                  'id': '$i',
                  'label': action.menu![i].label,
                  'subtitle': action.menu![i].subtitle,
                  'checked': action.menu![i].checked,
                },
            ],
    };
  }

  static Future<void> _handle(MethodCall call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'back':
        _back?.call();
      case 'title':
        _titleTap?.call();
      case 'shortcut':
        onShortcut?.call();
      case 'action':
        final index = int.tryParse('${args['id']}') ?? -1;
        if (index < 0 || index >= _actions.length) return;
        final action = _actions[index];
        final option = int.tryParse('${args['option']}');
        final menu = action.menu;
        if (option != null && menu != null && option < menu.length) {
          menu[option].onSelected();
        } else {
          action.onTap?.call();
        }
      case 'metrics':
        final top = (args['top'] as num?)?.toDouble() ?? 0;
        if (top > 0) barHeight.value = top;
    }
  }
}

class _ModalObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      NativeShell._modal(route, true);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      NativeShell._modal(route, false);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      NativeShell._modal(route, false);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) NativeShell._modal(oldRoute, false);
    if (newRoute != null) NativeShell._modal(newRoute, true);
  }
}
