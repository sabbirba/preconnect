part of 'package:preconnect/pages/ui_kit.dart';

class AppPalette {
  static const Color bgTopLight = Colors.white;
  static const Color bgBottomLight = Colors.white;
  static const Color primary = Color(0xFF1E6BE3);
  static const Color accent = Color(0xFF22B573);
  static const Color info = Color(0xFF2C9DFF);
  static const Color warning = Color(0xFFEF6C35);
  static const Color favorite = Color(0xFFFFA726);
  static const Color danger = Color(0xFFD63B3B);
  static const Color cardLight = Color(0xFFF3F4F6);
  static const Color cardDarkSurface = Color(0xFF1C1C1E);
  static const Color overlayLight = Color(0x1F767680);
  static const Color overlayDark = Color(0x3D767680);
  static const Color borderLight = Color(0x24000000);
  static const Color borderDark = Color(0x29FFFFFF);

  static Color surfaceFor(bool dark) => dark ? cardDarkSurface : cardLight;

  static Color raisedFor(bool dark) =>
      Color.alphaBlend(dark ? overlayDark : overlayLight, surfaceFor(dark));

  static Color borderFor(bool dark) => dark ? borderDark : borderLight;

  static bool _isDark(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark;
  }

  static Color bgTop(BuildContext context) {
    return _isDark(context) ? Colors.black : bgTopLight;
  }

  static Color bgBottom(BuildContext context) {
    return _isDark(context) ? Colors.black : bgBottomLight;
  }

  static SystemUiOverlayStyle overlayStyle(BuildContext context) {
    final isDark = _isDark(context);
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemStatusBarContrastEnforced: false,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
    );
  }

  static BoxDecoration backdrop(BuildContext context, {bool decorated = true}) {
    if (!decorated) {
      return BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor);
    }
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [bgTop(context), bgBottom(context)],
      ),
    );
  }

  static Color card(BuildContext context) => surfaceFor(_isDark(context));

  static Color decorColor(BuildContext context) {
    return _isDark(context)
        ? const Color(0xFFE2E8F0).withValues(alpha: 0.08)
        : const Color(0xFF94A3B8).withValues(alpha: 0.14);
  }

  static Color textPrimary(BuildContext context) {
    return _isDark(context) ? Colors.white : Colors.black87;
  }

  static Color textSecondary(BuildContext context) {
    return _isDark(context) ? Colors.white70 : Colors.black54;
  }
}

