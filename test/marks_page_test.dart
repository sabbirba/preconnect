import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/course_parts.dart';
import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/cdn_cache.dart';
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
    await show(tester, [_section('CSE320')]);
    expect(badge(tester), 'A');
    await open(tester, 'CSE320');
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
      (2, '12'),
      (4, '12'),
      (6, '12'),
      (8, '0'),
      (10, '8'),
      (12, '21'),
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

    await show(tester, [_section('CSE320')]);
    expect(badge(tester), 'B');
    await open(tester, 'CSE320');
    await enter(tester, [(14, '34')]);
    expect(find.text('Grade B+'), findsOneWidget);
    expect(find.text('80 / 100'), findsOneWidget);
    expect(find.text('Need in Final'), findsNothing);
    await close(tester);
    expect(badge(tester), 'B+');
  }

  Future<void> scenario2(WidgetTester tester) async {
    await show(tester, [_section('CSE320')]);
    await open(tester, 'CSE320');
    await enter(tester, [(12, '30')]);
    await close(tester);
    expect(badge(tester), 'A+');

    await open(tester, 'CSE320');
    await tester.tap(find.text('Grade').first);
    await _settle(tester);
    await tester.tap(find.widgetWithText(AppSelectChip, 'C+'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(badge(tester), 'C+');

    await show(tester, [_section('CSE320')]);
    expect(badge(tester), 'C+');
    await open(tester, 'CSE320');
    await enter(tester, [(12, '24')]);
    expect(badge(tester), 'B+');
    expect(
      (_stored()['courseMarks'] as Map)['CSE320'],
      containsPair('picked', false),
    );
    await close(tester);
    expect(badge(tester), 'B+');
  }

  Map<String, dynamic>? storedMarks(String code) =>
      (_stored()['courseMarks'] as Map)[code] as Map<String, dynamic>?;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await _settle(tester);
  }

  Finder chip(String label) => find.widgetWithText(AppSelectChip, label);

  Future<void> scenario3(WidgetTester tester) async {
    await show(tester, [_section('CSE320')]);
    await open(tester, 'CSE320');
    await enter(tester, [(12, '21')]);
    await tap(tester, find.byTooltip('Delete Final'));
    expect(find.text('40 Left'), findsOneWidget);
    expect(find.text('60 / 100'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    expect(storedMarks('CSE320')!['parts'], hasLength(5));
    await close(tester);
    expect(badge(tester), 'B-');

    await open(tester, 'CSE320');
    expect(find.text('40 Left'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(find.text('On Track for B-'), findsOneWidget);
    await tap(tester, find.text('Edit Parts'));
    await tap(tester, find.byTooltip('Delete Final'));
    await tap(tester, chip('Project'));
    expect(find.text('30 Left'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    await tap(tester, chip('Final'));
    await tap(tester, find.text('Save'));
    expect(find.text('On Track for B-'), findsOneWidget);
    expect(storedMarks('CSE320')!['parts'], hasLength(6));
    await close(tester);
  }

  Future<void> scenario4(WidgetTester tester) async {
    await show(tester, [_section('CSE320'), _section('SOC101')]);
    await open(tester, 'CSE320');
    await enter(tester, [(12, '24')]);
    await close(tester);

    await show(tester, [_section('SOC101')]);
    await open(tester, 'SOC101');
    await enter(tester, [(12, '15')]);
    await close(tester);
    expect(_stored()['courseMarks'], hasLength(2));

    await show(tester, [_section('CSE320', session: 8)]);
    expect(badge(tester), 'A');
  }

  Future<void> scenario5(WidgetTester tester) async {
    await show(tester, [_section('XYZ999')]);
    await open(tester, 'XYZ999');
    expect(find.text('100 Left'), findsOneWidget);
    expect(find.text('0 / 100'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    expect(find.text('Cancel'), findsNothing);
    expect(find.byType(TextField), findsNothing);

    for (final name in ['Attendance', 'Quiz', 'Assignment', 'Mid']) {
      await tap(tester, chip(name));
      expect(find.text('Save'), findsNothing);
      expect(chip(name), findsNothing);
    }
    expect(find.text('40 Left'), findsOneWidget);

    await tap(tester, chip('Worth 30'));
    await tester.enterText(find.byType(TextField), '101');
    await tap(tester, find.text('Set'));
    expect(find.text('Mid Worth'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '75');
    await tap(tester, find.text('Set'));
    expect(find.text('5 Too Many'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    expect(chip('Final'), findsNothing);
    await tap(tester, chip('Worth 75'));
    await tap(tester, chip('25'));
    expect(find.text('45 Left'), findsOneWidget);
    await close(tester);

    await open(tester, 'XYZ999');
    expect(find.text('45 Left'), findsOneWidget);
    await tap(tester, chip('Other'));
    expect(chip('Attendance'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Field Visit');
    await tap(tester, find.text('Add'));
    expect(find.text('35 Left'), findsOneWidget);
    await tap(tester, find.text('Field Visit'));
    await tap(tester, chip('Viva'));
    await tap(tester, chip('Final'));
    expect(find.text('Ready to Save'), findsOneWidget);
    expect(chip('Other'), findsNothing);
    expect(chip('Lab'), findsNothing);
    expect(chip(kBonusPart), findsOneWidget);
    expect(AppStorage.instance.getStringSync('cgpa_calc_data_default'), isNull);
    await tap(tester, find.text('Save'));
    await tester.pump(const Duration(seconds: 5));

    expect(find.text('No Marks Yet'), findsOneWidget);
    expect(find.text('Best 3 of 4'), findsOneWidget);
    expect(storedMarks('XYZ999')!['parts'], hasLength(6));
    await tap(tester, find.byTooltip('Add Quiz'));
    expect(find.text('Best 3 of 5'), findsOneWidget);
    await tap(tester, find.text('Best 3 of 5'));
    await tester.tap(find.text('Best 2').last);
    await _settle(tester);
    expect(find.text('Best 2 of 5'), findsOneWidget);
    await tap(tester, find.byTooltip('Delete Quiz 5'));
    expect(find.text('Best 2 of 4'), findsOneWidget);

    await enter(tester, [(2, '9')]);
    await tap(tester, find.byTooltip('Delete Quiz 1'));
    expect(find.text('Delete Quiz 1?'), findsOneWidget);
    await tap(tester, find.text('Delete'));
    expect(find.text('Best 2 of 3'), findsOneWidget);

    await enter(tester, [(0, '5')]);
    await tap(tester, find.byTooltip('Delete Attendance'));
    expect(find.text('Delete Attendance?'), findsOneWidget);
    await tap(tester, find.text('Delete'));
    expect(find.text('5 Left'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(find.text('Attendance  5 / 5', findRichText: true), findsOneWidget);

    await tap(tester, find.text('Clear Marks'));
    await tap(tester, find.text('Clear'));
    expect(find.text('100 Left'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
    expect(badge(tester), 'A');
  }

  Future<void> publish(
    WidgetTester tester,
    Map<String, Map<String, num>> courses,
  ) async {
    await tester.pump(const Duration(seconds: 10));
    await _settle(tester);
    unawaited(
      CdnJsonCache.load(
        url: 'https://example.com/course_marks.json',
        cacheKey: CourseParts.cacheKey,
        decode: CourseParts.decode,
        forceRefresh: true,
        client: MockClient((_) async => Response(jsonEncode(courses), 200)),
      ),
    );
    await _settle(tester);
    await _settle(tester);
  }

  Future<void> scenario6(WidgetTester tester) async {
    await show(tester, [_section('CSE320'), _section('XYZ999')]);
    await open(tester, 'XYZ999');
    expect(find.text('100 Left'), findsOneWidget);
    await publish(tester, {
      'XYZ999': {'Mid': 40, 'Final': 60},
    });
    expect(find.text('100 Left'), findsNothing);
    expect(find.text('Worth 60'), findsOneWidget);
    await close(tester);

    await open(tester, 'CSE320');
    await enter(tester, [(12, '27')]);
    await close(tester);
    await publish(tester, {
      'CSE320': {'Attendance': 5, 'Quiz': 15, 'Mid': 35, 'Final': 45},
    });
    await open(tester, 'CSE320');
    expect(find.text('Update Available'), findsNothing);
    expect(find.text('Worth 35'), findsOneWidget);
    expect(find.text('On Track for A'), findsOneWidget);
    await tap(tester, find.text('Edit Parts'));
    await tap(tester, find.byTooltip('Delete Attendance'));
    await tap(tester, chip('Participation'));
    await tap(tester, find.text('Save'));
    await tester.pump(const Duration(seconds: 5));
    await close(tester);

    await publish(tester, {
      'CSE320': {'Attendance': 10, 'Quiz': 15, 'Mid': 30, 'Final': 45},
    });
    await open(tester, 'CSE320');
    expect(find.text('Participation'), findsOneWidget);
    await enter(tester, [(8, '28')]);
    await tap(tester, find.text('Update Available'));
    await tap(tester, find.text('Update'));
    expect(find.text('Update Available'), findsNothing);
    expect(find.text('Participation'), findsNothing);
    expect(find.text('Worth 10'), findsOneWidget);
    expect(find.text('On Track for A'), findsOneWidget);
    await close(tester);

    await show(tester, [_section('CSE320')]);
    await open(tester, 'CSE320');
    expect(find.text('Worth 10'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  }

  testWidgets(
    'marks set and keep grades, parts save only at 100, semesters stay apart and course updates arrive without losing marks',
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
        scenario6,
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
