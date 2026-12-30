part of 'package:preconnect/pages/cgpa_calculator.dart';

abstract class _CourseDraft {
  _CourseDraft(String code, String title, String credit, this.isRequired)
    : codeController = TextEditingController(text: code),
      titleController = TextEditingController(text: title),
      creditController = TextEditingController(text: credit);

  final TextEditingController codeController;
  final TextEditingController titleController;
  final TextEditingController creditController;
  final bool isRequired;

  String get codeValue => codeController.text.trim().toUpperCase();
  String get titleValue => titleController.text.trim();
  String get creditValue => creditController.text.trim();

  _CourseSnapshot _snapshot(String grade, [double? gradePoint]) {
    final gradeValue = _normalizeGrade(grade);
    return _CourseSnapshot(
      code: codeValue,
      credit: double.tryParse(creditValue) ?? 0.0,
      gradePoint: gradePoint ?? _gradePointFor(gradeValue),
    );
  }

  void dispose() {
    codeController.dispose();
    titleController.dispose();
    creditController.dispose();
  }
}

class _CurrentCourseDraft extends _CourseDraft {
  _CurrentCourseDraft({
    String code = '',
    String title = '',
    String credit = '',
    required bool isRequired,
    this.grade = 'A',
    this.sessionId = 0,
  }) : super(code, title, credit, isRequired);

  String grade;
  final int sessionId;
  CourseMarks? marks;
  CourseMarks? unsavedParts;
  bool ownParts = false;
  bool gradePicked = false;
  String target = kDefaultTarget;

  Map<String, double>? get split => CourseParts.of(codeValue);

  bool followSplit() {
    final current = marks;
    final latest = split;
    if (ownParts ||
        current == null ||
        latest == null ||
        mapEquals(current.split, latest)) {
      return false;
    }
    final next = current.withSplit(latest);
    if (next.graded < current.graded) return false;
    gradePicked ? marks = next : applyMarks(next);
    return true;
  }

  void applyMarks(CourseMarks? next) {
    marks = next;
    if (next == null) ownParts = false;
    if (next?.grade case final earned?) {
      grade = earned;
      gradePicked = false;
    } else if (!gradePicked && !(next?.hasMarks ?? false)) {
      grade = 'A';
    }
  }

  _CourseSnapshot toSnapshot() => _snapshot(grade);
}

class _PlannedCourseDraft extends _CurrentCourseDraft {
  _PlannedCourseDraft({
    required this.term,
    super.code,
    super.title,
    super.credit = '3',
    super.grade,
  }) : super(isRequired: false);

  int term;
}

class _CompletedCourseDraft extends _CourseDraft {
  _CompletedCourseDraft({
    required String code,
    required String title,
    required String credit,
    required String grade,
    double? gradePoint,
    required String semester,
    required bool isRequired,
  }) : completedGrade = grade,
       completedGradePoint = gradePoint,
       semesterController = TextEditingController(text: semester),
       super(code, title, credit, isRequired);

  final TextEditingController semesterController;
  final String completedGrade;
  final double? completedGradePoint;
  String? selectedRetakeGrade;

  String get semesterValue => semesterController.text.trim();
  bool get hasRetakeSelection =>
      selectedRetakeGrade != null && selectedRetakeGrade != completedGrade;

  _CourseSnapshot toCompletedSnapshot() =>
      _snapshot(completedGrade, completedGradePoint);

  _CourseSnapshot toRetakeSnapshot() =>
      _snapshot(selectedRetakeGrade ?? completedGrade);

  @override
  void dispose() {
    semesterController.dispose();
    super.dispose();
  }
}

class _CourseOption {
  const _CourseOption({
    required this.code,
    required this.title,
    required this.credit,
  });

  final String code;
  final String title;
  final double credit;
}

class _CourseSnapshot {
  const _CourseSnapshot({
    required this.code,
    required this.credit,
    required this.gradePoint,
  });

  final String code;
  final double credit;
  final double? gradePoint;