class AppPageScaffold extends StatelessWidget {
  const AppPageScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    this.icon,
    this.iconWidget,
    required this.body,
    this.actions = const [],
    this.showMenu = false,
    this.showBack = true,
    this.onHeaderTap,
    this.subtitleColor,
    this.pullToRefresh = false,
    this.underHeader = false,
  });

  final String title;
  final String subtitle;
  final IconData? icon;
  final Widget? iconWidget;
  final Widget body;
  final bool pullToRefresh;
  final bool underHeader;
  final List<Widget> actions;
  final bool showMenu;
  final bool showBack;
  final VoidCallback? onHeaderTap;
  final Color? subtitleColor;

  @override
  Widget build(BuildContext context) {
    final listen = <Listenable>[];
    final converted = nativeHeaderActions(context, actions, listen) != null;
    final native = NativeShell.enabled && converted;
    Widget publish(BuildContext context) {
      if (NativeShell.enabled) _publish(context, native);
      return _scaffold(context, native);
    }

    if (listen.isEmpty) return Builder(builder: publish);
    return ListenableBuilder(
      listenable: Listenable.merge(listen),
      builder: (context, _) => publish(context),
    );
  }

  void _publish(BuildContext context, bool native) {
    if (!native) {
      NativeShell.page(context, null);
      return;
    }
    final scope = AppBackScope.maybeOf(context);
    final navigator = Navigator.maybeOf(context, rootNavigator: true);
    VoidCallback? onBack;
    if (showBack) {
      if (scope?.canGoBack ?? false) {
        onBack = scope!.onBack;
      } else if (navigator?.canPop() ?? false) {
        onBack = () => navigator!.maybePop();
      }
    }
    NativeShell.page(
      context,
      NativeHeader(
        title: title,
        subtitle: subtitle,
        subtitleColor: subtitleColor,
        onBack: onBack,
        onTitleTap: onHeaderTap,
        actions: arrangeHeaderActions(
          nativeHeaderActions(context, actions, [])!,
          pullToRefresh: _pulls,
        ),
      ),
    );
  }

  bool get _pulls =>
      pullToRefresh || body is AppRefreshList || body is AppRefreshScroll;

  bool get _slides =>
      AppGlass.enabled &&
      (underHeader || body is AppRefreshList || body is AppRefreshScroll);

  Widget _content(Widget? header) {
    if (header != null) return _frame(header, HeaderActionButton.size + 4);
    return ValueListenableBuilder<double>(
      valueListenable: NativeShell.barHeight,
      builder: (context, height, _) => _frame(const SizedBox.shrink(), height),
    );
  }

  Widget _frame(Widget header, double height) => _slides
      ? AppUnderHeader(height: height, header: header, child: body)
      : Column(
          children: [
            SizedBox(height: height, child: header),
            Expanded(child: _StatusBarScroll(child: body)),
          ],
        );

  Widget _scaffold(BuildContext context, bool native) {
    final overlayStyle = AppPalette.overlayStyle(context);
    final header = native
        ? null
        : Padding(
            padding: showBack
                ? const EdgeInsets.fromLTRB(10, 2, 14, 2)
                : const EdgeInsets.fromLTRB(14, 2, 14, 2),
            child: _PageHeader(
              title: title,
              subtitle: subtitle,
              icon: icon,
              iconWidget: iconWidget,
              actions: actions,
              pullToRefresh: _pulls,
              showMenu: showMenu,
              showBack: showBack,
              onHeaderTap: onHeaderTap,
              subtitleColor: subtitleColor,
            ),
          );
    return ValueListenableBuilder(
      valueListenable: HomeCardPreferences.decorationNotifier,
      builder: (BuildContext context, decorationsEnabled, Widget? child) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: ClipRect(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(
                    decoration: AppPalette.backdrop(
                      context,
                      decorated: decorationsEnabled,
                    ),
                  ),
                ),
                AnnotatedRegion<SystemUiOverlayStyle>(
                  value: overlayStyle,
                  child: Material(
                    type: MaterialType.transparency,
                    child: SafeArea(
                      top: !_slides,
                      bottom: !AppGlass.enabled,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (decorationsEnabled)
                            Positioned.fill(
                              child: SafeArea(
                                bottom: false,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: pageDecorations(context),
                                ),
                              ),
                            ),
                          _content(header),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class AppUnderHeader extends StatelessWidget {
  const AppUnderHeader({
    super.key,
    this.height = 0,
    this.header,
    required this.child,
  });

  final double height;
  final Widget? header;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final inset = top + height;
    final color = AppPalette.bgTop(context);
    return Stack(
      children: [
        Positioned.fill(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: AppTopInset(
              value: inset,
              child: _StatusBarScroll(child: child),
            ),
          ),
        ),
        if (inset > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: inset + 8,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, 0.84, 1],
                    colors: [
                      color.withValues(alpha: 0.98),
                      color.withValues(alpha: 0.93),
                      color.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (header != null)
          Positioned(
            top: top,
            left: 0,
            right: 0,
            height: height,
            child: header!,
          ),
      ],
    );
  }
}

class _StatusBarScroll extends StatefulWidget {
  const _StatusBarScroll({required this.child});

  final Widget child;

  @override
  State<_StatusBarScroll> createState() => _StatusBarScrollState();
}

class _StatusBarScrollState extends State<_StatusBarScroll>
    with WidgetsBindingObserver {
  ScrollableState? _scrollable;

  @override
  void initState() {
    super.initState();
    if (appCupertino) WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void handleStatusBarTap() {
    final scrollable = _scrollable;
    if (scrollable == null || !scrollable.mounted) return;
    if (!TickerMode.valuesOf(context).enabled) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final position = scrollable.position;
    position.animateTo(
      position.pixels > 0 ? 0 : position.minScrollExtent,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
    );
  }

  bool _onScroll(ScrollNotification notification) {
    final source = notification.context;
    if (notification.depth == 0 &&
        notification.metrics.axisDirection == AxisDirection.down &&
        source != null) {
      _scrollable = Scrollable.maybeOf(source);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => appCupertino
      ? NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: widget.child,
        )
      : widget.child;
}

class AppTopInset extends InheritedWidget {
  const AppTopInset({super.key, required this.value, required super.child});

  final double value;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppTopInset>()?.value ?? 0;

  static double read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppTopInset>()?.value ?? 0;

  @override
  bool updateShouldNotify(AppTopInset oldWidget) => value != oldWidget.value;
}

List<NativeAction>? nativeHeaderActions(
  BuildContext context,
  List<Widget> actions,
  List<Listenable> listen,
) {
  final result = <NativeAction>[];
  for (final widget in actions) {
    final action = _nativeAction(context, widget, listen);
    if (action == null) return null;
    if (!identical(action, _skipAction)) result.add(action);
  }
  return result;
}

const _skipAction = NativeAction(label: '');

NativeAction? _nativeAction(
  BuildContext context,
  Widget widget,
  List<Listenable> listen,
) {
  switch (widget) {
    case HeaderActionButton(:final icon, :final tooltip, :final onTap):
      return NativeAction(label: tooltip, icon: icon, onTap: onTap);
    case AppRefreshButton(:final icon, :final onPressed, :final isLoading):
      return NativeAction(
        label: 'Refresh',
        icon: icon,
        onTap: isLoading ? null : onPressed,
        loading: isLoading,
      );
    case AppOpenInBrowserButton(:final url):
      return NativeAction(
        label: 'Open in Browser',
        icon: Icons.open_in_new_rounded,
        onTap: () => openExternalUrl(url),
      );
    case AppSelectDropdownChip():
      return widget.nativeAction;
    case SemesterSessionSelector():
      listen.add(SemesterSessionSelector.sessions);
      return widget.nativeAction;
    case AppSelectChip(
      :final label,
      :final tooltip,
      :final icon,
      :final selected,
      :final onTap,
    ):
      return NativeAction(
        label: label ?? tooltip ?? '',
        text: label,
        icon: icon,
        selected: selected,
        onTap: onTap,
      );
    case IconButton(:final AppIcon icon, :final tooltip, :final onPressed):
      return NativeAction(
        label: tooltip ?? '',
        icon: icon.icon,
        onTap: onPressed,
      );
    case IconButton(:final Icon icon, :final tooltip, :final onPressed):
      return NativeAction(
        label: tooltip ?? '',
        icon: icon.icon,
        onTap: onPressed,
      );
    case IconButton(:final tooltip, :final onPressed):
      return NativeAction(
        label: tooltip ?? '',
        text: tooltip,
        onTap: onPressed,
      );
    case ValueListenableBuilder():
      final dynamic builder = widget;
      listen.add(widget.valueListenable);
      return _nativeAction(
        context,
        builder.builder(context, widget.valueListenable.value, widget.child)
            as Widget,
        listen,
      );
    case Builder(:final builder):
      return _nativeAction(context, builder(context), listen);
    case SizedBox(child: null):
      return _skipAction;
    case Stack(:final children) when children.isNotEmpty:
      final action = _nativeAction(context, children.first, listen);
      if (action == null || children.length == 1) return action;
      return NativeAction(
        label: action.label,
        icon: action.icon,
        onTap: action.onTap,
        selected: true,
      );
    default:
      return null;
  }
}

List<NativeAction> arrangeHeaderActions(
  List<NativeAction> items, {
  required bool pullToRefresh,
}) {
  if (!pullToRefresh || items.length < 2) return items;
  return [
    for (final item in items)
      if (item.label != 'Refresh') item,
  ];
}

Future<void> _showActionMenu(BuildContext context, NativeAction action) async {
  final menu = action.menu;
  if (menu == null) return;
  final option = await showAppSelectSheet<int>(
    context,
    title: action.menuTitle ?? action.label,
    options: [
      for (var i = 0; i < menu.length; i++)
        AppSelectOption(
          value: i,
          label: menu[i].label,
          subtitle: menu[i].subtitle,
          showLeadingIcon: false,
        ),
    ],
    selectedValue: menu.indexWhere((option) => option.checked),
  );
  if (option != null) menu[option].onSelected();
}

String? _checkedLabel(NativeAction action) {
  final menu = action.menu;
  if (menu == null) return null;
  for (final option in menu) {
    if (option.checked) return option.label;
  }
  return null;
}

Future<void> _showMoreActions(
  BuildContext context,
  List<NativeAction> items,
) async {
  final index = await showAppSelectSheet<int>(
    context,
    title: 'More',
    options: [
      for (var i = 0; i < items.length; i++)
        AppSelectOption(
          value: i,
          label: items[i].label.isEmpty ? items[i].text ?? '' : items[i].label,
          subtitle: items[i].selected ? 'On' : _checkedLabel(items[i]),
          icon: items[i].icon ?? Icons.tune_rounded,
        ),
    ],
    choice: false,
  );
  if (index == null || !context.mounted) return;
  final action = items[index];
  if (action.menu != null) {
    await _showActionMenu(context, action);
  } else {
    action.onTap?.call();
  }
}

Widget _glassCircle(BuildContext context, Widget child) {
  if (!AppGlass.enabled) return child;
  return DecoratedBox(
    decoration: AppGlass.decorate(
      context,
      const BoxDecoration(shape: BoxShape.circle),
    ),
    child: child,
  );
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({
    required this.title,
    required this.subtitle,
    required this.icon,
    this.iconWidget,
    required this.actions,
    required this.showMenu,
    required this.showBack,
    this.onHeaderTap,
    this.subtitleColor,
    this.pullToRefresh = false,
  });

  final String title;
  final String subtitle;
  final IconData? icon;
  final Widget? iconWidget;
  final List<Widget> actions;
  final bool pullToRefresh;
  final bool showMenu;
  final bool showBack;
  final VoidCallback? onHeaderTap;
  final Color? subtitleColor;

  List<Widget> _trailing(BuildContext context) {
    final converted = nativeHeaderActions(context, actions, []);
    if (converted == null) {
      return [
        for (final action in actions)
          action is IconButton ||
                  action is AppRefreshButton ||
                  action is AppOpenInBrowserButton
              ? _glassCircle(context, action)
              : action,
      ];
    }
    final items = arrangeHeaderActions(converted, pullToRefresh: pullToRefresh);
    if (items.length <= 1) {
      return [for (final item in items) _item(context, item)];
    }
    final rest = [
      for (final item in items)
        if (item.onTap != null || item.menu != null) item,
    ];
    if (rest.length <= 2) {
      return [for (final item in rest) _item(context, item)];
    }
    return [
      if (rest.isNotEmpty)
        _glassCircle(
          context,
          IconButton(
            tooltip: 'More',
            onPressed: () => _showMoreActions(context, rest),
            icon: AppIcon(
              Icons.more_horiz_rounded,
              color: AppPalette.textPrimary(context),
            ),
          ),
        ),
    ];
  }

  Widget _item(BuildContext context, NativeAction action) {
    if (action.loading) {
      return _glassCircle(
        context,
        SizedBox.square(
          dimension: HeaderActionButton.size,
          child: Center(
            child: AppSpinner(size: 20, color: AppPalette.textPrimary(context)),
          ),
        ),
      );
    }
    final onTap = action.menu != null
        ? () => _showActionMenu(context, action)
        : action.onTap;
    final color = onTap == null
        ? AppPalette.textSecondary(context)
        : action.selected
        ? AppPalette.primary
        : AppPalette.textPrimary(context);
    final icon = action.icon;
    if (icon == null) {
      return DecoratedBox(
        decoration: AppGlass.enabled
            ? AppGlass.decorate(
                context,
                BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    HeaderActionButton.size / 2,
                  ),
                ),
              )
            : const BoxDecoration(),
        child: SizedBox(
          height: HeaderActionButton.size,
          child: TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: color,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            child: Text(
              action.text ?? action.label,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      );
    }
    return _glassCircle(
      context,
      IconButton(
        tooltip: action.label,
        onPressed: onTap,
        icon: AppIcon(icon, color: color),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final navigator = Navigator.maybeOf(context, rootNavigator: true);
    final canPop = navigator?.canPop() ?? false;
    final backScope = AppBackScope.maybeOf(context);
    final canScopeBack = backScope?.canGoBack ?? false;
    final hasBack = showBack && (canPop || canScopeBack);
    final buttonTheme = IconButtonThemeData(
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        fixedSize: const Size.square(HeaderActionButton.size),
        minimumSize: const Size.square(HeaderActionButton.size),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        iconSize: HeaderActionButton.iconSize,
        shape: const CircleBorder(),
      ),
    );
    final row = SizedBox(
      height: HeaderActionButton.size,
      child: IconButtonTheme(
        data: buttonTheme,
        child: NavigationToolbar(
          middleSpacing: 8,
          leading: hasBack
              ? _glassCircle(
                  context,
                  IconButton(
                    onPressed: () {
                      if (canScopeBack && backScope != null) {
                        backScope.onBack();
                        return;
                      }
                      if (canPop && navigator != null) {
                        navigator.maybePop();
                      }
                    },
                    icon: AppIcon(
                      Icons.chevron_left_rounded,
                      size: 28,
                      color: AppPalette.textPrimary(context),
                    ),
                  ),
                )
              : null,
          middle: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: AppPalette.textPrimary(context),
                ),
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: subtitleColor ?? AppPalette.textSecondary(context),
                  ),
                ),
            ],
          ),
          trailing: actions.isEmpty
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [..._trailing(context)],
                ),
        ),
      ),
    );
    if (onHeaderTap == null) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onHeaderTap,
      child: row,
    );
  }
}

