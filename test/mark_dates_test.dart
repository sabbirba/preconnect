import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/model/coming_up.dart';
import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _in(int days) {
  final now = DateTime.now();
  return formatDue(DateTime.utc(now.year, now.month, now.day + days));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pumpAndSettle();
}

Widget _page() => MaterialApp(
  home: CgpaCalculatorPage(
    info: ProgressInfo(
      programName: 'CSE',
      totalCredit: 136,
      headers: const [],
      completedCourses: const [],
      majorOptions: const [],
      minorOptions: const [],
      curriculumCourses: const [],
    ),
    currentSections: [
      Section.fromJson({
        'sectionId': 1,
        'courseCode': 'CSE320',
        'name': 'Data Communications',
        'sectionName': '1',
        'semesterSessionId': 20263,
        'courseCredit': 3,
        'sectionSchedule': <String, dynamic>{'classSchedules': <dynamic>[]},
      }),
    ],
    currentCgpa: '',
    suggested: const [],
    onRefresh: () async => null,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppContent.loadBundled);

  test('a date is kept with a score and a bad one is dropped', () {
    final score = MarkScore.fromJson({'outOf': 10, 'due': '2027-01-09'});
    expect(score.toJson(), {'outOf': 10, 'due': '2027-01-09'});
    for (final due in ['2027-02-30', 'soon', 5]) {
      expect(MarkScore.fromJson({'outOf': 10, 'due': due}).due, isNull);
    }
    final marks = CourseMarks([
      MarkPart(name: 'Mid', weight: 100, scores: [score]),
    ]);
    expect(marks.dated, 1);
    expect(
      marks.withSplit({'Mid': 40}).parts.single.scores.single.due,
      score.due,
    );
    final undated = CourseMarks([
      MarkPart(name: 'Mid', weight: 100, scores: [score.withDue(null)]),
    ]);
    expect(marks.sameScores(undated), isTrue);
  });

  test('coming up lists only empty dated scores, soonest first', () {
    final items = comingUp({
      'CSE320': const CourseMarks([
        MarkPart(
          name: 'Quiz',
          weight: 20,
          scores: [
            MarkScore(outOf: 10, due: '2027-01-09'),
            MarkScore(got: 5, outOf: 10, due: '2027-01-02'),
          ],
        ),
        MarkPart(
          name: 'Mid',
          weight: 80,
          scores: [MarkScore(outOf: 80, due: '2026-12-30')],
        ),
      ]),
    }, DateTime(2026, 12, 31, 23));
    expect([for (final item in items) item.name], ['Mid', 'Quiz 1']);
    expect(dueLine(items.first), 'Was due 30 Dec');
    expect(items.last.days, 9);
  });

  testWidgets('Coming Up shows only dated marks and keeps a picked grade', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(430, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await AppStorage.instance.setString('cgpa_calc_data_default', '');
    await tester.pumpWidget(_page());
    await _settle(tester);
    expect(find.text('Coming Up'), findsNothing);

    await AppStorage.instance.setString(
      'cgpa_calc_data_default',
      jsonEncode({
        'currentGrades': {'CSE320': 'C+'},
        'courseMarks': {
          'CSE320': {
            'session': 20263,
            'picked': true,
            'own': true,
            'parts': [
              {
                'name': 'Mid',
                'weight': 40,
                'scores': [
                  {'got': 30, 'outOf': 40},
                ],
              },
              {
                'name': 'Final',
                'weight': 60,
                'scores': [
                  {'outOf': 60, 'due': _in(1)},
                ],
              },
            ],
          },
        },
      }),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_page());
    await _settle(tester);
    expect(find.text('Coming Up'), findsOneWidget);
    expect(find.text('CSE320 • Final'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);

    await tester.tap(find.text('CSE320 • Final'));
    await _settle(tester);
    await tester.tap(find.byTooltip('Change Date for Final'));
    await _settle(tester);
    await tester.tap(find.text('Clear Date'));
    await _settle(tester);
    final stored =
        jsonDecode(AppStorage.instance.getStringSync('cgpa_calc_data_default')!)
            as Map<String, dynamic>;
    expect(stored['currentGrades'], {'CSE320': 'C+'});
    expect(jsonEncode(stored['courseMarks']), isNot(contains('due')));
    expect(find.byTooltip('Set Date for Final'), findsOneWidget);

    await tester.tap(find.byTooltip('Set Date for Final'));
    await _settle(tester);
    await tester.tap(find.textContaining('Tomorrow'));
    await _settle(tester);
    expect(
      AppStorage.instance.getStringSync('cgpa_calc_data_default'),
      contains(_in(1)),
    );
    expect(tester.takeException(), isNull);
  });
}
