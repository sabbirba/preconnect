part of 'package:preconnect/pages/ui_kit.dart';

const double kControlRadius = 14;

class AppControl extends StatelessWidget {
  const AppControl({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 20 + MediaQuery.textScalerOf(context).scale(16) * 1.5,
    child: child,
  );
}

class AppSelectOption<T> {
  const AppSelectOption({
    required this.value,
    required this.label,
    this.icon,
    this.subtitle,
    this.showLeadingIcon = true,
  });

  final T value;
  final String label;
  final IconData? icon;
  final String? subtitle;
  final bool showLeadingIcon;
}

class AppKeyboardDismiss extends StatelessWidget {
  const AppKeyboardDismiss({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      EditableTextTapOutsideIntent:
          CallbackAction<EditableTextTapOutsideIntent>(
            onInvoke: (intent) {
              intent.focusNode.unfocus();
              return null;
            },
          ),
    },
    child: child,
  );
}

ButtonStyle appOutlinedButtonStyle(
  BuildContext context, {
  Color? foregroundColor,
  Color? backgroundColor,
  Color? borderColor,
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: 14,
    vertical: 12,
  ),
  double borderRadius = kControlRadius,
}) {
  final glass = AppGlass.enabled;
  final neutral = backgroundColor == null || AppGlass.faint(backgroundColor);
  return OutlinedButton.styleFrom(
    foregroundColor: foregroundColor ?? AppPalette.textPrimary(context),
    backgroundColor: glass && neutral
        ? AppGlass.fill(context)
        : backgroundColor ?? Colors.transparent,
    elevation: 0,
    shadowColor: Colors.black.withValues(alpha: 0.12),
    surfaceTintColor: Colors.transparent,
    side: BorderSide(
      color:
          borderColor ??
          (glass
              ? AppGlass.rim(context)
              : AppPalette.textSecondary(context).withValues(alpha: 0.18)),
    ),
    splashFactory: NoSplash.splashFactory,
    overlayColor: Colors.transparent,
    enableFeedback: false,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius),
    ),
    minimumSize: const Size(0, 44),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: padding,
  );
}

ButtonStyle appCompactIconButtonStyle({
  Color? foregroundColor,
  Color? borderColor,
  EdgeInsetsGeometry padding = EdgeInsets.zero,
  double borderRadius = 10,
}) {
  return IconButton.styleFrom(
    foregroundColor: foregroundColor ?? AppPalette.primary,
    side: BorderSide(
      color: borderColor ?? AppPalette.primary.withValues(alpha: 0.18),
    ),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius),
    ),
    padding: padding,
  );
}

class AppTitleText extends StatelessWidget {
  const AppTitleText({
    super.key,
    required this.title,
    this.subtitle = '',
    this.size = 14,
    this.maxLines,
  });

  final String title;
  final String subtitle;
  final double size;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        title,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        style: TextStyle(
          color: AppPalette.textPrimary(context),
          fontSize: size,
          fontWeight: FontWeight.w600,
        ),
      ),
      if (subtitle.isNotEmpty) ...[
        const Gap(2),
        Text(
          subtitle,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          style: TextStyle(
            color: AppPalette.textSecondary(context),
            fontSize: 12,
          ),
        ),
      ],
    ],
  );
}

class AppSheetHeading extends StatelessWidget {
  const AppSheetHeading(this.text, {super.key, this.divider = false});

  final String text;
  final bool divider;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (divider)
        Divider(
          height: 32,
          color: AppPalette.textSecondary(context).withValues(alpha: 0.18),
        ),
      AppTitleText(title: text, size: 16),
      const Gap(12),
    ],
  );
}

class AppLinkRow extends StatelessWidget {
  const AppLinkRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(kControlRadius),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          AppIcon(icon, size: 18, color: AppPalette.primary),
          const Gap(10),
          Expanded(child: AppTitleText(title: label)),
        ],
      ),
    ),
  );
}

class CopyCodeButton extends StatefulWidget {
  const CopyCodeButton({super.key, required this.code});

  final String code;

  @override
  State<CopyCodeButton> createState() => _CopyCodeButtonState();
}

class _CopyCodeButtonState extends State<CopyCodeButton> {
  String? _copied;

  Future<void> _copy() async {
    await copyToClipboard(widget.code);
    if (mounted) setState(() => _copied = widget.code);
  }