abstract final class AppGlass {
  static bool get enabled =>
      NativeShell.enabled ||
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  static bool _dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static bool nested(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_GlassLayer>() != null;

  static bool _tinted(Color color) =>
      color.a > 0 && HSLColor.fromColor(color).saturation > 0.25;

  static Color rim(BuildContext context) =>
      AppPalette.borderFor(_dark(context));

  static Color surface(BuildContext context) =>
      AppPalette.surfaceFor(_dark(context));

  static Color overlay(BuildContext context) =>
      _dark(context) ? AppPalette.overlayDark : AppPalette.overlayLight;

  static Color fill(BuildContext context) =>
      nested(context) ? overlay(context) : surface(context);

  static Color solid(BuildContext context) => _dark(context)
      ? const Color(0xE61C1C1E)
      : AppPalette.cardLight.withValues(alpha: 0.95);

  static double sheetBottom(BuildContext context) {
    if (defaultTargetPlatform == TargetPlatform.iOS) return 18;
    return math.max(18, MediaQuery.viewPaddingOf(context).bottom - 2);
  }

  static Widget sheet(BuildContext context, Widget child) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: panel(context, child, radius: BorderRadius.circular(34)),
    );
  }

  static Widget wrap(
    BuildContext context,
    Widget child, {
    required BorderRadius radius,
  }) => enabled ? panel(context, child, radius: radius) : child;

  static Widget panel(
    BuildContext context,
    Widget child, {
    required BorderRadius radius,
  }) {
    final dark = _dark(context);
    final blur = defaultTargetPlatform != TargetPlatform.android;
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: dark
            ? (blur ? const Color(0xCF242426) : const Color(0xF8242426))
            : (blur ? const Color(0xEBFFFFFF) : const Color(0xF7FFFFFF)),
        borderRadius: radius,
        border: _GlassRim(dark: dark),
      ),
      child: _GlassLayer(child: child),
    );
    return ClipRRect(
      borderRadius: radius,
      child: blur
          ? BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: surface,
            )
          : surface,
    );
  }

  static BoxDecoration circle(BuildContext context) => decorate(
    context,
    BoxDecoration(
      shape: BoxShape.circle,
      color: enabled ? null : fill(context),
      border: Border.all(color: rim(context), width: 0.5),
    ),
  );

  static BoxDecoration decorate(
    BuildContext context,
    BoxDecoration decoration,
  ) {
    if (!enabled) return decoration;
    final dark = _dark(context);
    final base = decoration.color;
    final tinted = base != null && _tinted(base);
    final border = decoration.border;
    final side = border is Border ? border.top : null;
    final keep =
        side != null &&
        side.width > 0 &&
        side.color.a > 0.3 &&
        _tinted(side.color);
    return BoxDecoration(
      color: decoration.gradient != null || tinted ? null : fill(context),
      gradient:
          decoration.gradient ??
          (tinted
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(base, Colors.white, dark ? 0.08 : 0.3)!,
                    base,
                  ],
                )
              : null),
      borderRadius: decoration.borderRadius,
      shape: decoration.shape,
      border: keep ? border : _GlassRim(dark: dark),
      boxShadow: decoration.boxShadow,
    );
  }

  static bool faint(Color color) =>
      color.a < 0.2 && HSLColor.fromColor(color).saturation < 0.25;

  static Widget layer(Widget child) =>
      enabled ? _GlassLayer(child: child) : child;

  static BorderSide edge(BuildContext context) =>
      BorderSide(color: rim(context));
}

