part of 'package:preconnect/pages/ui_kit.dart';

class AppIcon extends StatelessWidget {
  const AppIcon(this.icon, {super.key, this.size, this.color});

  final IconData? icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Icon(appIconData(icon), size: size, color: color);
}
