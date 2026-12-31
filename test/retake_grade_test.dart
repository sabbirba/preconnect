import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'cgpa_calc_data_default';

Widget _page(int session, List<String> completed) => MaterialApp(
  key: UniqueKey(),
  home: CgpaCalculatorPage(
    info: ProgressInfo(
      programName: 'CSE',
      totalCredit: 136,
      headers: const [],
      completedCourses: [
        for (final code in completed)
          CompletedCourse(
            code: code,
            title: '$code Title',
            credit: 3,
            grade: 'D',
            gradePoint: 1,
            semesterSession: 'Spring 2026',
            isCompleted: true,
          ),
      ],
      majorOptions: const [],
      minorOptions: const [],
      curriculumCourses: const [],
    ),
    currentSections: [
      Section.fromJson({
        'sectionId': 1,
        'courseCode': 'CSE110',
        'name': 'Sample Course',
        'sectionName': '1',
        'semesterSessionId': session,
        'courseCredit': 3,
        'sectionSchedule': <String, dynamic>{'classSchedules': <dynamic>[]},
      }),
    ],
    currentCgpa: '',
    suggested: const [],
    onRefresh: () async => null,
  ),
);

Map<String, dynamic> _marks(int session, {bool picked = false}) => {
  'session': session,
  'picked': picked,
  'own': true,
  'parts': [
    {
      'name': 'Final',
      'weight': 100,
      'scores': [
        {'outOf': 100},
      ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppContent.loadBundled);

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
  }

  Future<String> show(
    WidgetTester tester, {
    Map<String, dynamic>? saved,
    int session = 8,
    List<String> completed = const [],
  }) async {
    tester.view.physicalSize = const Size(430, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
    if (saved != null) {
      await tester.runAsync(
        () => AppStorage.instance.setString(_key, jsonEncode(saved)),
      );
    }
    await tester.pumpWidget(_page(session, completed));
    await settle(tester);
    return tester.widget<SectionBadge>(find.byType(SectionBadge).first).label;
  }

  testWidgets('a grade picked in an earlier semester is not carried over', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('preconnect_retake_'),
    ))!;
    addTearDown(() => directory.delete(recursive: true));
    await tester.runAsync(
      () => AppStorage.initialize(cacheDirectory: directory),
    );
    const picked = {'CSE110': 'C+'};

    for (final (name, saved, completed, grade) in [
      (
        'its marks are from an earlier semester',
        {
          'currentGrades': picked,
          'courseMarks': {'CSE110': _marks(7, picked: true)},
        },
        <String>[],
        'A',
      ),
      (
        'the whole save is from an earlier semester',
        {
          'currentGrades': picked,
          'courseMarks': {'XYZ101': _marks(7)},
        },
        <String>[],
        'A',
      ),
      (
        'a completed course picked in an earlier term',
        {'currentGrades': picked, 'currentTerm': 1},
        ['CSE110', 'XYZ102'],
        'A',
      ),
      (
        'an earlier term but never completed',
        {'currentGrades': picked, 'currentTerm': 1},
        ['XYZ102', 'XYZ103'],
        'C+',
      ),
      (
        'a retake picked this term',
        {'currentGrades': picked, 'currentTerm': 2},
        ['CSE110'],
        'C+',
      ),
      (
        'marks from this semester outweigh the term',
        {
          'currentGrades': picked,
          'currentTerm': 1,
          'courseMarks': {'CSE110': _marks(8, picked: true)},
        },
        ['CSE110', 'XYZ102'],
        'C+',
      ),
      (
        'nothing says when it was picked',
        {'currentGrades': picked},
        ['CSE110'],
        'C+',
      ),
      (
        'its own semester is saved with it',
        {
          'currentGrades': picked,
          'gradeSessions': {'CSE110': 7},
        },
        <String>[],
        'A',
      ),
    ]) {
      expect(
        await show(tester, saved: saved, completed: completed),
        grade,
        reason: name,
      );
    }

    await tester.runAsync(() => AppStorage.instance.clear());
    await show(tester, session: 7);
    await tester.tap(find.text('CSE110').first);
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AppSegments<bool>),
        matching: find.textContaining('Grade'),
      ),
    );
    await settle(tester);
    await tester.tap(find.widgetWithText(AppSelectChip, 'B-'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 5));
    final data =
        jsonDecode(AppStorage.instance.getStringSync(_key)!)
            as Map<String, dynamic>;
    expect(data['gradeSessions'], {'CSE110': 7});
    expect(await show(tester, session: 7), 'B-');
    expect(await show(tester, session: 8), 'A');
    await tester.pump(const Duration(seconds: 5));
  });
}