class _GlassLayer extends InheritedWidget {
  const _GlassLayer({required super.child});

  @override
  bool updateShouldNotify(_GlassLayer oldWidget) => false;
}

class _GlassRim extends BoxBorder {
  const _GlassRim({required this.dark});

  final bool dark;

  @override
  BorderSide get top => BorderSide.none;

  @override
  BorderSide get bottom => BorderSide.none;

  @override
  bool get isUniform => true;

  @override
  EdgeInsetsGeometry get dimensions => const EdgeInsets.all(1);

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) => other is _GlassRim && other.dark == dark;

  @override
  int get hashCode => dark.hashCode;

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    ui.TextDirection? textDirection,
    BoxShape shape = BoxShape.rectangle,
    BorderRadius? borderRadius,
  }) {
    final outer = rect.deflate(0.5);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = dark
          ? Colors.black.withValues(alpha: 0.35)
          : AppPalette.borderLight;
    final shine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = (dark ? _darkShine : _lightShine).createShader(rect);
    for (final paint in [base, shine]) {
      if (shape == BoxShape.circle) {
        canvas.drawCircle(rect.center, rect.shortestSide / 2 - 0.5, paint);
      } else if (borderRadius != null) {
        canvas.drawRRect(borderRadius.toRRect(outer), paint);
      } else {
        canvas.drawRect(outer, paint);
      }
    }
  }

  static const _darkShine = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x57FFFFFF), Color(0x0AFFFFFF), Color(0x29FFFFFF)],
    stops: [0, 0.55, 1],
  );

  static const _lightShine = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xB3FFFFFF), Color(0x1AFFFFFF), Color(0x66FFFFFF)],
    stops: [0, 0.55, 1],
  );
}

