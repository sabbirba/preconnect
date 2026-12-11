part of 'package:preconnect/pages/ui_kit.dart';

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

ButtonStyle appOutlinedButtonStyle(
  BuildContext context, {
  Color? foregroundColor,
  Color? backgroundColor,
  Color? borderColor,
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: 14,
    vertical: 12,
  ),
  double borderRadius = 12,
}) {
  final glass = AppGlass.enabled;
  final neutral = backgroundColor == null || AppGlass.faint(backgroundColor);
  return OutlinedButton.styleFrom(
    foregroundColor: foregroundColor ?? AppPalette.textPrimary(context),
    backgroundColor: glass && neutral
        ? AppGlass.buttonFill(context)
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
    this.borderRadius = 12,
    this.iconSize = 18,
    this.iconGap = 8,
    this.fontSize,
  });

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
  final double iconSize;
  final double iconGap;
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
                  size: iconSize,
                  color:
                      foregroundColor ??
                      (outlined
                          ? AppPalette.textPrimary(context)
                          : Colors.white),
                  strokeWidth: 2.2,
                  icon: icon != null ? Icons.sync_rounded : null,
                )
              else
                iconWidget ?? AppIcon(icon!, size: iconSize),
              Gap(iconGap),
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
        backgroundColor: glassy ? AppGlass.buttonFill(context) : bg,
        side: glassy ? BorderSide(color: AppGlass.rim(context)) : null,
        elevation: 0,
        shadowColor: Colors.black.withValues(alpha: 0.12),
        surfaceTintColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        overlayColor: Colors.transparent,
        enableFeedback: false,
        minimumSize: const Size(0, 44),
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

class AppActionCard extends StatelessWidget {
  const AppActionCard({
    super.key,
    required this.title,
    this.subtitle,
    this.leadingIcon,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.borderRadius = 14,
  });

  final String title;
  final String? subtitle;
  final IconData? leadingIcon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final borderColor = AppPalette.textSecondary(
      context,
    ).withValues(alpha: 0.18);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(borderRadius),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: AppGlass.decorate(
            context,
            BoxDecoration(
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(color: borderColor),
            ),
          ),
          child: Row(
            children: [
              if (leadingIcon != null) ...[
                AppIcon(leadingIcon, size: 22, color: AppPalette.primary),
                const Gap(12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppPalette.textPrimary(context),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const Gap(2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: AppPalette.textSecondary(context),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              trailing ?? const SizedBox.shrink(),
            ],
          ),
        ),
      ),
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

InputDecoration appInputDecoration(
  BuildContext context, {
  String? labelText,
  String? hintText,
  String? prefixText,
  TextStyle? prefixStyle,
  Widget? prefixIcon,
  Widget? suffixIcon,
  BoxConstraints? suffixIconConstraints,
  bool isDense = true,
  EdgeInsetsGeometry? contentPadding,
  double borderRadius = 12,
}) {
  return InputDecoration(
    labelText: labelText,
    labelStyle: TextStyle(color: AppPalette.textSecondary(context)),
    hintText: hintText,
    hintStyle: TextStyle(
      color: AppPalette.textSecondary(context).withValues(alpha: 0.5),
      fontSize: 14,
    ),
    prefixText: prefixText,
    prefixStyle: prefixStyle,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    suffixIconConstraints: suffixIconConstraints,
    filled: AppGlass.enabled ? true : null,
    fillColor: AppGlass.enabled ? AppGlass.field(context) : null,
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      borderSide: AppGlass.enabled
          ? BorderSide.none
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
    isDense: isDense,
    contentPadding:
        contentPadding ??
        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
