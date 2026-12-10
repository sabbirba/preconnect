import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/pages/ui_kit.dart';

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.title,
    required this.value,
    required this.padding,
    required this.borderRadius,
  });

  final String title;
  final String value;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: AppGlass.decorate(
        context,
        BoxDecoration(
          color: AppPalette.textSecondary(context).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(borderRadius),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (title.isNotEmpty)
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppPalette.textSecondary(context),
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (title.isNotEmpty) const Gap(2),
          Text(
            value,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppPalette.textPrimary(context),
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class MetricStrip extends StatelessWidget {
  const MetricStrip({
    super.key,
    required this.stats,
    this.tilePadding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.tileRadius = 18,
  });

  final List<({String title, String value})> stats;
  final EdgeInsetsGeometry tilePadding;
  final double tileRadius;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: List.generate(stats.length, (index) {
          final item = stats[index];
          return Padding(
            padding: EdgeInsets.only(right: index == stats.length - 1 ? 0 : 12),
            child: SizedBox(
              width: 96,
              child: _MetricTile(
                title: item.title,
                value: item.value,
                padding: tilePadding,
                borderRadius: tileRadius,
              ),
            ),
          );
        }),
      ),
    );
  }
}