class AppGlassContainer extends StatelessWidget {
  const AppGlassContainer({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius,
    this.blurSigma = 16.0,
    this.backgroundColor,
    this.borderColor,
    this.isHighlighted = false,
    this.highlightColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadiusGeometry? borderRadius;
  final double blurSigma;
  final Color? backgroundColor;
  final Color? borderColor;
  final bool isHighlighted;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveRadius = borderRadius ?? BorderRadius.circular(20);
    final effectiveBg = backgroundColor ?? AppPalette.card(context);
    final highlight = highlightColor ?? AppPalette.primary;
    final effectiveBorderColor =
        borderColor ??
        (isHighlighted
            ? highlight.withValues(alpha: isDark ? 0.7 : 0.9)
            : AppGlass.rim(context));

    Widget content = Container(
      padding: padding,
      decoration: AppGlass.decorate(
        context,
        BoxDecoration(
          color: effectiveBg,
          borderRadius: effectiveRadius,
          border: Border.all(
            color: effectiveBorderColor,
            width: isHighlighted ? 1.6 : 1,
          ),
        ),
      ),
      child: AppGlass.layer(child),
    );

    if (blurSigma > 0 && !AppGlass.enabled) {
      content = ClipRRect(
        borderRadius: effectiveRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: content,
        ),
      );
    }

    if (margin != null) {
      content = Padding(padding: margin!, child: content);
    }

    return content;
  }
}

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.isHighlighted = false,
    this.highlightColor,
    this.backgroundColor,
    this.padding = const EdgeInsets.all(14),
    this.clip = false,
  });

  final Widget child;
  final bool isHighlighted;
  final Color? highlightColor;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final highlight = highlightColor ?? AppPalette.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseBorderColor = AppGlass.rim(context);
    final decoration = AppGlass.decorate(
      context,
      BoxDecoration(
        color: backgroundColor ?? AppPalette.card(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isHighlighted
              ? highlight.withValues(alpha: isDark ? 0.7 : 0.9)
              : baseBorderColor,
          width: isHighlighted ? 1.6 : 1,
        ),
      ),
    );
    return Container(
      padding: padding,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      decoration: decoration,
      foregroundDecoration: clip
          ? BoxDecoration(
              borderRadius: decoration.borderRadius,
              border: decoration.border,
            )
          : null,
      child: AppGlass.layer(child),
    );
  }
}

class HeaderActionButton extends StatelessWidget {
  const HeaderActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  static const double size = 44;
  static const double iconSize = 28;
  static const double inset = (size - iconSize) / 2;

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(size / 2),
        child: Container(
          width: size,
          height: size,
          decoration: AppGlass.enabled && !AppGlass.nested(context)
              ? AppGlass.decorate(
                  context,
                  const BoxDecoration(shape: BoxShape.circle),
                )
              : null,
          child: AppIcon(
            icon,
            size: iconSize,
            color: onTap == null
                ? AppPalette.textSecondary(context)
                : AppPalette.textPrimary(context),
          ),
        ),
      ),
    );
  }
}

class AppSectionTitle extends StatelessWidget {
  const AppSectionTitle({super.key, required this.title, this.color});

  final String title;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: color ?? AppPalette.textPrimary(context),
      ),
    );
  }
}

class AppSpreadRow extends StatelessWidget {
  const AppSpreadRow({super.key, required this.start, required this.end});

  final Widget start;
  final Widget end;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => FittedBox(
      fit: BoxFit.scaleDown,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: constraints.maxWidth),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [start, const Gap(12), end],
        ),
      ),
    ),
  );
}

class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.trailingColor,
    this.help,
  });

  final String title;
  final String? trailing;
  final Color? trailingColor;
  final List<(String, String)>? help;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    final help = this.help;
    if (trailing != null) {
      return AppSpreadRow(
        start: AppSectionTitle(title: title),
        end: AppSectionTitle(title: trailing, color: trailingColor),
      );
    }
    return Row(
      children: [
        Expanded(child: AppSectionTitle(title: title)),
        if (help != null)
          AppGlassIconButton(
            icon: Icons.help_outline_rounded,
            tooltip: 'Help',
            onTap: () => showAppHelp(context, title, help),
          ),
      ],
    );
  }
}

class AppLoading extends StatelessWidget {
  const AppLoading({super.key, this.itemCount = 3, this.compact});

  final int itemCount;
  final bool? compact;

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: AppSpinner(size: 28, strokeWidth: 2.6),
      ),
    );
  }
}

class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
    this.title,
    this.action,
  });

  final String message;
  final IconData icon;
  final String? title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              icon,
              size: 44,
              color: AppPalette.textSecondary(context).withValues(alpha: 0.4),
            ),
            const Gap(16),
            if (title case final title?) ...[
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppPalette.textPrimary(context),
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Gap(6),
            ],
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppPalette.textSecondary(context),
                fontSize: 13,
                height: 1.5,
              ),
            ),
            if (action case final action?) ...[const Gap(16), action],
          ],
        ),
      ),
    );
  }
}

