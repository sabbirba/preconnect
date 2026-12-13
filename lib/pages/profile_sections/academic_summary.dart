import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/pages/profile_sections/personal_card.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/token_storage.dart';

class AcademicSummaryCard extends StatefulWidget {
  const AcademicSummaryCard({
    super.key,
    required this.profile,
    required this.advising,
    this.progressSummary,
  });

  final Map<String, String?> profile;
  final Map<String, String?> advising;
  final ProgressSummary? progressSummary;

  @override
  State<AcademicSummaryCard> createState() => _AcademicSummaryCardState();
}

class _AcademicSummaryCardState extends State<AcademicSummaryCard> {
  bool _isCgpaRevealed = false;

  Future<void> _toggleCgpa() async {
    if (!_isCgpaRevealed &&
        !await AppLockService().unlockSensitive('Authenticate to show CGPA')) {
      return;
    }
    if (mounted) setState(() => _isCgpaRevealed = !_isCgpaRevealed);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final totalNum = _parseDouble(widget.advising['totalCredit']) > 0
        ? _parseDouble(widget.advising['totalCredit'])
        : (widget.progressSummary?.totalCredit ?? 0);
    final earnedNum = _parseDouble(widget.advising['earnedCredit']) > 0
        ? _parseDouble(widget.advising['earnedCredit'])
        : (widget.progressSummary?.completedCredit ?? 0);
    final completionRatio = totalNum == 0
        ? 0.0
        : (earnedNum / totalNum).clamp(0.0, 1.0);
    final cgpa = _displayOrNA(widget.profile['cgpa']);
    final semesterCount = int.tryParse(
      (widget.advising['noOfSemester'] ?? '').trim(),
    );
    final semesterCountDisplay = semesterCount == null
        ? ''
        : ordinalWord(semesterCount);
    final enrolledSemester = _semesterTitle(
      widget.profile['enrolledSemester'],
      widget.profile['enrolledSessionSemesterId'],
    );
    final labelStyle = TextStyle(
      color: textSecondary,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );
    final valueStyle = TextStyle(
      color: textPrimary,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    Widget stat(String label, CrossAxisAlignment align, Widget value) =>
        Expanded(
          child: Column(
            crossAxisAlignment: align,
            children: [
              Text(label, style: labelStyle),
              const Gap(6),
              value,
            ],
          ),
        );
    return ProfileCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              stat(
                'From',
                CrossAxisAlignment.start,
                Text(enrolledSemester, style: valueStyle),
              ),
              stat(
                'Semester',
                CrossAxisAlignment.center,
                Text(
                  semesterCountDisplay,
                  textAlign: TextAlign.center,
                  style: valueStyle,
                ),
              ),
              stat(
                'CGPA',
                CrossAxisAlignment.end,
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleCgpa,
                  child: Semantics(
                    button: true,
                    label: _isCgpaRevealed ? 'CGPA $cgpa' : 'Reveal CGPA',
                    excludeSemantics: true,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: _isCgpaRevealed ? 0 : 3.2),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut,
                      builder: (context, sigma, child) => ImageFiltered(
                        enabled: sigma > 0.01,
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: sigma,
                          sigmaY: sigma,
                          tileMode: TileMode.clamp,
                        ),
                        child: child,
                      ),
                      child: Text(
                        _isCgpaRevealed
                            ? cgpa
                            : cgpa.replaceAll(RegExp(r'\d'), '8'),
                        style: valueStyle,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const Gap(8),
          Row(
            children: [
              Expanded(child: Text('Credits completed', style: labelStyle)),
              Text(
                totalNum == 0
                    ? ''
                    : '${earnedNum.toStringAsFixed(0)} out of ${totalNum.toStringAsFixed(0)} • ${(completionRatio * 100).toStringAsFixed(0)}%',
                style: labelStyle,
              ),
            ],
          ),
          const Gap(8),
          SimpleProgressBar(
            value: completionRatio,
            color: AppPalette.primary,
            height: 8,
            backgroundAlpha: isDark ? 0.18 : 0.12,
          ),
        ],
      ),
    );
  }
}

String _displayOrNA(String? value) {
  final trimmed = (value ?? '').trim();
  return trimmed.isEmpty ? '' : trimmed;
}

double _parseDouble(String? value) {
  final raw = (value ?? '').trim();
  return double.tryParse(raw) ?? 0;
}

String _semesterTitle(String? raw, String? sessionId) {
  final cleaned = (raw ?? '').trim();
  if (cleaned.isNotEmpty) {
    return formatSemesterTitle(cleaned);
  }
  return formatSemesterFromSessionId((sessionId ?? '').trim());
}