  @override
  Widget build(BuildContext context) {
    final done = _copied == widget.code;
    return AppActionButton.filled(
      onPressed: _copy,
      label: done ? 'Copied' : 'Copy Code',
      icon: done ? Icons.check_circle_rounded : Icons.copy_rounded,
      backgroundColor: done ? AppPalette.accent : AppPalette.primary,
    );
  }
}

class ReportButton extends StatelessWidget {
  const ReportButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Report',
    visualDensity: VisualDensity.compact,
    onPressed: onPressed,
    icon: AppIcon(
      Icons.flag_outlined,
      size: 18,
      color: AppPalette.textSecondary(context),
    ),
  );
}

class AppActionButton extends StatelessWidget {
  const AppActionButton({
    super.key,
    this.icon,
    this.iconWidget,
    required this.label,
    required this.onPressed,
    this.outlined = true,
    this.isLoading = false,
    this.backgroundColor,
    this.foregroundColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    this.borderRadius = kControlRadius,
    this.fontSize,
  });

  const AppActionButton.filled({
    super.key,
    this.icon,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.backgroundColor = AppPalette.primary,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  }) : outlined = false,
       iconWidget = null,
       borderRadius = kControlRadius,
       fontSize = null,
       foregroundColor = Colors.white;

  final IconData? icon;
  final Widget? iconWidget;
  final String label;
  final VoidCallback? onPressed;
  final bool outlined;
  final bool isLoading;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  final double? fontSize;

  @override
  Widget build(BuildContext context) {
    final hasIcon = iconWidget != null || icon != null || isLoading;
    final handler = isLoading ? () {} : onPressed;
    final child = hasIcon
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isLoading)
                AppSpinner(
                  size: 18,
                  color:
                      foregroundColor ??
                      (outlined
                          ? AppPalette.textPrimary(context)
                          : Colors.white),
                  strokeWidth: 2.2,
                  icon: icon != null ? Icons.sync_rounded : null,
                )
              else
                iconWidget ?? AppIcon(icon!, size: 18),
              const Gap(8),
              _label(),
            ],
          )
        : _label();
    if (outlined) {
      return OutlinedButton(
        onPressed: handler,
        style: appOutlinedButtonStyle(
          context,
          foregroundColor: foregroundColor ?? AppPalette.textPrimary(context),
          backgroundColor: backgroundColor,
          padding: padding,
          borderRadius: borderRadius,
        ),
        child: child,
      );
    }
    final bg = backgroundColor;
    final glassy = AppGlass.enabled && bg != null && AppGlass.faint(bg);
    return TextButton(
      onPressed: handler,
      style: TextButton.styleFrom(
        foregroundColor: foregroundColor ?? AppPalette.textPrimary(context),
        backgroundColor: glassy ? AppGlass.fill(context) : bg,
        side: glassy ? BorderSide(color: AppGlass.rim(context)) : null,
        elevation: 0,
        shadowColor: Colors.black.withValues(alpha: 0.12),
        surfaceTintColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        overlayColor: Colors.transparent,
        enableFeedback: false,
        minimumSize: const Size(0, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: padding,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
      ),
      child: child,
    );
  }

  Widget _label() {
    return Text(
      label,
      style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700),
    );
  }
}

class AppSpinner extends StatefulWidget {
  const AppSpinner({
    super.key,
    this.size = 20,
    this.color,
    this.strokeWidth = 2.2,
    this.icon,
  });

  final double size;
  final Color? color;
  final double strokeWidth;
  final IconData? icon;

  @override
  State<AppSpinner> createState() => _AppSpinnerState();
}

class _AppSpinnerState extends State<AppSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.icon == null && appCupertino) {
      return SizedBox.square(
        dimension: widget.size,
        child: CupertinoActivityIndicator(
          radius: widget.size / 2,
          color: widget.color,
        ),
      );
    }
    final spinnerChild = widget.icon != null
        ? AppIcon(widget.icon, size: widget.size, color: widget.color)
        : SizedBox(
            width: widget.size,
            height: widget.size,
            child: CircularProgressIndicator(
              strokeWidth: widget.strokeWidth,
              valueColor: widget.color != null
                  ? AlwaysStoppedAnimation<Color>(widget.color!)
                  : null,
            ),
          );

    return RotationTransition(turns: _controller, child: spinnerChild);
  }
}

class AppRefreshButton extends StatelessWidget {
  const AppRefreshButton({
    super.key,
    required this.onPressed,
    required this.isLoading,
    this.color,
    this.icon = Icons.sync_rounded,
  });

