part of 'package:preconnect/pages/ui_kit.dart';

Future<void> showAppHelp(
  BuildContext context,
  String title,
  List<(String, String)> steps, {
  double initialChildSize = 0.6,
  bool compact = false,
}) => showAppBottomSheet<void>(
  context,
  title: title,
  initialChildSize: initialChildSize,
  builder: (sheetContext, _, _) => SheetListView(
    children: instructionSteps(sheetContext, steps, compact: compact),
  ),
);

Future<T?> showAppBottomSheet<T>(
  BuildContext context, {
  required String title,
  ValueListenable<String>? liveTitle,
  String? subtitle,
  List<Widget> actions = const <Widget>[],
  double initialChildSize = 0.80,
  bool draggable = true,
  bool isScrollControlled = true,
  bool fitContent = false,
  bool dismissible = true,
  required Widget Function(
    BuildContext sheetContext,
    Color textPrimary,
    Color textSecondary,
  )
  builder,
}) {
  return showAppCustomBottomSheet<T>(
    context: context,
    useSafeArea: true,
    backgroundColor: AppPalette.card(context),
    clipBehavior: Clip.antiAlias,
    initialChildSize: initialChildSize,
    draggable: draggable,
    isScrollControlled: isScrollControlled,
    dismissible: dismissible,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    minChildSize: 0.20,
    maxChildSize: 0.98,
    builder: (sheetContext) {
      final textPrimary = AppPalette.textPrimary(sheetContext);
      final textSecondary = AppPalette.textSecondary(sheetContext);
      return SafeArea(
        top: false,
        bottom: !AppGlass.enabled,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            6,
            18,
            AppGlass.enabled ? AppGlass.sheetBottom(sheetContext) : 10,
          ),
          child: ClipRect(
            child: Column(
              mainAxisSize: isScrollControlled && !fitContent
                  ? MainAxisSize.max
                  : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSheetHeader(
                  title: title,
                  liveTitle: liveTitle,
                  subtitle: subtitle,
                  actions: actions,
                  showHandle: dismissible || (draggable && isScrollControlled),
                ),
                if (isScrollControlled && !fitContent)
                  Expanded(
                    child: builder(sheetContext, textPrimary, textSecondary),
                  )
                else
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      child: builder(sheetContext, textPrimary, textSecondary),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Future<T?> showAppCustomBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  ShapeBorder? shape,
  Clip? clipBehavior,
  bool isScrollControlled = true,
  bool useSafeArea = false,
  bool useRootNavigator = false,
  bool draggable = true,
  double initialChildSize = 0.80,
  double minChildSize = 0.12,
  double maxChildSize = 0.96,
  bool closeOnMinExtent = true,
  bool dismissible = true,
}) {
  final glass = AppGlass.enabled;
  Widget wrap(BuildContext innerContext) => glass
      ? AppGlass.sheet(innerContext, Builder(builder: builder))
      : builder(innerContext);
  final media = MediaQuery.of(context);
  return showModalBottomSheet<T>(
    context: context,
    constraints: NativeShell.enabled
        ? BoxConstraints(
            maxHeight:
                media.size.height -
                media.viewPadding.top -
                NativeShell.barHeight.value -
                6,
          )
        : null,
    backgroundColor: glass ? Colors.transparent : backgroundColor,
    elevation: glass ? 0 : null,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    useRootNavigator: useRootNavigator,
    isDismissible: dismissible,
    enableDrag: dismissible && (!draggable || !isScrollControlled),
    clipBehavior: glass ? Clip.none : clipBehavior ?? Clip.antiAlias,
    shape: glass
        ? const RoundedRectangleBorder()
        : shape ??
              const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
    builder: (sheetContext) {
      final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
      final overlayStyle = SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor:
            backgroundColor ?? AppPalette.card(sheetContext),
        systemNavigationBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark,
      );

      late final Widget sheetBody;
      if (!draggable || !isScrollControlled) {
        sheetBody = Builder(builder: wrap);
      } else {
        final bottomInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
        final screenHeight = MediaQuery.sizeOf(sheetContext).height;
        const minVisibleSheetHeight = 112.0;
        final platformMinSize = (minVisibleSheetHeight / screenHeight).clamp(
          0.14,
          0.40,
        );
        sheetBody = AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Builder(
            builder: (_) {
              final maxSize = maxChildSize.clamp(0.40, 0.99);
              final minSize = math
                  .max(minChildSize, platformMinSize)
                  .clamp(0.10, maxSize);
              final initialSize = initialChildSize.clamp(minSize, maxSize);
              return _DraggableSheetHost(
                initialSize: initialSize,
                minSize: dismissible ? minSize : initialSize,
                maxSize: maxSize,
                closeOnMinExtent: closeOnMinExtent && dismissible,
                dismissible: dismissible,
                builder: wrap,
              );
            },
          ),
        );
      }

      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: PopScope(canPop: dismissible, child: sheetBody),
      );
    },
  );
}

