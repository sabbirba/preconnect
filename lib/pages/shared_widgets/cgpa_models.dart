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
      grade: gradeValue,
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
  }) : super(code, title, credit, isRequired);

  String grade;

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
    required this.grade,
    required this.gradePoint,
  });

  final String code;
  final double credit;
  final String grade;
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
    required this.usedOfficialCgpa,
  });

  final double cgpa;
  final double totalCredits;
  final double qualityPoints;
  final Map<String, _CourseSnapshot> effectiveByCode;
  final bool usedOfficialCgpa;
}

class _ExpectedResult {
  const _ExpectedResult({
    required this.currentCgpa,
    required this.expectedCgpa,
    required this.selectedGpa,
    required this.cgpaDelta,
    required this.selectedCredits,
    required this.usedOfficialCgpa,
    required this.retakeCount,
    required this.evaluatedCourseCount,
  });

  final double currentCgpa;
  final double expectedCgpa;
  final double selectedGpa;
  final double cgpaDelta;
  final double selectedCredits;
  final bool usedOfficialCgpa;
  final int retakeCount;
  final int evaluatedCourseCount;

  String get currentCgpaLabel => currentCgpa.toStringAsFixed(3);
  String get expectedCgpaLabel => expectedCgpa.toStringAsFixed(3);
  String get roundUpCgpaLabel => expectedCgpa.toStringAsFixed(2);
}

class _GradeGuideRow {
  const _GradeGuideRow({
    required this.range,
    required this.grade,
    required this.point,
    required this.comment,
  });

  final String range;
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
  _GradeGuideRow(
    range: '97 - 100',
    grade: 'A+',
    point: '4.0',
    comment: 'Exceptional',
  ),
  _GradeGuideRow(
    range: '90 - <97',
    grade: 'A',
    point: '4.0',
    comment: 'Excellent',
  ),
  _GradeGuideRow(range: '85 - <90', grade: 'A-', point: '3.7', comment: ''),
  _GradeGuideRow(range: '80 - <85', grade: 'B+', point: '3.3', comment: ''),
  _GradeGuideRow(range: '75 - <80', grade: 'B', point: '3.0', comment: 'Good'),
  _GradeGuideRow(range: '70 - <75', grade: 'B-', point: '2.7', comment: ''),
  _GradeGuideRow(range: '65 - <70', grade: 'C+', point: '2.3', comment: ''),
  _GradeGuideRow(range: '60 - <65', grade: 'C', point: '2.0', comment: 'Fair'),
  _GradeGuideRow(range: '57 - <60', grade: 'C-', point: '1.7', comment: ''),
  _GradeGuideRow(range: '55 - <57', grade: 'D+', point: '1.3', comment: ''),
  _GradeGuideRow(range: '52 - <55', grade: 'D', point: '1.0', comment: 'Poor'),
  _GradeGuideRow(range: '50 - <52', grade: 'D-', point: '0.7', comment: ''),
  _GradeGuideRow(range: '<50', grade: 'F', point: '0.0', comment: 'Failure'),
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

Widget _buildGradeGuideLegend(
  BuildContext context,
  Color textPrimary,
  Color textSecondary,
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              'Marking',
              style: TextStyle(
                color: textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Center(
              child: Text(
                'Grade',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              'Point • Comment',
              textAlign: TextAlign.end,
              style: TextStyle(
                color: textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      const Gap(8),
      ..._gradeGuideRows.map((row) {
        final details = row.point.isEmpty && row.comment.isEmpty
            ? ''
            : row.point.isEmpty
            ? row.comment
            : row.comment.isEmpty
            ? row.point
            : '${row.point} • ${row.comment}';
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
              Expanded(
                flex: 3,
                child: Text(
                  row.range,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Center(
                  child: Text(
                    row.grade,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              Expanded(
                flex: 3,
                child: Text(
                  details,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }),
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