  final VoidCallback onPressed;
  final bool isLoading;
  final Color? color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final themeColor = color ?? AppPalette.primary;
    return IconButton(
      tooltip: 'Refresh',
      onPressed: isLoading ? null : onPressed,
      icon: isLoading
          ? AppSpinner(
              size:
                  IconButtonTheme.of(
                    context,
                  ).style?.iconSize?.resolve(const <WidgetState>{}) ??
                  24,
              color: themeColor,
              icon: icon,
            )
          : AppIcon(icon, color: themeColor),
    );
  }
}

SpellCheckConfiguration get appSpellCheck =>
    ui.PlatformDispatcher.instance.nativeSpellCheckServiceDefined
    ? const SpellCheckConfiguration()
    : const SpellCheckConfiguration.disabled();

const BoxConstraints _fieldIcon = BoxConstraints.tightFor(
  width: 44,
  height: 44,
);

InputDecoration appInputDecoration(
  BuildContext context, {
  String? labelText,
  String? hintText,
  String? prefixText,
  TextStyle? prefixStyle,
  Widget? prefixIcon,
  Widget? suffixIcon,
  BoxConstraints? suffixIconConstraints,
  EdgeInsetsGeometry? contentPadding,
  double borderRadius = kControlRadius,
}) {
  return InputDecoration(
    labelText: labelText,
    labelStyle: TextStyle(
      color: AppPalette.textSecondary(context),
      fontSize: 14,
    ),
    hintText: hintText,
    hintStyle: TextStyle(
      color: AppPalette.textSecondary(context).withValues(alpha: 0.5),
      fontSize: 14,
    ),
    prefixText: prefixText,
    prefixStyle: prefixStyle,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    prefixIconConstraints: _fieldIcon,
    suffixIconConstraints: suffixIconConstraints ?? _fieldIcon,
    filled: AppGlass.enabled ? true : null,
    fillColor: AppGlass.enabled ? AppGlass.fill(context) : null,
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      borderSide: AppGlass.enabled
          ? AppGlass.edge(context)
          : BorderSide(
              color: AppPalette.textSecondary(context).withValues(alpha: 0.2),
            ),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      borderSide: const BorderSide(color: AppPalette.primary, width: 1.5),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      borderSide: BorderSide(
        color: AppPalette.danger.withValues(alpha: 0.5),
        width: 1,
      ),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      borderSide: const BorderSide(color: AppPalette.danger, width: 1.5),
    ),
    isDense: true,
    contentPadding:
        contentPadding ??
        const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    counterText: '',
  );
}

Widget buildInstructionStep(
  BuildContext context, {
  required String stepNumber,
  required String title,
  String? body,
  Widget? bodyWidget,
  bool compact = false,
}) {
  final textPrimary = AppPalette.textPrimary(context);
  final textSecondary = AppPalette.textSecondary(context);
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppPalette.primary.withValues(alpha: 0.6),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            stepNumber,
            style: const TextStyle(
              color: AppPalette.primary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      const Gap(12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: textPrimary,
                fontSize: compact ? 13 : 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            Gap(compact ? 4 : 2),
            bodyWidget ??
                Text(
                  body ?? '',
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: compact ? 11 : 12,
                    height: 1.4,
                    fontWeight: compact ? null : FontWeight.w500,
                  ),
                ),
          ],
        ),
      ),
    ],
  );
}

List<Widget> instructionSteps(
  BuildContext context,
  List<(String, String)> steps, {
  bool compact = false,
  double gap = 12,
  String? marker,
}) => [
  for (final (index, (title, body)) in steps.indexed) ...[
    if (index > 0) Gap(gap),
    buildInstructionStep(
      context,
      stepNumber: marker ?? '${index + 1}',
      title: title,
      body: body,
      compact: compact,
    ),
  ],
];

class PickTick extends StatelessWidget {
  const PickTick({
    super.key,
    required this.selected,
    this.color = AppPalette.primary,
    this.tooltip,
    this.size,
  });

  final bool selected;
  final Color color;
  final String? tooltip;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final icon = AppIcon(
      selected
          ? Icons.check_circle_rounded
          : Icons.radio_button_unchecked_rounded,
      size: size,
      color: selected ? color : AppPalette.textSecondary(context),
    );
    final message = tooltip;
    return message == null ? icon : Tooltip(message: message, child: icon);
  }
}