List<Widget> pageDecorations(BuildContext context) {
  final color = AppPalette.decorColor(context);
  return [
    Positioned(
      top: 130,
      right: -130,
      child: DecorBlob(color: color, size: 240),
    ),
    Positioned.fill(
      child: Align(
        alignment: Alignment.center,
        child: DecorLogoEmblem(size: 280, color: color),
      ),
    ),
    Positioned(
      bottom: -100,
      left: -80,
      child: DecorBlob(color: color, size: 260),
    ),
  ];
}

class DecorBlob extends StatelessWidget {
  const DecorBlob({super.key, required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

class DecorLogoEmblem extends StatelessWidget {
  const DecorLogoEmblem({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size * (348.78 / 380.09),
        child: CustomPaint(
          painter: _LogoEmblemPainter(color: color),
          isComplex: true,
        ),
      ),
    );
  }
}

class _LogoEmblemPainter extends CustomPainter {
  const _LogoEmblemPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final scale = size.width / 380.09;

    canvas.save();
    canvas.scale(scale, scale);
    canvas.translate(-108.09, -247.16);

    final ringPath = Path()
      ..moveTo(298.14, 247.16)
      ..cubicTo(377.75, 247.16, 442.67, 312.09, 442.67, 391.69)
      ..arcToPoint(
        const Offset(404.83, 489.0),
        radius: const Radius.circular(143.94),
        largeArc: false,
        clockwise: true,
      )
      ..lineTo(397.68, 481.85)
      ..arcToPoint(
        const Offset(432.56, 391.68),
        radius: const Radius.circular(133.86),
        largeArc: false,
        clockwise: false,
      )
      ..cubicTo(432.56, 317.68, 372.18, 257.26, 298.14, 257.26)
      ..cubicTo(224.1, 257.26, 163.72, 317.66, 163.72, 391.7)
      ..arcToPoint(
        const Offset(198.38, 481.63),
        radius: const Radius.circular(133.86),
        largeArc: false,
        clockwise: false,
      )
      ..lineTo(191.22, 488.79)
      ..arcToPoint(
        const Offset(153.6, 391.7),
        radius: const Radius.circular(144.0),
        largeArc: false,
        clockwise: true,
      )
      ..cubicTo(153.6, 312.09, 218.53, 247.16, 298.14, 247.16)
      ..close();

    canvas.drawPath(ringPath, paint);

    void drawRibbonWave(double startY) {
      final wavePath = Path()
        ..moveTo(208.18, startY)
        ..cubicTo(
          236.27,
          startY + 5.29,
          259.45,
          startY + 23.29,
          297.74,
          startY + 44.86,
        )
        ..cubicTo(
          312.9,
          startY + 30.62,
          335.74,
          startY + 17.92,
          373.74,
          startY + 17.92,
        )
        ..lineTo(373.74, startY + 29.34)
        ..cubicTo(
          354.86,
          startY + 31.99,
          330.81,
          startY + 44.65,
          307.76,
          startY + 57.31,
        )
        ..lineTo(307.76, startY + 65.31)
        ..lineTo(307.64, startY + 65.63)
        ..lineTo(307.49, startY + 65.91)
        ..lineTo(307.29, startY + 66.2)
        ..lineTo(307.06, startY + 66.45)
        ..lineTo(306.78, startY + 66.68)
        ..lineTo(306.49, startY + 66.87)
        ..lineTo(306.17, startY + 67.03)
        ..lineTo(305.87, startY + 67.14)
        ..lineTo(292.49, startY + 67.14)
        ..lineTo(292.12, startY + 67.06)
        ..lineTo(291.78, startY + 66.95)
        ..lineTo(291.45, startY + 66.81)
        ..lineTo(291.14, startY + 66.59)
        ..lineTo(290.84, startY + 66.29)
        ..lineTo(290.62, startY + 65.97)
        ..lineTo(290.44, startY + 65.68)
        ..lineTo(290.34, startY + 65.35)
        ..lineTo(290.34, startY + 57.74)
        ..cubicTo(
          273.28,
          startY + 42.12,
          254.72,
          startY + 32.14,
          208.18,
          startY + 17.0,
        )
        ..close();

      canvas.drawPath(wavePath, paint);
    }

    drawRibbonWave(430.1);
    drawRibbonWave(462.64);
    drawRibbonWave(494.32);

    canvas.save();
    canvas.translate(298.14, 368.0);
    canvas.scale(14.0, 14.0);
    canvas.translate(-10.6865, -34.515);

    final infinityPath = Path();
    infinityPath.moveTo(8.903, 35.4);
    infinityPath.relativeLineTo(2.655, -2.79);
    infinityPath.relativeCubicTo(0.453, -0.475, 1.13, -0.723, 1.845, -0.723);
    infinityPath.relativeCubicTo(1.48, 0, 2.68, 1.177, 2.68, 2.629);
    infinityPath.relativeCubicTo(0, 1.45, -1.2, 2.628, -2.68, 2.628);
    infinityPath.relativeArcToPoint(
      const Offset(-1.87, -0.746),
      radius: const Radius.circular(2.7),
    );

    infinityPath.moveTo(12.470, 33.632);
    infinityPath.relativeLineTo(-2.654, 2.789);
    infinityPath.relativeCubicTo(-0.453, 0.476, -1.13, 0.723, -1.846, 0.723);
    infinityPath.relativeCubicTo(-1.48, 0, -2.68, -1.177, -2.68, -2.628);
    infinityPath.relativeCubicTo(0, -1.451, 1.2, -2.629, 2.68, -2.629);
    infinityPath.relativeArcToPoint(
      const Offset(1.87, 0.746),
      radius: const Radius.circular(2.7),
    );

    final infinityStrokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(infinityPath, infinityStrokePaint);
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LogoEmblemPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

class AppBackScope extends InheritedWidget {
  const AppBackScope({
    super.key,
    required this.canGoBack,
    required this.onBack,
    required super.child,
  });

  final bool canGoBack;
  final VoidCallback onBack;

  static AppBackScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppBackScope>();
  }

  @override
  bool updateShouldNotify(AppBackScope oldWidget) {
    return canGoBack != oldWidget.canGoBack;
  }
}

class SimpleProgressBar extends StatelessWidget {
  const SimpleProgressBar({
    super.key,
    required this.value,
    required this.color,
    this.height = 8,
    this.backgroundAlpha = 0.12,
  });

  final double value;
  final Color color;
  final double height;
  final double backgroundAlpha;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: value,
        minHeight: height,
        backgroundColor: color.withValues(alpha: backgroundAlpha),
        valueColor: AlwaysStoppedAnimation<Color>(color),
      ),
    );
  }
}

