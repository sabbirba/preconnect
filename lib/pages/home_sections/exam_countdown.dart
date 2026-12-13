import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/pages/ui_kit.dart';

class ExamCountdownCard extends StatefulWidget {
  const ExamCountdownCard({
    super.key,
    required this.title,
    required this.targetDateTime,
    this.subtitle,
  });

  final String title;
  final DateTime targetDateTime;
  final String? subtitle;

  @override
  State<ExamCountdownCard> createState() => _ExamCountdownCardState();
}

class _ExamCountdownCardState extends State<ExamCountdownCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _scheduleTick();
  }

  void _scheduleTick() {
    final now = DateTime.now();
    final next = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    _timer = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleTick();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final targetDateTime = widget.targetDateTime;
    final subtitle = widget.subtitle;
    return RepaintBoundary(
      child: Builder(
        builder: (context) {
          final now = DateTime.now();
          final remaining = targetDateTime.difference(now);
          final dateTimeLabel =
              subtitle ?? _formatSubtitle(targetDateTime, now);
          return AppCard(
            backgroundColor: Colors.transparent,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: AppPalette.textPrimary(context),
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      const Gap(2),
                      Text(
                        dateTimeLabel,
                        style: TextStyle(
                          color: AppPalette.textSecondary(context),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                CountdownDigital(remaining: remaining),
              ],
            ),
          );
        },
      ),
    );
  }

  String _formatSubtitle(DateTime target, DateTime now) {
    return formatDateTimeLabel(target);
  }
}
