part of 'package:preconnect/pages/ui_kit.dart';

class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
    this.shadows,
    this.textDirection,
    this.fill,
    this.weight,
    this.applyTextScaling,
  });

  final IconData? icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;
  final List<Shadow>? shadows;
  final ui.TextDirection? textDirection;
  final double? fill;
  final double? weight;
  final bool? applyTextScaling;

  @override
  Widget build(BuildContext context) => Icon(
    appIconData(icon),
    size: size,
    color: color,
    semanticLabel: semanticLabel,
    shadows: shadows,
    textDirection: textDirection,
    fill: fill,
    weight: weight,
    applyTextScaling: applyTextScaling,
  );
}