ScrollController? bottomSheetScrollController(BuildContext context) {
  final scoped = _BottomSheetControllerScope.maybeOf(context);
  return scoped ?? PrimaryScrollController.maybeOf(context);
}

class SheetListView extends StatelessWidget {
  const SheetListView({super.key, required this.children, this.bottom = 24});

  final List<Widget> children;
  final double bottom;

  @override
  Widget build(BuildContext context) => ListView(
    controller: bottomSheetScrollController(context),
    physics: const ClampingScrollPhysics(),
    padding: EdgeInsets.only(bottom: bottom),
    children: children,
  );
}

class _DraggableSheetHost extends StatefulWidget {
  const _DraggableSheetHost({
    required this.initialSize,
    required this.minSize,
    required this.maxSize,
    required this.closeOnMinExtent,
    required this.dismissible,
    required this.builder,
  });

  final double initialSize;
  final double minSize;
  final double maxSize;
  final bool closeOnMinExtent;
  final bool dismissible;
  final WidgetBuilder builder;

  @override
  State<_DraggableSheetHost> createState() => _DraggableSheetHostState();
}

class _DraggableSheetHostState extends State<_DraggableSheetHost> {
  final DraggableScrollableController _sheet = DraggableScrollableController();

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_sheet.isAttached) return;
    final height = MediaQuery.sizeOf(context).height;
    if (height <= 0) return;
    _sheet.jumpTo(
      (_sheet.size - details.delta.dy / height).clamp(
        widget.minSize,
        widget.maxSize,
      ),
    );
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_sheet.isAttached) return;
    final velocity = details.velocity.pixelsPerSecond.dy;
    final size = _sheet.size;
    if (widget.dismissible &&
        (velocity > 700 || size <= widget.minSize + 0.04)) {
      Navigator.of(context).maybePop();
      return;
    }
    final expand =
        velocity < -700 ||
        (velocity.abs() <= 700 &&
            size > (widget.initialSize + widget.maxSize) / 2);
    unawaited(
      _sheet.animateTo(
        expand ? widget.maxSize : widget.initialSize,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      controller: _sheet,
      initialChildSize: widget.initialSize,
      minChildSize: widget.minSize,
      maxChildSize: widget.maxSize,
      expand: false,
      snap: true,
      shouldCloseOnMinExtent: widget.closeOnMinExtent,
      builder: (context, scrollController) {
        return _BottomSheetControllerScope(
          controller: scrollController,
          onDragUpdate: _onDragUpdate,
          onDragEnd: _onDragEnd,
          child: PrimaryScrollController(
            controller: scrollController,
            child: Builder(builder: widget.builder),
          ),
        );
      },
    );
  }
}

class _BottomSheetControllerScope extends InheritedWidget {
  const _BottomSheetControllerScope({
    required this.controller,
    required super.child,
    this.onDragUpdate,
    this.onDragEnd,
  });

  final ScrollController controller;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;

  static _BottomSheetControllerScope? scopeOf(BuildContext context) {
    return context.getInheritedWidgetOfExactType<_BottomSheetControllerScope>();
  }

  static ScrollController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_BottomSheetControllerScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(_BottomSheetControllerScope oldWidget) {
    return oldWidget.controller != controller;
  }
}

