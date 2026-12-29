part of 'package:preconnect/pages/ui_kit.dart';

class AppSelectChip extends StatelessWidget {
  const AppSelectChip({
    super.key,
    this.label,
    this.icon,
    this.selected = false,
    this.onTap,
    this.showArrow = true,
    this.showBorder = true,
    this.tooltip,
  });

  final String? label;
  final String? tooltip;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  final bool showArrow;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    final primaryColor = selected ? AppPalette.primary : textSecondary;
    final backgroundColor = Colors.transparent;
    final borderColor = selected
        ? AppPalette.primary.withValues(alpha: 0.7)
        : textSecondary.withValues(alpha: 0.26);
    final labelStyle = TextStyle(
      color: AppPalette.textPrimary(context),
      fontSize: 13,
      fontWeight: FontWeight.w700,
    );

    final chipIcon = icon;
    if (chipIcon != null && label == null && !showArrow && !showBorder) {
      return Tooltip(
        message: tooltip ?? '',
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HeaderActionButton.size / 2),
          child: SizedBox.square(
            dimension: HeaderActionButton.size,
            child: AppIcon(
              chipIcon,
              size: HeaderActionButton.iconSize,
              color: primaryColor,
            ),
          ),
        ),
      );
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(kControlRadius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: AppGlass.enabled
            ? BoxDecoration(
                color: AppGlass.fill(context),
                borderRadius: BorderRadius.circular(kControlRadius),
                border: selected
                    ? Border.all(color: borderColor)
                    : Border.fromBorderSide(AppGlass.edge(context)),
              )
            : BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(kControlRadius),
                border: showBorder ? Border.all(color: borderColor) : null,
              ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                AppIcon(
                  icon,
                  size: label == null ? 22 : 16,
                  color: primaryColor,
                ),
                if (label != null || showArrow) const Gap(6),
              ],
              if (label != null) Text(label!, style: labelStyle),
              if (showArrow) ...[
                if (label != null) const Gap(4),
                AppIcon(
                  Icons.expand_more_rounded,
                  size: 16,
                  color: primaryColor,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class AppSegments<T> extends StatefulWidget {
  const AppSegments({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  State<AppSegments<T>> createState() => _AppSegmentsState<T>();
}

class _AppSegmentsState<T> extends State<AppSegments<T>> {
  static const double _height = 44;
  static const double _inset = 3;
  static const Duration _slide = Duration(milliseconds: 220);

  final _scroll = ScrollController();
  List<double> _widths = const [];

  int get _index =>
      widget.options.indexWhere((option) => option.$1 == widget.selected);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  @override
  void didUpdateWidget(AppSegments<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double _left(int index) =>
      _widths.take(index).fold(0, (sum, width) => sum + width);

  void _reveal() {
    final index = _index;
    if (!mounted || index < 0 || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.maxScrollExtent <= 0) return;
    final target =
        _left(index) + (_widths[index] - position.viewportDimension) / 2;
    _scroll.animateTo(
      target.clamp(0, position.maxScrollExtent),
      duration: _slide,
      curve: Curves.easeOutCubic,
    );
  }

  void _pick(Offset position) {
    var slot = 0;
    while (slot < _widths.length - 1 && position.dx >= _left(slot + 1)) {
      slot++;
    }
    if (slot != _index) widget.onSelected(widget.options[slot].$1);
  }

  TextStyle _style(BuildContext context, {required bool selected}) => TextStyle(
    fontSize: 13,
    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
    color: AppPalette.textPrimary(context),
  );

  List<double> _slotWidths(BuildContext context, double available) {
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(_style(context, selected: true));
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    final labels = <double>[];
    for (final (_, label) in widget.options) {
      painter
        ..text = TextSpan(text: label, style: style)
        ..layout();
      labels.add(painter.width.ceilToDouble());
    }
    painter.dispose();
    final equal = available / labels.length;
    if (labels.every((width) => width + 12 <= equal)) {
      return List.filled(labels.length, equal);
    }
    final needed = labels.fold<double>(0, (sum, width) => sum + width + 24);
    var padding = 24.0;
    if (needed <= available) {
      padding += (available - needed) / labels.length;
    } else {
      while (padding < 48 && !_cutsLabel(labels, padding, available)) {
        padding++;
      }
    }
    return [for (final width in labels) width + padding];
  }

  static bool _cutsLabel(List<double> labels, double padding, double end) {
    var left = padding / 2;
    for (final width in labels) {
      if (left + width > end) return end - left >= 12 && end - left < width - 6;
      left += width + padding;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final index = _index;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(_height / 2);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxWidth - _inset * 2;
          _widths = _slotWidths(context, available);
          final total = _left(_widths.length);
          final scrolls = total > available + 0.5;
          return Container(
            height: _height,
            padding: const EdgeInsets.all(_inset),
            clipBehavior: scrolls ? Clip.antiAlias : Clip.none,
            decoration: BoxDecoration(
              color: AppGlass.overlay(context),
              borderRadius: radius,
            ),
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              physics: scrolls ? null : const NeverScrollableScrollPhysics(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) => _pick(details.localPosition),
                onHorizontalDragEnd: scrolls
                    ? null
                    : (details) => _pick(details.localPosition),
                child: SizedBox(
                  width: total,
                  child: Stack(
                    children: [
                      if (index >= 0)
                        AnimatedPositioned(
                          duration: _slide,
                          curve: Curves.easeOutCubic,
                          top: 0,
                          bottom: 0,
                          left: _left(index),
                          width: _widths[index],
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: dark
                                  ? const Color(0xFF636366)
                                  : Colors.white,
                              borderRadius: radius,
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x1F000000),
                                  blurRadius: 8,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Row(
                        children: [
                          for (final (slot, (value, label))
                              in widget.options.indexed)
                            SizedBox(
                              width: _widths[slot],
                              child: Semantics(
                                button: true,
                                selected: slot == index,
                                onTap: () => widget.onSelected(value),
                                child: Center(
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: _style(
                                      context,
                                      selected: slot == index,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class AppChipRow extends StatelessWidget {
  const AppChipRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return _ChipFlow(
      children: [for (final child in children) AppControl(child: child)],
    );
  }
}

class _ChipFlow extends MultiChildRenderObjectWidget {
  const _ChipFlow({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderChipFlow();
}

class _ChipFlowData extends ContainerBoxParentData<RenderBox> {}

class _RenderChipFlow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ChipFlowData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ChipFlowData> {
  static const double _gap = 8;
  static const double _height = 44;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ChipFlowData) child.parentData = _ChipFlowData();
  }

  List<List<(RenderBox, double)>> _rows(double maxWidth) {
    final rows = <List<(RenderBox, double)>>[];
    var row = <(RenderBox, double)>[];
    var used = 0.0;
    for (final child in getChildrenAsList()) {
      final natural = math.min(child.getMaxIntrinsicWidth(_height), maxWidth);
      final next = row.isEmpty ? natural : used + _gap + natural;
      if (row.isNotEmpty && next > maxWidth) {
        rows.add(row);
        row = [(child, natural)];
        used = natural;
      } else {
        row.add((child, natural));
        used = next;
      }
    }
    if (row.isNotEmpty) rows.add(row);
    return rows;
  }

  List<double> _widths(List<(RenderBox, double)> row, double maxWidth) {
    final free = maxWidth - _gap * (row.length - 1);
    final equal = free / row.length;
    if (row.every((item) => item.$2 <= equal)) {
      return List.filled(row.length, equal);
    }
    final natural = row.fold(0.0, (sum, item) => sum + item.$2);
    final extra = math.max(0.0, free - natural) / row.length;
    return [for (final item in row) item.$2 + extra];
  }

  double _heightFor(int rows) =>
      rows == 0 ? 0 : rows * _height + (rows - 1) * _gap;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final width = constraints.maxWidth;
    return constraints.constrain(Size(width, _heightFor(_rows(width).length)));
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final rows = _rows(width);
    var y = 0.0;
    for (final row in rows) {
      final widths = _widths(row, width);
      var x = 0.0;
      for (var i = 0; i < row.length; i++) {
        final child = row[i].$1;
        child.layout(BoxConstraints.tight(Size(widths[i], _height)));
        (child.parentData! as _ChipFlowData).offset = Offset(x, y);
        x += widths[i] + _gap;
      }
      y += _height + _gap;
    }
    size = constraints.constrain(Size(width, _heightFor(rows.length)));
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) {
    final children = getChildrenAsList();
    if (children.isEmpty) return 0;
    return children.fold(
          0.0,
          (sum, child) => sum + child.getMaxIntrinsicWidth(_height),
        ) +
        _gap * (children.length - 1);
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _heightFor(_rows(width).length);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

class AppSelectDropdownChip<T> extends StatelessWidget {
  const AppSelectDropdownChip({
    super.key,
    required this.label,
    required this.options,
    required this.selectedValue,
    required this.onSelected,
    this.title,
    this.subtitle,
    this.icon,
    this.selected = false,
    this.showArrow = true,
    this.showBorder = true,
  });

  final String label;
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final List<AppSelectOption<T>> options;
  final T? selectedValue;
  final ValueChanged<T> onSelected;
  final bool selected;
  final bool showArrow;
  final bool showBorder;

  NativeAction get nativeAction => NativeAction(
    label: title ?? label,
    text: label,
    icon: icon,
    selected: selected,
    menuTitle: title,
    menu: [
      for (final option in options)
        NativeMenuOption(
          label: option.label,
          subtitle: option.subtitle,
          checked: option.value == selectedValue,
          onSelected: () => onSelected(option.value),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (chipContext) => AppSelectChip(
        label: label,
        icon: icon,
        selected: selected,
        showArrow: showArrow,
        showBorder: showBorder,
        onTap: () async {
          final value = await showAppSelectDropdown<T>(
            chipContext,
            title: title,
            subtitle: subtitle,
            options: options,
            selectedValue: selectedValue,
          );
          if (value == null) return;
          onSelected(value);
        },
      ),
    );
  }
}

class AppNotificationsIconButton extends StatefulWidget {
  const AppNotificationsIconButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<AppNotificationsIconButton> createState() =>
      _AppNotificationsIconButtonState();
}

class _AppNotificationsIconButtonState extends State<AppNotificationsIconButton>
    with RefreshBusState {
  late Future<int> _future;
  int? _cachedCount;

  @override
  void initState() {
    super.initState();
    _cachedCount = AppStorage.instance.getIntSync(
      NotificationService.unreadCountKey,
    );
    unawaited(_loadCachedCount());
    _future = NotificationService().getTotalUnreadCount();
    unawaited(_future.then(_persistCount));
    bindRefreshBus(_onRefreshSignal);
  }

  @override
  void dispose() {
    unbindRefreshBus(_onRefreshSignal);
    super.dispose();
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    if (!isRefreshingFrom('notifications') &&
        !isRefreshingFrom('cache_cleared')) {
      return;
    }
    setState(() {
      _future = NotificationService().getTotalUnreadCount(forceRefresh: true);
    });
    unawaited(_future.then(_persistCount));
  }

  Future<void> _loadCachedCount() async {
    try {
      final count = await AppStorage.instance.getInt(
        NotificationService.unreadCountKey,
      );
      if (!mounted) return;
      setState(() {
        _cachedCount = count;
      });
    } catch (_) {}
  }

  Future<void> _persistCount(int count) async {
    try {
      await AppStorage.instance.setInt(
        NotificationService.unreadCountKey,
        count,
      );
      if (!mounted) return;
      setState(() {
        _cachedCount = count;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<int>(
      future: _future,
      builder: (context, snapshot) {
        final newCount = snapshot.data ?? _cachedCount ?? 0;
        final bellIcon = newCount > 0
            ? Icons.notifications
            : Icons.notifications_outlined;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            HeaderActionButton(
              icon: bellIcon,
              tooltip: 'Notifications',
              onTap: widget.onTap,
            ),
            if (newCount > 0)
              Positioned(
                left:
                    HeaderActionButton.inset +
                    HeaderActionButton.iconSize * 0.58,
                top: HeaderActionButton.inset - 5,
                child: UnreadCountPill(count: newCount),
              ),
          ],
        );
      },
    );
  }
}

String unreadBadgeLabel(int count) => count > 9 ? '9+' : '$count';

class UnreadCountPill extends StatelessWidget {
  const UnreadCountPill({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 16,
      constraints: const BoxConstraints(minWidth: 16),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppPalette.danger,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        unreadBadgeLabel(count),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    this.hintText = 'Search',
    this.query = '',
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hintText;
  final String query;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final secondary = AppPalette.textSecondary(context);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      textInputAction: TextInputAction.search,
      decoration: appInputDecoration(
        context,
        hintText: hintText,
        prefixIcon: AppIcon(Icons.search, color: secondary),
        suffixIcon: query.trim().isEmpty
            ? null
            : IconButton(
                onPressed: controller.clear,
                icon: AppIcon(Icons.close, color: secondary),
              ),
      ),
    );
  }
}
