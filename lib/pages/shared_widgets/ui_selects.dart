part of 'package:preconnect/pages/ui_kit.dart';

class AppSelectChip extends StatelessWidget {
  const AppSelectChip({
    super.key,
    this.label,
    this.icon,
    this.selected = false,
    this.onTap,
    this.showArrow = true,
    this.compact = false,
    this.borderRadius = 18,
    this.showBorder = true,
    this.tooltip,
  });

  final String? label;
  final String? tooltip;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  final bool showArrow;
  final bool compact;
  final double borderRadius;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    final primaryColor = selected ? AppPalette.primary : textSecondary;
    final backgroundColor = Colors.transparent;
    final borderColor = selected
        ? AppPalette.primary.withValues(alpha: compact ? 0.45 : 0.70)
        : textSecondary.withValues(alpha: 0.26);
    final horizontalPadding = compact ? 11.0 : 14.0;
    final verticalPadding = compact ? 8.0 : 9.0;
    final resolvedRadius = compact ? 14.0 : borderRadius;
    final labelStyle = TextStyle(
      color: AppPalette.textPrimary(context),
      fontSize: compact ? 12 : 13,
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
      borderRadius: BorderRadius.circular(resolvedRadius),
      child: Container(
        margin: compact ? null : const EdgeInsets.only(left: 8),
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: verticalPadding,
        ),
        decoration: AppGlass.enabled
            ? BoxDecoration(
                color: AppGlass.fill(context),
                borderRadius: BorderRadius.circular(resolvedRadius),
                border: selected
                    ? Border.all(color: borderColor)
                    : Border.fromBorderSide(AppGlass.edge(context)),
              )
            : BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(resolvedRadius),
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
                  size: label == null
                      ? (compact ? 22 : 24)
                      : (compact ? 15 : 16),
                  color: primaryColor,
                ),
                if (label != null || showArrow) const Gap(6),
              ],
              if (label != null) Text(label!, style: labelStyle),
              if (showArrow) ...[
                if (label != null) Gap(compact ? 4 : 6),
                AppIcon(
                  Icons.expand_more_rounded,
                  size: compact ? 16 : 18,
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

class AppSegments<T> extends StatelessWidget {
  const AppSegments({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;

  static const double _height = 40;

  @override
  Widget build(BuildContext context) {
    final count = options.length;
    final index = options.indexWhere((option) => option.$1 == selected);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(_height / 2);
    return LayoutBuilder(
      builder: (context, constraints) {
        void pick(Offset position) {
          final slot = (position.dx / constraints.maxWidth * count)
              .floor()
              .clamp(0, count - 1);
          if (slot != index) onSelected(options[slot].$1);
        }

        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.25,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => pick(details.localPosition),
            onHorizontalDragEnd: (details) => pick(details.localPosition),
            child: Container(
              height: _height,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: AppGlass.overlay(context),
                borderRadius: radius,
              ),
              child: Stack(
                children: [
                  if (index >= 0)
                    AnimatedAlign(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment(
                        count == 1 ? 0 : index / (count - 1) * 2 - 1,
                        0,
                      ),
                      child: FractionallySizedBox(
                        widthFactor: 1 / count,
                        heightFactor: 1,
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
                    ),
                  Row(
                    children: [
                      for (final (value, label) in options)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: value == selected,
                            onTap: () => onSelected(value),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: value == selected
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: AppPalette.textPrimary(context),
                                    ),
                                  ),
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
        );
      },
    );
  }
}

class AppChipRow extends StatelessWidget {
  const AppChipRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return _ChipFlow(
      children: [
        for (final child in children) SizedBox(height: 40, child: child),
      ],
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
  static const double _height = 40;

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
    this.compact = false,
    this.borderRadius = 18,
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
  final bool compact;
  final double borderRadius;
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
        compact: compact,
        borderRadius: borderRadius,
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
  static const String _cachedUnreadCountKey = 'notifications_unread_count_v1';

  @override
  void initState() {
    super.initState();
    _cachedCount = AppStorage.instance.getIntSync(_cachedUnreadCountKey);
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
      final count = await AppStorage.instance.getInt(_cachedUnreadCountKey);
      if (!mounted) return;
      setState(() {
        _cachedCount = count;
      });
    } catch (_) {}
  }

  Future<void> _persistCount(int count) async {
    try {
      await AppStorage.instance.setInt(_cachedUnreadCountKey, count);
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
    this.onClear,
    this.autofocus = false,
    this.borderRadius = 12,
    this.contentPadding,
    this.keySuffix,
  });

  final TextEditingController controller;
  final String hintText;
  final String query;
  final VoidCallback? onClear;
  final bool autofocus;
  final double borderRadius;
  final EdgeInsetsGeometry? contentPadding;
  final String? keySuffix;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hintColor = scheme.onSurface.withValues(alpha: 0.64);
    final textColor = scheme.onSurface;
    final borderColor = scheme.onSurface.withValues(alpha: 0.24);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      style: TextStyle(color: textColor),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: TextStyle(color: hintColor),
        prefixIcon: AppIcon(Icons.search, color: hintColor),
        suffixIcon: query.trim().isEmpty
            ? null
            : IconButton(
                onPressed: onClear ?? controller.clear,
                icon: AppIcon(Icons.close, color: hintColor),
              ),
        isDense: true,
        contentPadding: contentPadding,
        filled: AppGlass.enabled ? true : null,
        fillColor: AppGlass.enabled ? AppGlass.fill(context) : null,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadius),
          borderSide: AppGlass.enabled
              ? AppGlass.edge(context)
              : BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadius),
          borderSide: BorderSide(color: scheme.primary),
        ),
      ),
    );
  }
}