class SectionBadge extends StatelessWidget {
  const SectionBadge({
    super.key,
    required this.label,
    required this.color,
    this.size = 40,
    this.fontSize = 14,
    this.fontWeight = FontWeight.w700,
    this.backgroundAlpha = 0.12,
    this.borderRadius = 12,
    this.formatLabel = true,
  });

  final String label;
  final Color color;
  final double size;
  final double fontSize;
  final FontWeight fontWeight;
  final double backgroundAlpha;
  final double borderRadius;
  final bool formatLabel;

  @override
  Widget build(BuildContext context) {
    final displayLabel = formatLabel ? formatSectionBadge(label) : label;
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: Colors.transparent),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          displayLabel,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontWeight: fontWeight,
          ),
        ),
      ),
    );
  }
}

class AppTodayScheduleStatus {
  const AppTodayScheduleStatus({
    required this.badge,
    required this.title,
    required this.subtitle,
  });

  const AppTodayScheduleStatus.noClasses()
    : badge = '--',
      title = 'No Classes Today',
      subtitle = 'Enjoy your day off.';

  factory AppTodayScheduleStatus.resolve({
    required HolidayStatus holidayStatus,
    DateTime? on,
    String? overrideTitle,
    String? overrideSubtitle,
    String fallbackTitle = 'No Classes Today',
    String fallbackSubtitle = 'Enjoy your day off.',
  }) {
    if (overrideTitle != null || overrideSubtitle != null) {
      return AppTodayScheduleStatus(
        badge: '--',
        title: overrideTitle ?? fallbackTitle,
        subtitle: overrideSubtitle ?? fallbackSubtitle,
      );
    }
    final day = on ?? DateTime.now();
    if (holidayStatus.isHolidayOn(day)) {
      final name = holidayStatus.holidayNameOn(day);
      final display = (name != null && name.isNotEmpty)
          ? name
          : (holidayStatus.displayNames.isNotEmpty
                ? holidayStatus.displayNames
                : null);
      return AppTodayScheduleStatus(
        badge: 'OFF',
        title: 'University Holiday',
        subtitle:
            (display != null && display.toLowerCase() != 'university holiday')
            ? display
            : fallbackSubtitle,
      );
    }
    return AppTodayScheduleStatus(
      badge: '--',
      title: fallbackTitle,
      subtitle: fallbackSubtitle,
    );
  }

  final String badge;
  final String title;
  final String subtitle;
}

