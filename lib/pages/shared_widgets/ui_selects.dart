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
                color: AppGlass.field(context),
                borderRadius: BorderRadius.circular(resolvedRadius),
                border: selected ? Border.all(color: borderColor) : null,
              )
            : BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(resolvedRadius),
                border: showBorder ? Border.all(color: borderColor) : null,
              ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              AppIcon(
                icon,
                size: label == null ? (compact ? 22 : 24) : (compact ? 15 : 16),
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
    );
  }
}

class AppChipRow extends StatelessWidget {
  const AppChipRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Gap(8),
          Expanded(child: SizedBox(height: 40, child: children[i])),
        ],
      ],
    );
  }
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
        fillColor: AppGlass.enabled ? AppGlass.field(context) : null,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(borderRadius),
          borderSide: AppGlass.enabled
              ? BorderSide.none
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
