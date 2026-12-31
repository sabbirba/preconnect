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
    if (next.graded < current.graded || next.dated < current.dated) {
      return false;
    }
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
  });

  final double currentCgpa;
  final double expectedCgpa;
  final double cgpaDelta;
  final double totalCredits;
  final double qualityPoints;

  String get currentCgpaLabel => currentCgpa.toStringAsFixed(3);
  String get expectedCgpaLabel => expectedCgpa.toStringAsFixed(3);
  String get roundUpCgpaLabel => expectedCgpa.toStringAsFixed(2);
}

typedef _GradeInfo = ({
  String grade,
  double? point,
  String comment,
  String? range,
});

const List<_GradeInfo> _grades = <_GradeInfo>[
  (grade: 'A+', point: 4.0, comment: 'Exceptional', range: null),
  (grade: 'A', point: 4.0, comment: 'Excellent', range: null),
  (grade: 'A-', point: 3.7, comment: '', range: null),
  (grade: 'B+', point: 3.3, comment: '', range: null),
  (grade: 'B', point: 3.0, comment: 'Good', range: null),
  (grade: 'B-', point: 2.7, comment: '', range: null),
  (grade: 'C+', point: 2.3, comment: '', range: null),
  (grade: 'C', point: 2.0, comment: 'Fair', range: null),
  (grade: 'C-', point: 1.7, comment: '', range: null),
  (grade: 'D+', point: 1.3, comment: '', range: null),
  (grade: 'D', point: 1.0, comment: 'Poor', range: null),
  (grade: 'D-', point: 0.7, comment: '', range: null),
  (grade: 'F', point: 0.0, comment: 'Failure', range: null),
  (grade: 'P', point: null, comment: 'Pass', range: '70 - 100'),
  (grade: 'S', point: null, comment: 'Satisfactory', range: '80 - 100'),
  (grade: 'W', point: null, comment: 'Withdrawal', range: null),
  (grade: 'I', point: null, comment: 'Incomplete', range: null),
];

final List<String> _gradeOptions = [for (final row in _grades) row.grade];

final Map<String, double?> _gradePoints = {
  for (final row in _grades) row.grade: row.point,
};

double? _gradePointFor(String grade) =>
    _gradePoints[grade.trim().toUpperCase()];

String _normalizeGrade(String raw) {
  final grade = raw.trim().toUpperCase();
  return _gradeOptions.contains(grade) ? grade : 'A';
}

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
  return Row(
    children: [
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
      const Gap(8),
      Text(trailing, style: style),
    ],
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
      for (final row in _grades)
        _guideRow(
          context,
          row.range ?? _markRange(row.grade),
          row.grade,
          [
            ?row.point?.toStringAsFixed(1),
            if (row.comment.isNotEmpty) row.comment,
          ].join(' • '),
        ),
      const Gap(4),
    ],
  );
}