  bool get countsToGpa => code.isNotEmpty && credit > 0 && gradePoint != null;
  double get qualityPoints => (gradePoint ?? 0.0) * credit;
}

class _Baseline {
  const _Baseline({
    required this.cgpa,
    required this.totalCredits,
    required this.qualityPoints,
    required this.effectiveByCode,
  });

  final double cgpa;
  final double totalCredits;
  final double qualityPoints;
  final Map<String, _CourseSnapshot> effectiveByCode;
}

class _ExpectedResult {
  const _ExpectedResult({
    required this.currentCgpa,
    required this.expectedCgpa,
    required this.cgpaDelta,
    required this.totalCredits,
    required this.qualityPoints,
    required this.hasHistory,
  });

  final double currentCgpa;
  final double expectedCgpa;
  final double cgpaDelta;
  final double totalCredits;
  final double qualityPoints;
  final bool hasHistory;

  String get currentCgpaLabel =>
      hasHistory ? currentCgpa.toStringAsFixed(2) : '--';
  String get expectedCgpaLabel =>
      totalCredits > 0 ? expectedCgpa.toStringAsFixed(2) : '--';

  String? get changeLabel {
    if (!hasHistory) return null;
    final change =
        (double.parse(expectedCgpaLabel) * 100).round() -
        (double.parse(currentCgpaLabel) * 100).round();
    final amount = (change.abs() / 100).toStringAsFixed(2);
    return switch (change) {
      > 0 => 'Up $amount if your grades stay like this',
      < 0 => 'Down $amount if your grades stay like this',
      _ => 'No change if your grades stay like this',
    };
  }
}

class _GradeGuideRow {
  const _GradeGuideRow({
    this.range,
    required this.grade,
    required this.point,
    required this.comment,
  });

  final String? range;
  final String grade;
  final String point;
  final String comment;
}

const List<String> _gradeOptions = <String>[
  'A+',
  'A',
  'A-',
  'B+',
  'B',
  'B-',
  'C+',
  'C',
  'C-',
  'D+',
  'D',
  'D-',
  'F',
  'P',
  'S',
  'W',
  'I',
];

const List<_GradeGuideRow> _gradeGuideRows = <_GradeGuideRow>[
  _GradeGuideRow(grade: 'A+', point: '4.0', comment: 'Exceptional'),
  _GradeGuideRow(grade: 'A', point: '4.0', comment: 'Excellent'),
  _GradeGuideRow(grade: 'A-', point: '3.7', comment: ''),
  _GradeGuideRow(grade: 'B+', point: '3.3', comment: ''),
  _GradeGuideRow(grade: 'B', point: '3.0', comment: 'Good'),
  _GradeGuideRow(grade: 'B-', point: '2.7', comment: ''),
  _GradeGuideRow(grade: 'C+', point: '2.3', comment: ''),
  _GradeGuideRow(grade: 'C', point: '2.0', comment: 'Fair'),
  _GradeGuideRow(grade: 'C-', point: '1.7', comment: ''),
  _GradeGuideRow(grade: 'D+', point: '1.3', comment: ''),
  _GradeGuideRow(grade: 'D', point: '1.0', comment: 'Poor'),
  _GradeGuideRow(grade: 'D-', point: '0.7', comment: ''),
  _GradeGuideRow(grade: 'F', point: '0.0', comment: 'Failure'),
  _GradeGuideRow(range: '70 - 100', grade: 'P', point: '', comment: 'Pass'),
  _GradeGuideRow(
    range: '80 - 100',
    grade: 'S',
    point: '',
    comment: 'Satisfactory',
  ),
  _GradeGuideRow(range: '', grade: 'W', point: '', comment: 'Withdrawal'),
  _GradeGuideRow(range: '', grade: 'I', point: '', comment: 'Incomplete'),
];

String _markRange(String grade) {
  final index = kGradeCutoffs.indexWhere((entry) => entry.$1 == grade);
  if (index < 0) return '';
  final cutoff = formatMarks(kGradeCutoffs[index].$2);
  if (index == 0) return '$cutoff - 100';
  final above = formatMarks(kGradeCutoffs[index - 1].$2);
  return index == kGradeCutoffs.length - 1 ? '<$above' : '$cutoff - <$above';
}