class AppScheduleTile extends StatelessWidget {
  const AppScheduleTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.color,
    this.trailing,
    this.trailingSub,
    this.isHighlighted = false,
  });

  final String title;
  final String subtitle;
  final String badge;
  final Color color;
  final String? trailing;
  final String? trailingSub;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    final textPrimary = AppPalette.textPrimary(context);
    return AppCard(
      isHighlighted: isHighlighted,
      highlightColor: AppPalette.primary,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final rightColumnWidth = (constraints.maxWidth * 0.30).clamp(
            96.0,
            128.0,
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SectionBadge(label: badge, color: color, formatLabel: false),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                    const Gap(2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w400,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null && trailing!.trim().isNotEmpty) ...[
                const Gap(12),
                SizedBox(
                  width: rightColumnWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        trailing!,
                        textAlign: TextAlign.right,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                      if (trailingSub != null &&
                          trailingSub!.trim().isNotEmpty) ...[
                        const Gap(2),
                        Text(
                          trailingSub!,
                          textAlign: TextAlign.right,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class AppDividerAction {
  const AppDividerAction({
    required this.label,
    required this.onPressed,
    this.pointsUp = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool pointsUp;
}

class AppDividerActions extends StatelessWidget {
  const AppDividerActions({
    super.key,
    required this.actions,
    this.showLines = true,
  });

  final List<AppDividerAction> actions;
  final bool showLines;

  @override
  Widget build(BuildContext context) {
    final lineColor = AppPalette.textSecondary(context).withValues(alpha: 0.22);
    Widget line() => Expanded(child: Container(height: 1, color: lineColor));
    final pills = <Widget>[
      for (var i = 0; i < actions.length; i++) ...[
        if (i > 0) const Gap(8),
        _DividerPill(action: actions[i], borderColor: lineColor),
      ],
    ];
    if (!showLines) {
      return Row(mainAxisAlignment: MainAxisAlignment.center, children: pills);
    }
    return Row(
      children: [line(), const Gap(10), ...pills, const Gap(10), line()],
    );
  }
}

class _DividerPill extends StatelessWidget {
  const _DividerPill({required this.action, required this.borderColor});

  final AppDividerAction action;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final glass = AppGlass.enabled;
    return Material(
      color: glass
          ? AppGlass.solid(context)
          : Color.alphaBlend(
              AppPalette.textSecondary(context).withValues(alpha: 0.07),
              AppPalette.card(context),
            ),
      elevation: 0,
      shape: StadiumBorder(
        side: BorderSide(color: glass ? AppGlass.rim(context) : borderColor),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: action.onPressed,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                action.label,
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Gap(4),
              AnimatedRotation(
                turns: action.pointsUp ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: AppIcon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AppGlassIcon extends StatelessWidget {
  const AppGlassIcon({
    super.key,
    this.icon,
    this.child,
    this.color = AppPalette.primary,
    this.size = 40,
    this.iconSize,
  });

  final IconData? icon;
  final Widget? child;
  final Color? color;
  final double size;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final content = SizedBox.square(
      dimension: size,
      child: Center(
        child:
            child ?? AppIcon(icon, size: iconSize ?? size * 0.48, color: color),
      ),
    );
    if (AppGlass.nested(context)) return content;
    return DecoratedBox(decoration: AppGlass.circle(context), child: content);
  }
}

class AppGlassIconButton extends StatelessWidget {
  const AppGlassIconButton({
    super.key,
    this.icon,
    this.child,
    required this.tooltip,
    required this.onTap,
    this.color = AppPalette.primary,
    this.size = 34,
    this.iconSize,
  });

  final IconData? icon;
  final Widget? child;
  final String tooltip;
  final VoidCallback? onTap;
  final Color? color;
  final double size;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final tint = color;
    final content = child;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: AppGlassIcon(
              icon: icon,
              color: enabled || tint == null
                  ? tint
                  : tint.withValues(alpha: tint.a * 0.45),
              size: size,
              iconSize: iconSize ?? (size * 0.53).roundToDouble(),
              child: enabled || content == null
                  ? content
                  : Opacity(opacity: 0.45, child: content),
            ),
          ),
        ),
      ),
    );
  }
}

class QuickAccessCard extends StatelessWidget {
  const QuickAccessCard({
    super.key,
    this.width,
    required this.icon,
    this.iconWidget,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
    this.isLoading = false,
  });

  final double? width;
  final IconData icon;
  final Widget? iconWidget;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    final textPrimary = AppPalette.textPrimary(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AppGlassIcon(
              size: 46,
              child: isLoading
                  ? AppSpinner(size: 20, color: color, strokeWidth: 2.2)
                  : (iconWidget ?? AppIcon(icon, color: color, size: 22)),
            ),
            const Gap(6),
            _scaledLine(
              title,
              TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: textPrimary,
              ),
            ),
            const Gap(2),
            _scaledLine(
              subtitle,
              TextStyle(fontSize: 11, color: textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});

  final Widget child;

  static ShimmerState? of(BuildContext context) {
    return context.findAncestorStateOfType<ShimmerState>();
  }

  @override
  State<Shimmer> createState() => ShimmerState();
}

class ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  Listenable get animation => _controller;
  double get value => _controller.value;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

class ShimmerContainer extends StatelessWidget {
  const ShimmerContainer({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius,
  });

  final double width;
  final double height;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final shimmer = Shimmer.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark
        ? const Color(0xFF2C2C2C)
        : const Color(0xFFE0E0E0);
    final highlightColor = isDark
        ? const Color(0xFF3D3D3D)
        : const Color(0xFFF5F5F5);

    if (shimmer == null) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: borderRadius ?? BorderRadius.circular(8),
        ),
      );
    }

    if (kIsWeb) {
      return AnimatedBuilder(
        animation: shimmer.animation,
        builder: (context, child) {
          final opacity = 0.35 + (shimmer.value - 0.5).abs() * 0.4;
          return Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: baseColor.withValues(alpha: opacity),
              borderRadius: borderRadius ?? BorderRadius.circular(8),
            ),
          );
        },
      );
    }

    return AnimatedBuilder(
      animation: shimmer.animation,
      builder: (context, child) {
        return Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: borderRadius ?? BorderRadius.circular(8),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [baseColor, highlightColor, baseColor],
              stops: const [0.3, 0.5, 0.7],
              transform: _SlidingGradientTransform(slidePercent: shimmer.value),
            ),
          ),
        );
      },
    );
  }
}

class _SlidingGradientTransform extends GradientTransform {
  const _SlidingGradientTransform({required this.slidePercent});

  final double slidePercent;

  @override
  Matrix4? transform(Rect bounds, {ui.TextDirection? textDirection}) {
    return Matrix4.translationValues(
      bounds.width * (slidePercent - 0.5) * 2,
      0.0,
      0.0,
    );
  }
}

Widget _scaledLine(String text, TextStyle style) {
  return SizedBox(
    width: double.infinity,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 1,
        softWrap: false,
        style: style,
      ),
    ),
  );
}

class AppActivityLog extends StatefulWidget {
  const AppActivityLog({super.key, required this.logs});

  final List<String> logs;

  @override
  State<AppActivityLog> createState() => _AppActivityLogState();
}

class _AppActivityLogState extends State<AppActivityLog> {
  static const int _initial = 3;
  int _visibleCount = _initial;

  @override
  Widget build(BuildContext context) {
    final logs = widget.logs;
    if (logs.isEmpty) return const SizedBox.shrink();
    final textSecondary = AppPalette.textSecondary(context);
    final visible = logs.take(_visibleCount).toList();
    final expanded = _visibleCount > _initial;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Activity Log',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: textSecondary,
          ),
        ),
        const Gap(6),
        SizedBox(
          width: double.infinity,
          child: AppCard(
            backgroundColor: AppPalette.card(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final log in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      log,
                      style: TextStyle(fontSize: 12, color: textSecondary),
                      maxLines: expanded ? null : 2,
                      overflow: expanded
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
        ),
        buildStepButtons(
          shown: visible.length,
          total: logs.length,
          initial: _initial,
          padding: const EdgeInsets.only(top: 8),
          onChanged: (count) => setState(() => _visibleCount = count),
        ),
      ],
    );
  }
}
