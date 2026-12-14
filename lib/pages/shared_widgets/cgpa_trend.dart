part of 'package:preconnect/pages/cgpa_calculator.dart';

typedef _TrendPoint = ({int term, double gpa, double cgpa, bool projected});

class _CgpaTrendChart extends StatelessWidget {
  const _CgpaTrendChart({required this.points, this.target});

  final List<_TrendPoint> points;
  final double? target;

  @override
  Widget build(BuildContext context) {
    final secondary = AppPalette.textSecondary(context);
    final style = TextStyle(
      color: secondary,
      fontSize: 11,
      fontWeight: FontWeight.w600,
    );
    Widget legend(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: const SizedBox.square(dimension: 8),
        ),
        const Gap(6),
        Text(label, style: style),
      ],
    );
    return Column(
      children: [
        SizedBox(
          height: 210,
          width: double.infinity,
          child: CustomPaint(
            painter: _TrendPainter(
              points,
              target,
              style,
              AppPalette.borderFor(
                Theme.of(context).brightness == Brightness.dark,
              ),
            ),
          ),
        ),
        const Gap(10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            legend(AppPalette.primary, 'CGPA'),
            const Gap(16),
            legend(AppPalette.accent, 'Semester GPA'),
            if (target != null) ...[
              const Gap(16),
              legend(AppPalette.warning, 'Target'),
            ],
          ],
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.points, this.target, this.style, this.gridColor);

  final List<_TrendPoint> points;
  final double? target;
  final TextStyle style;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 30.0;
    const right = 10.0;
    const top = 20.0;
    const bottom = 22.0;
    final low = points.fold(target ?? 4.0, (v, p) {
      final m = p.gpa < p.cgpa ? p.gpa : p.cgpa;
      return m < v ? m : v;
    });
    final floor = (((low - 0.3) * 2).floor() / 2).clamp(0.0, 3.5);
    double y(double v) =>
        top + (4 - v) / (4 - floor) * (size.height - top - bottom);
    double x(int i) =>
        left + 16 + (size.width - left - right - 32) * i / (points.length - 1);
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var v = floor; v <= 4; v += 0.5) {
      canvas.drawLine(
        Offset(left, y(v)),
        Offset(size.width - right, y(v)),
        grid,
      );
      _label(canvas, v.toStringAsFixed(1), Offset(left / 2 - 2, y(v)));
    }
    final goal = target;
    if (goal != null) {
      final dash = Paint()
        ..color = AppPalette.warning
        ..strokeWidth = 1.5;
      for (var dx = left; dx < size.width - right; dx += 8) {
        canvas.drawLine(Offset(dx, y(goal)), Offset(dx + 4, y(goal)), dash);
      }
    }
    final area = Path()..moveTo(x(0), y(floor));
    final gpaLine = Path();
    for (var i = 0; i < points.length; i++) {
      area.lineTo(x(i), y(points[i].cgpa));
      i == 0
          ? gpaLine.moveTo(x(i), y(points[i].gpa))
          : gpaLine.lineTo(x(i), y(points[i].gpa));
    }
    area
      ..lineTo(x(points.length - 1), y(floor))
      ..close();
    canvas.drawPath(
      area,
      Paint()..color = AppPalette.primary.withValues(alpha: 0.08),
    );
    canvas.drawPath(
      gpaLine,
      Paint()
        ..color = AppPalette.accent.withValues(alpha: 0.35)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke,
    );
    for (var i = 0; i < points.length; i++) {
      _label(canvas, '${points[i].term}', Offset(x(i), size.height - 8));
      final color = AppPalette.primary.withValues(
        alpha: points[i].projected ? 0.45 : 1,
      );
      final at = Offset(x(i), y(points[i].cgpa));
      if (i > 0) {
        canvas.drawLine(
          Offset(x(i - 1), y(points[i - 1].cgpa)),
          at,
          Paint()
            ..color = color
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round,
        );
      }
      final gpaAt = Offset(x(i), y(points[i].gpa));
      final gpaColor = AppPalette.accent.withValues(
        alpha: points[i].projected ? 0.45 : 1,
      );
      final gpaAbove = points[i].gpa > points[i].cgpa;
      canvas.drawCircle(gpaAt, 3.5, Paint()..color = gpaColor);
      canvas.drawCircle(at, 4, Paint()..color = color);
      _label(
        canvas,
        points[i].cgpa.toStringAsFixed(2),
        at + Offset(0, gpaAbove ? 13 : -13),
        style.copyWith(color: color, fontWeight: FontWeight.w700),
      );
      final gpa = points[i].gpa.toStringAsFixed(2);
      if (gpa != points[i].cgpa.toStringAsFixed(2)) {
        _label(
          canvas,
          gpa,
          gpaAt + Offset(0, gpaAbove ? -13 : 13),
          style.copyWith(color: gpaColor, fontWeight: FontWeight.w700),
        );
      }
    }
  }

  void _label(
    Canvas canvas,
    String text,
    Offset center, [
    TextStyle? textStyle,
  ]) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: textStyle ?? style),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.points != points ||
      old.target != target ||
      old.style != style ||
      old.gridColor != gridColor;
}