final List<TextInputFormatter> _markFormatters = [
  FilteringTextInputFormatter.allow(RegExp(r'^\d{0,3}(\.\d{0,2})?')),
];

Widget _calculatorField(
  BuildContext context,
  TextEditingController controller, {
  String? label,
  TextCapitalization capitalization = TextCapitalization.none,
  TextInputType? keyboardType,
  List<TextInputFormatter>? formatters,
  ValueChanged<String>? onChanged,
  TextAlign align = TextAlign.start,
  Color? color,
}) => TextField(
  controller: controller,
  onChanged: onChanged,
  textAlign: align,
  textCapitalization: capitalization,
  keyboardType: keyboardType,
  inputFormatters: formatters,
  style: TextStyle(color: color),
  decoration: appInputDecoration(context, labelText: label),
);

Widget _cardTitle(BuildContext context, String title, String trailing) {
  final style = TextStyle(
    color: AppPalette.textPrimary(context),
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );
  return SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      runSpacing: 4,
      children: [
        Text(title, style: style),
        Text(trailing, style: style),
      ],
    ),
  );
}

Widget _guideHeader(Color color, String left, String middle, String right) {
  final style = TextStyle(
    color: color,
    fontSize: 11,
    fontWeight: FontWeight.w700,
  );
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(flex: 3, child: Text(left, style: style)),
        Expanded(
          flex: 2,
          child: Text(middle, textAlign: TextAlign.center, style: style),
        ),
        Expanded(
          flex: 3,
          child: Text(right, textAlign: TextAlign.end, style: style),
        ),
      ],
    ),
  );
}

Widget _guideRow(
  BuildContext context,
  String left,
  String middle,
  String right, {
  Color? rightColor,
}) {
  final textPrimary = AppPalette.textPrimary(context);
  final textSecondary = AppPalette.textSecondary(context);
  final style = TextStyle(
    color: textPrimary,
    fontSize: 13,
    fontWeight: FontWeight.w700,
  );
  return Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    decoration: AppGlass.decorate(
      context,
      BoxDecoration(
        color: textSecondary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
    ),
    child: Row(
      children: [
        Expanded(flex: 3, child: Text(left, style: style)),
        Expanded(
          flex: 2,
          child: Text(middle, textAlign: TextAlign.center, style: style),
        ),
        Expanded(
          flex: 3,
          child: Text(
            right,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: rightColor ?? textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _buildGradeGuideLegend(BuildContext context) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _guideHeader(
        AppPalette.textSecondary(context),
        'Marking',
        'Grade',
        'Point • Comment',
      ),
      for (final row in _gradeGuideRows)
        _guideRow(
          context,
          row.range ?? _markRange(row.grade),
          row.grade,
          [row.point, row.comment].where((e) => e.isNotEmpty).join(' • '),
        ),
      const Gap(4),
    ],
  );
}

String _normalizeGrade(String raw) {
  final grade = raw.trim().toUpperCase();
  if (_gradeOptions.contains(grade)) return grade;
  return 'A';
}

String _normalizeImportedGrade(String raw) {
  final grade = raw.trim().toUpperCase();
  if (_gradeOptions.contains(grade)) return grade;
  return grade;
}

double? _gradePointFor(String grade) {
  switch (grade.trim().toUpperCase()) {
    case 'A+':
      return 4.0;
    case 'A':
      return 4.0;
    case 'A-':
      return 3.7;
    case 'B+':
      return 3.3;
    case 'B':
      return 3.0;
    case 'B-':
      return 2.7;
    case 'C+':
      return 2.3;
    case 'C':
      return 2.0;
    case 'C-':
      return 1.7;
    case 'D+':
      return 1.3;
    case 'D':
      return 1.0;
    case 'D-':
      return 0.7;
    case 'F':
      return 0.0;
    default:
      return null;
  }
}
