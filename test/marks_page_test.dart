import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

Section _section(String code, {int session = 7}) => Section.fromJson({
  'sectionId': code.hashCode,
  'courseCode': code,
  'name': '$code Title',
  'sectionName': '1',
  'semesterSessionId': session,
  'courseCredit': 3,
  'sectionSchedule': <String, dynamic>{'classSchedules': <dynamic>[]},
});

Widget _page(List<Section> sections) => MaterialApp(
  key: UniqueKey(),
  home: CgpaCalculatorPage(
    info: ProgressInfo(
      programName: 'CSE',
      academicDegree: 'BSc',
      curriculumSession: '',
      totalCredit: 136,
      headers: const [],
      completedCourses: const [],
      majorOptions: const [],
      minorOptions: const [],
      curriculumCourses: const [],
    ),
    currentSections: sections,
    currentCgpa: '',
    suggested: const [],
    onRefresh: () async => null,
  ),
);

Map<String, dynamic> _stored() =>
    jsonDecode(AppStorage.instance.getStringSync('cgpa_calc_data_default')!)
        as Map<String, dynamic>;

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pumpAndSettle();
}

void main() {
  Future<void> show(WidgetTester tester, List<Section> sections) async {
    tester.view.physicalSize = const Size(430, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_page(sections));
    await _settle(tester);
  }

  Future<void> open(WidgetTester tester, String code) async {
    await tester.tap(find.text(code).first);
    await _settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(AppSegments<bool>))).pop();
    await _settle(tester);
  }

  String badge(WidgetTester tester) =>
      tester.widget<SectionBadge>(find.byType(SectionBadge).first).label;

  Future<void> enter(WidgetTester tester, List<(int, String)> marks) async {
    final fields = find.byType(TextField);
    for (final (index, value) in marks) {
      await tester.enterText(fields.at(index), value);
      await tester.pump();
    }
    await _settle(tester);
  }

  Future<void> scenario1(WidgetTester tester) async {
    await show(tester, [_section('HUM101')]);
    expect(badge(tester), 'A');
    await open(tester, 'HUM101');
    expect(find.text('No Marks Yet'), findsOneWidget);
    expect(find.text('Worth 40'), findsOneWidget);
    final controls = find.byWidgetPredicate(
      (widget) =>
          widget is AppSelectChip ||
          '${widget.runtimeType}' == '_BorderContainer',
    );
    expect(controls, findsAtLeast(20));
    expect(
      {for (final element in controls.evaluate()) element.size!.height},
      {44.0},
    );

    await enter(tester, [
      (0, '5'),
      (2, '16'),
      (4, '16'),
      (6, '16'),
      (8, '0'),
      (10, '8'),
      (12, '17'),
    ]);
    expect(find.text('On Track for B'), findsOneWidget);
    expect(find.text('46 / 60'), findsOneWidget);
    expect(find.text('Need in Final'), findsOneWidget);
    for (final need in ['39 / 40', '34 / 40', '29 / 40', '24 / 40']) {
      expect(find.text(need), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await close(tester);
    expect(badge(tester), 'B');
    expect(find.text('46 of 60'), findsNothing);

    await show(tester, [_section('HUM101')]);
    expect(badge(tester), 'B');
    await open(tester, 'HUM101');
    await enter(tester, [(14, '34')]);
    expect(find.text('Grade B+'), findsOneWidget);
    expect(find.text('80 / 100'), findsOneWidget);
    expect(find.text('Need in Final'), findsNothing);
    await close(tester);
    expect(badge(tester), 'B+');
  }

  Future<void> scenario2(WidgetTester tester) async {
    await show(tester, [_section('HUM101')]);
    await open(tester, 'HUM101');
    await enter(tester, [(12, '25')]);
    await close(tester);
    expect(badge(tester), 'A+');

    await open(tester, 'HUM101');
    await tester.tap(find.text('Grade').first);
    await _settle(tester);
    await tester.tap(find.widgetWithText(AppSelectChip, 'C+'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(badge(tester), 'C+');

    await show(tester, [_section('HUM101')]);
    expect(badge(tester), 'C+');
    await open(tester, 'HUM101');
    await enter(tester, [(12, '20')]);
    expect(badge(tester), 'B+');
    expect(
      (_stored()['courseMarks'] as Map)['HUM101'],
      containsPair('picked', false),
    );
    await close(tester);
    expect(badge(tester), 'B+');
  }

  Future<void> scenario3(WidgetTester tester) async {
    await show(tester, [_section('HUM101')]);
    await open(tester, 'HUM101');
    await enter(tester, [(12, '17.5')]);
    await tester.tap(find.byTooltip('Delete Final'));
    await _settle(tester);
    expect(find.text('Total 60, Not 100'), findsOneWidget);
    await close(tester);
    expect(badge(tester), 'B-');
  }

  Future<void> scenario4(WidgetTester tester) async {
    await show(tester, [_section('HUM101'), _section('MAT216')]);
    await open(tester, 'HUM101');
    await enter(tester, [(12, '24')]);
    await close(tester);

    await show(tester, [_section('MAT216')]);
    await open(tester, 'MAT216');
    await enter(tester, [(12, '15')]);
    await close(tester);
    expect(_stored()['courseMarks'], hasLength(2));

    await show(tester, [_section('HUM101', session: 8)]);
    expect(badge(tester), 'A');
  }

  Future<void> scenario5(WidgetTester tester) async {
    await show(tester, [_section('XYZ999'), _section('XYZ999L')]);
    await open(tester, 'XYZ999');
    expect(find.text('Lab'), findsOneWidget);
    expect(find.text('Worth 30'), findsOneWidget);

    await tester.tap(find.byTooltip('Add Quiz'));
    await _settle(tester);
    expect(find.text('Quiz 5'), findsOneWidget);
    expect(find.text('Best 3 of 5'), findsOneWidget);
    await tester.tap(find.text('Best 3 of 5'));
    await _settle(tester);
    await tester.tap(find.text('Best 2').last);
    await _settle(tester);
    expect(find.text('Best 2 of 5'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete Quiz 5'));
    await _settle(tester);
    expect(find.text('Quiz 5'), findsNothing);
    expect(find.text('Best 2 of 4'), findsOneWidget);

    await tester.tap(find.text('Worth 25'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(AppSelectChip, '15'));
    await _settle(tester);
    expect(find.text('Total 90, Not 100'), findsOneWidget);
    await tester.tap(find.text('Add Part'));
    await _settle(tester);
    expect(find.widgetWithText(AppSelectChip, 'Final'), findsNothing);
    await tester.tap(find.widgetWithText(AppSelectChip, 'Project'));
    await _settle(tester);
    expect(find.text('Worth 10'), findsOneWidget);
    expect(find.text('No Marks Yet'), findsOneWidget);

    await enter(tester, [(2, '9')]);
    await tester.tap(find.byTooltip('Delete Quiz 1'));
    await _settle(tester);
    expect(find.text('Delete Quiz 1?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await _settle(tester);
    expect(find.text('Quiz 4'), findsNothing);
    expect(find.text('Best 2 of 3'), findsOneWidget);

    await enter(tester, [(0, '5')]);
    await tester.tap(find.byTooltip('Delete Attendance'));
    await _settle(tester);
    expect(find.text('Delete Attendance?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await _settle(tester);
    expect(find.text('Attendance'), findsNothing);
    await tester.ensureVisible(find.text('Clear Marks'));
    await tester.tap(find.text('Clear Marks'));
    await _settle(tester);
    await tester.tap(find.text('Clear'));
    await _settle(tester);
    expect(find.text('Attendance'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
    expect(badge(tester), 'A');
  }

  testWidgets(
    'marks set and keep grades, the last change wins at once, a wrong split is flagged, semesters stay apart and parts can be added and deleted',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('preconnect_marks_'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      for (final scenario in [
        scenario1,
        scenario2,
        scenario3,
        scenario4,
        scenario5,
      ]) {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(
          () => AppStorage.initialize(cacheDirectory: directory),
        );
        await scenario(tester);
        await tester.pump(const Duration(seconds: 5));
        await _settle(tester);
      }
    },
  );
}