Future<bool> showAppConfirmationWithActionDialog(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String message,
  String cancelLabel = 'Cancel',
  required String confirmLabel,
  Color confirmColor = AppPalette.primary,
  required Future<void> Function() onConfirm,
}) async {
  if (NativeShell.enabled) {
    final confirmed = await NativeShell.alert(
      title: title,
      message: message,
      cancel: cancelLabel,
      confirm: confirmLabel,
      destructive: confirmColor == AppPalette.danger,
    );
    if (!confirmed) return false;
    try {
      await onConfirm();
      return true;
    } catch (_) {
      return false;
    }
  }
  final result = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.25),
    barrierDismissible: false,
    builder: (dialogContext) => _AppConfirmationActionDialog(
      icon: icon,
      title: title,
      message: message,
      cancelLabel: cancelLabel,
      confirmLabel: confirmLabel,
      confirmColor: confirmColor,
      onConfirm: onConfirm,
    ),
  );
  return result == true;
}

class _AppConfirmationActionDialog extends StatefulWidget {
  const _AppConfirmationActionDialog({
    required this.icon,
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.confirmColor,
    required this.onConfirm,
  });

  final IconData icon;
  final String title;
  final String message;
  final String cancelLabel;
  final String confirmLabel;
  final Color confirmColor;
  final Future<void> Function() onConfirm;

  @override
  State<_AppConfirmationActionDialog> createState() =>
      _AppConfirmationActionDialogState();
}

