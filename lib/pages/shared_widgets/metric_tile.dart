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
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppPalette.textPrimary(context),
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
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
    this.tilePadding = const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    this.tileRadius = 14,
  });

  final List<({String title, String value})> stats;
  final EdgeInsetsGeometry tilePadding;
  final double tileRadius;

  @override
  Widget build(BuildContext context) {
    const columns = 4;
    final rows = <Widget>[];
    for (var start = 0; start < stats.length; start += columns) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
      rows.add(
        Row(
          children: [
            for (var column = 0; column < columns; column++) ...[
              if (column > 0) const SizedBox(width: 8),
              Expanded(
                child: start + column < stats.length
                    ? _MetricTile(
                        title: stats[start + column].title,
                        value: stats[start + column].value,
                        padding: tilePadding,
                        borderRadius: tileRadius,
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}