class _AppConfirmationActionDialogState
    extends State<_AppConfirmationActionDialog> {
  bool _isLoading = false;

  Future<void> _handleConfirm() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
    });
    try {
      await widget.onConfirm();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = AppGlass.enabled;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: glass ? Colors.transparent : null,
      surfaceTintColor: glass ? Colors.transparent : null,
      shadowColor: glass ? Colors.transparent : null,
      elevation: glass ? 0 : null,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: AppGlass.wrap(
        context,
        radius: BorderRadius.circular(28),
        Container(
          decoration: glass
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: AppPalette.card(context),
                ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppIcon(widget.icon, color: widget.confirmColor),
                    const Gap(8),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: TextStyle(
                          color: AppPalette.textPrimary(context),
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const Gap(12),
                Text(
                  widget.message,
                  style: TextStyle(
                    color: AppPalette.textSecondary(context),
                    fontSize: 13,
                  ),
                ),
                const Gap(16),
                Row(
                  children: [
                    Expanded(
                      child: AppActionButton(
                        onPressed: _isLoading
                            ? null
                            : () => Navigator.of(context).pop(false),
                        outlined: true,
                        label: widget.cancelLabel,
                        borderRadius: 12,
                      ),
                    ),
                    const Gap(12),
                    Expanded(
                      child: AppActionButton(
                        onPressed: _isLoading ? null : _handleConfirm,
                        outlined: true,
                        isLoading: _isLoading,
                        label: widget.confirmLabel,
                        foregroundColor: widget.confirmColor,
                        backgroundColor: Colors.transparent,
                        borderRadius: 12,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        iconSize: 20,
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
  }
}

Future<T?> _nativeSelect<T>(
  BuildContext context,
  String? title,
  List<AppSelectOption<T>> options,
  T? selectedValue,
  bool anchored,
) async {
  final box = anchored ? context.findRenderObject() as RenderBox? : null;
  final index = await NativeShell.select(
    title: title,
    options: [
      for (final option in options)
        (
          label: option.label,
          subtitle: option.subtitle,
          checked: option.value == selectedValue,
        ),
    ],
    anchor: box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size,
  );
  if (index == null || index < 0 || index >= options.length) return null;
  return options[index].value;
}

Future<T?> showAppSelectSheet<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<AppSelectOption<T>> options,
  T? selectedValue,
  bool choice = true,
}) async {
  if (NativeShell.enabled) {
    return _nativeSelect(context, title, options, selectedValue, false);
  }
  return showAppBottomSheet<T>(
    context,
    title: title,
    subtitle: subtitle,
    draggable: false,
    fitContent: true,
    builder: (sheetContext, textPrimary, textSecondary) {
      return ListView.separated(
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        shrinkWrap: true,
        itemCount: options.length,
        separatorBuilder: (_, _) => const Gap(12),
        itemBuilder: (context, index) {
          final option = options[index];
          final selected = option.value == selectedValue;
          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => Navigator.of(sheetContext).pop(option.value),
              child: Ink(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 13,
                ),
                decoration: AppGlass.decorate(
                  context,
                  BoxDecoration(
                    color: AppPalette.card(
                      sheetContext,
                    ).withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selected
                          ? AppPalette.primary.withValues(alpha: 0.70)
                          : textSecondary.withValues(alpha: 0.18),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    if (option.showLeadingIcon && option.icon != null) ...[
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: textSecondary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: AppIcon(
                          option.icon,
                          size: 18,
                          color: selected ? AppPalette.primary : textSecondary,
                        ),
                      ),
                      const Gap(12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            option.label,
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (option.subtitle != null &&
                              option.subtitle!.trim().isNotEmpty) ...[
                            const Gap(2),
                            Text(
                              option.subtitle!.trim(),
                              style: TextStyle(
                                color: textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (choice) ...[
                      const Gap(12),
                      PickTick(selected: selected),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

Future<T?> showAppSelectDropdown<T>(
  BuildContext context, {
  String? title,
  String? subtitle,
  required List<AppSelectOption<T>> options,
  T? selectedValue,
  double optionFontSize = 14,
  EdgeInsetsGeometry optionPadding = const EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 6,
  ),
}) async {
  if (NativeShell.enabled) {
    return _nativeSelect(context, title, options, selectedValue, true);
  }
  final renderBox = context.findRenderObject() as RenderBox?;
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (renderBox == null || overlay == null) {
    return showAppSelectSheet<T>(
      context,
      title: title ?? 'Select Option',
      subtitle: subtitle,
      options: options,
      selectedValue: selectedValue,
    );
  }

  final target = renderBox.localToGlobal(Offset.zero, ancestor: overlay);
  final textPrimary = AppPalette.textPrimary(context);
  final cardColor = AppPalette.card(context);

  final maxWidth = overlay.size.width - 24;
  final estimatedWidth = options.fold<double>(
    88,
    (current, option) => math.max(current, 54 + (option.label.length * 10)),
  );
  final menuWidth = estimatedWidth.clamp(88, maxWidth);

  final triggerCenter = target.dx + renderBox.size.width / 2;
  final menuLeft = (triggerCenter - menuWidth / 2).clamp(
    12.0,
    overlay.size.width - menuWidth - 12.0,
  );

  final estimatedHeight = math.min(280.0, (options.length * 32.0) + 12.0);
  final spaceBelow =
      overlay.size.height - (target.dy + renderBox.size.height + 6);
  final showAbove = spaceBelow < estimatedHeight && target.dy > estimatedHeight;
  final menuTop = showAbove
      ? target.dy - estimatedHeight - 6
      : target.dy + renderBox.size.height + 6;

  return showGeneralDialog<T>(
    context: context,
    barrierLabel: 'Dismiss',
    barrierDismissible: true,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (dialogContext, _, _) {
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => Navigator.of(dialogContext).pop(),
            ),
          ),
          Positioned(
            left: menuLeft,
            top: menuTop,
            child: Material(
              color: Colors.transparent,
              child: AppGlass.wrap(
                context,
                radius: BorderRadius.circular(14),
                Container(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  decoration: AppGlass.enabled
                      ? null
                      : BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(14),
                        ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 260,
                      maxHeight: estimatedHeight,
                    ),
                    child: Material(
                      color: AppGlass.enabled ? Colors.transparent : cardColor,
                      borderRadius: BorderRadius.circular(14),
                      clipBehavior: Clip.antiAlias,
                      child: SingleChildScrollView(
                        child: IntrinsicWidth(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: options.map((option) {
                              final selected = option.value == selectedValue;

                              return InkWell(
                                onTap: () => Navigator.of(
                                  dialogContext,
                                ).pop(option.value),
                                child: Padding(
                                  padding: optionPadding,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          option.label,
                                          style: TextStyle(
                                            color: textPrimary,
                                            fontSize: optionFontSize,
                                            fontWeight: selected
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const Gap(10),
                                      PickTick(selected: selected, size: 18),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
          alignment: showAbove ? Alignment.bottomCenter : Alignment.topCenter,
          child: child,
        ),
      );
    },
  );
}

Future<DateTime?> showAppDatePicker(
  BuildContext context, {
  required DateTime initialDate,
  required int dayCount,
  bool past = false,
}) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final dates = List.generate(
    dayCount,
    (index) =>
        DateTime(today.year, today.month, today.day + (past ? -index : index)),
  );

  String label(DateTime date) {
    final day = switch (date.difference(today).inDays) {
      0 => 'Today',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ => null,
    };
    return day == null
        ? DateFormat('EEEE, d MMMM yyyy').format(date)
        : '$day - ${AppTime.formatDayMonthYear(date)}';
  }

  if (NativeShell.enabled) {
    return _nativeSelect(
      context,
      'Select Date',
      [
        for (final date in dates)
          AppSelectOption(value: date, label: label(date)),
      ],
      dates.firstWhere(
        (date) => DateUtils.isSameDay(date, initialDate),
        orElse: () => initialDate,
      ),
      false,
    );
  }

  return await showAppBottomSheet<DateTime>(
    context,
    title: 'Select Date',
    initialChildSize: 0.60,
    builder: (sheetContext, textPrimary, textSecondary) {
      final dragController = bottomSheetScrollController(sheetContext);
      return ListView.builder(
        controller: dragController,
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: dates.length,
        itemBuilder: (context, index) {
          final date = dates[index];
          final isSelected = DateUtils.isSameDay(date, initialDate);

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: AppActionButton(
              onPressed: () => Navigator.pop(sheetContext, date),
              outlined: !isSelected,
              label: label(date),
              borderRadius: 12,
              fontSize: 14,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          );
        },
      );
    },
  );
}

Future<TimeOfDay?> showAppTimePicker(
  BuildContext context, {
  required TimeOfDay initialTime,
}) async {
  if (NativeShell.enabled) {
    final picked = await NativeShell.time(
      hour: initialTime.hour,
      minute: initialTime.minute,
    );
    return picked == null
        ? null
        : TimeOfDay(hour: picked.hour, minute: picked.minute);
  }
  return await showAppBottomSheet<TimeOfDay>(
    context,
    title: 'Select Time',
    initialChildSize: 0.55,
    builder: (sheetContext, textPrimary, textSecondary) {
      return _AppTimePickerSheet(
        initialTime: initialTime,
        textPrimary: textPrimary,
        textSecondary: textSecondary,
      );
    },
  );
}

class _AppTimePickerSheet extends StatefulWidget {
  const _AppTimePickerSheet({
    required this.initialTime,
    required this.textPrimary,
    required this.textSecondary,
  });

  final TimeOfDay initialTime;
  final Color textPrimary;
  final Color textSecondary;

  @override
  State<_AppTimePickerSheet> createState() => _AppTimePickerSheetState();
}

class _AppTimePickerSheetState extends State<_AppTimePickerSheet> {
  late int _selectedHour;
  late int _selectedMinute;
  late String _selectedPeriod;

  @override
  void initState() {
    super.initState();
    final hour = widget.initialTime.hour;
    _selectedHour = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    _selectedMinute = widget.initialTime.minute;
    _selectedPeriod = hour >= 12 ? 'PM' : 'AM';
  }

  Widget _wheel(int count, int first, int selected, void Function(int) select) {
    return Expanded(
      child: SizedBox(
        height: 180,
        child: ListView.builder(
          itemCount: count,
          itemBuilder: (context, index) {
            final value = index + first;
            final isSelected = value == selected;
            return InkWell(
              onTap: () => setState(() => select(value)),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected
                      ? widget.textPrimary.withValues(alpha: 0.08)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  value.toString().padLeft(2, '0'),
                  style: TextStyle(
                    color: isSelected ? AppPalette.primary : widget.textPrimary,
                    fontSize: 18,
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _wheel(12, 1, _selectedHour, (hour) => _selectedHour = hour),
            Text(
              ':',
              style: TextStyle(
                color: widget.textPrimary,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            _wheel(
              60,
              0,
              _selectedMinute,
              (minute) => _selectedMinute = minute,
            ),
            Expanded(
              child: SizedBox(
                height: 180,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: ['AM', 'PM'].map((period) {
                    final isSelected = period == _selectedPeriod;
                    return InkWell(
                      onTap: () => setState(() => _selectedPeriod = period),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 16,
                        ),
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppPalette.primary
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          period,
                          style: TextStyle(
                            color: isSelected
                                ? Colors.white
                                : widget.textPrimary,
                            fontSize: 16,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        ),
        const Gap(16),
        SizedBox(
          width: double.infinity,
          child: AppActionButton(
            label: 'Confirm',
            onPressed: () {
              int finalHour = _selectedHour;
              if (_selectedPeriod == 'PM' && finalHour < 12) {
                finalHour += 12;
              } else if (_selectedPeriod == 'AM' && finalHour == 12) {
                finalHour = 0;
              }
              Navigator.pop(
                context,
                TimeOfDay(hour: finalHour, minute: _selectedMinute),
              );
            },
            outlined: false,
            backgroundColor: AppPalette.primary,
            foregroundColor: Colors.white,
            borderRadius: 12,
          ),
        ),
        const Gap(16),
      ],
    );
  }
}

void showAppLoadingDialog(BuildContext context) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (context) => Center(
      child: AppGlass.enabled
          ? AppGlass.panel(
              context,
              radius: BorderRadius.circular(24),
              const Padding(padding: EdgeInsets.all(24), child: AppLoading()),
            )
          : const Card(
              color: Color(0xFF1E1E1E),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(16)),
              ),
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [AppLoading()],
                ),
              ),
            ),
    ),
  );
}

class AppSheetHandle extends StatelessWidget {
  const AppSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 3,
        decoration: BoxDecoration(
          color: AppPalette.textSecondary(context).withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

class AppSheetHeader extends StatelessWidget {
  const AppSheetHeader({
    super.key,
    required this.title,
    this.liveTitle,
    this.subtitle,
    this.actions = const <Widget>[],
    this.showHandle = true,
  });

  final String title;
  final ValueListenable<String>? liveTitle;
  final String? subtitle;
  final List<Widget> actions;
  final bool showHandle;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final liveTitle = this.liveTitle;
    final subtitle = this.subtitle;
    Widget titleText(String value) => Text(
      value,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: textPrimary,
        fontSize: 16.5,
        fontWeight: FontWeight.w700,
      ),
    );
    final lead = actions.isEmpty
        ? 0.0
        : actions.length * AppSheetIconButton.size + (actions.length - 1) * 6;
    final side = lead;
    final scope = _BottomSheetControllerScope.scopeOf(context);
    final header = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHandle) const AppSheetHandle(),
        const Gap(6),
        Row(
          children: [
            SizedBox(
              width: side,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: actions,
              ),
            ),
            const Gap(8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (liveTitle == null)
                      titleText(title)
                    else
                      ValueListenableBuilder<String>(
                        valueListenable: liveTitle,
                        builder: (context, value, _) => titleText(value),
                      ),
                    if (subtitle != null) ...[
                      const Gap(4),
                      Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Gap(8),
            SizedBox(width: side),
          ],
        ),
        const Gap(4),
      ],
    );
    final onDragUpdate = scope?.onDragUpdate;
    if (onDragUpdate == null) return header;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: onDragUpdate,
      onVerticalDragEnd: scope?.onDragEnd,
      child: header,
    );
  }
}

class AppSheetIconButton extends StatelessWidget {
  const AppSheetIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  static const double size = 36;

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final button = IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: AppIcon(icon, size: 19, color: AppPalette.textPrimary(context)),
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        fixedSize: const Size.square(size),
        minimumSize: const Size.square(size),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
    if (!AppGlass.enabled || AppGlass.nested(context)) return button;
    return DecoratedBox(decoration: AppGlass.circle(context), child: button);
  }
}
