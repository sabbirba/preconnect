import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/api/course_parts.dart';
import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/cdn_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/cipher.dart';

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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppContent.loadBundled);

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
    for (final need in ['38.5 / 40', '33.5 / 40', '28.5 / 40', '23.5 / 40']) {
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

  Future<void> add(WidgetTester tester, String name, String worth) async {
    await tap(tester, find.text('Add Part'));
    await tap(tester, chip(name));
    await tap(tester, chip(worth));
  }

  Future<void> scenario3(WidgetTester tester) async {
    await show(tester, [_section('CSE320')]);
    await open(tester, 'CSE320');
    expect(find.text('Save'), findsNothing);
    expect(find.text('Add Part'), findsOneWidget);
    expect(chip('Worth 40'), findsOneWidget);
    expect(find.text('Best 3 of 4'), findsOneWidget);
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

    await add(tester, 'Project', '10');
    expect(find.text('10 Too Many'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    await tap(tester, chip('Worth 40'));
    await tap(tester, chip('30').last);
    await tap(tester, find.text('Save'));
    expect(find.text('On Track for B-'), findsOneWidget);
    expect(storedMarks('CSE320'), containsPair('own', true));
    expect(storedMarks('CSE320')!['parts'], hasLength(6));

    await add(tester, kBonusPart, '5');
    expect(find.text('Save'), findsNothing);
    expect(find.byTooltip('Delete Bonus'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));

    await tap(tester, find.text('Clear Marks'));
    await tap(tester, find.text('Clear'));
    expect(find.text('No Marks Yet'), findsOneWidget);
    expect(find.text('Project'), findsNothing);
    expect(chip('Worth 40'), findsOneWidget);
    await close(tester);
    expect(badge(tester), 'A');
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

    expect(find.byType(AppSelectChip), findsNothing);
    await tap(tester, find.text('Add Part'));
    await tap(tester, chip('Attendance'));
    expect(find.text('Attendance Worth'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    Navigator.of(tester.element(find.text('Attendance Worth'))).pop();
    await _settle(tester);
    expect(find.text('100 Left'), findsOneWidget);

    await add(tester, 'Attendance', '5');
    await add(tester, 'Quiz', '15');
    await add(tester, 'Assignment', '10');
    expect(find.text('70 Left'), findsOneWidget);
    expect(find.text('Save'), findsNothing);

    await tap(tester, find.text('Add Part'));
    expect(chip('Attendance'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Field Visit');
    await tap(tester, find.text('Add'));
    await tester.enterText(find.byType(TextField), '101');
    await tap(tester, find.text('Add'));
    expect(find.text('Field Visit Worth'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '75');
    await tap(tester, find.text('Add'));
    expect(find.text('5 Too Many'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    await close(tester);

    await open(tester, 'XYZ999');
    expect(find.text('5 Too Many'), findsOneWidget);
    await tap(tester, chip('Worth 75'));
    await tap(tester, chip('10'));
    await tap(tester, find.text('Field Visit'));
    await tap(tester, chip('Viva'));
    await add(tester, 'Mid', '25');
    expect(find.text('35 Left'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    await add(tester, 'Final', '35');
    expect(find.text('Ready to Save'), findsOneWidget);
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
        cacheKey: CourseParts.source.cacheKey,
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
    expect(find.text('Worth 35'), findsOneWidget);
    expect(find.text('On Track for A'), findsOneWidget);
    await close(tester);

    await publish(tester, {
      'CSE320': {'Quiz': 40, 'Final': 60},
    });
    await open(tester, 'CSE320');
    expect(find.text('On Track for A'), findsOneWidget);
    expect(find.text('Mid  31.5 / 35', findRichText: true), findsOneWidget);
    await close(tester);

    await tap(tester, find.text('CSE320'));
    await tap(tester, find.text('Grade').first);
    await tap(tester, chip('C'));
    await tester.pump(const Duration(seconds: 5));
    await publish(tester, {
      'CSE320': {'Quiz': 20, 'Mid': 30, 'Final': 50},
    });
    expect(badge(tester), 'C');
    await show(tester, [_section('CSE320')]);
    expect(badge(tester), 'C');
    await open(tester, 'CSE320');
    expect(find.text('Worth 50'), findsOneWidget);
    await tap(tester, chip('Worth 50'));
    await tap(tester, chip('45'));
    expect(find.text('5 Left'), findsOneWidget);
    await add(tester, 'Attendance', '5');
    await tap(tester, find.text('Save'));
    await tester.pump(const Duration(seconds: 5));
    await close(tester);
    await publish(tester, {
      'CSE320': {'Quiz': 20, 'Mid': 20, 'Final': 60},
    });
    await show(tester, [_section('CSE320')]);
    await open(tester, 'CSE320');
    expect(find.text('Worth 45'), findsOneWidget);
    expect(find.text('Worth 60'), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester);
  }

  Future<void> scenario7(WidgetTester tester) async {
    String part(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value)));
    FlutterSecureStorage.setMockInitialValues({
      'id_token': '${part({})}.${part({'sub': 'test-account'})}.${part('x')}',
    });
    mockCipher();
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return call.method == 'Clipboard.getData' ? {'text': copied} : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    messenger.setMockMethodCallHandler(
      permissions,
      (call) async => call.method == 'requestPermissions' ? {1: 0} : 0,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await _settle(tester);
    }

    Future<void> backup() async {
      tester.view.physicalSize = const Size(700, 3200);
      await tap(find.byTooltip('Backup'));
    }

    await show(tester, [_section('CSE320')]);
    await backup();
    expect(find.text('Copy Code'), findsNothing);
    expect(find.text('Import QR'), findsOneWidget);
    expect(find.text('Import File'), findsOneWidget);
    Navigator.of(tester.element(find.text('Paste Code'))).pop();
    await _settle(tester);

    await open(tester, 'CSE320');
    await enter(tester, [(0, '8')]);
    await close(tester);
    final grade = badge(tester);
    expect(grade, isNot('A'));
    final saved = _stored();
    await backup();
    expect(find.text('Share via QR'), findsOneWidget);
    expect(find.text('Share File'), findsOneWidget);
    await tap(find.text('Copy Code'));
    expect(copied, isNotNull);
    final code = copied!;
    expect(find.text('Paste Code'), findsNothing);
    await tap(find.text('Import'));
    expect(find.text('Share File'), findsNothing);
    Navigator.of(tester.element(find.text('Paste Code'))).pop();
    await _settle(tester);

    await AppStorage.instance.setString('cgpa_calc_data_default', '');
    await show(tester, [_section('CSE320')]);
    expect(badge(tester), 'A');
    await backup();
    copied = 'not a backup';
    await tap(find.text('Paste Code'));
    expect(
      find.text('This backup is damaged or from another account.'),
      findsOneWidget,
    );
    copied = code;
    await tap(find.text('Paste Code'));
    expect(find.text('Import Backup?'), findsOneWidget);
    expect(find.textContaining('marks or grades for 1 course'), findsOneWidget);
    expect(badge(tester), 'A');
    await tap(find.text('Import').last);
    expect(badge(tester), grade);
    expect(_stored(), saved);
    expect(tester.takeException(), isNull);
  }

  testWidgets(
    'marks set and keep grades, parts save only at 100, semesters stay apart, course updates arrive without losing marks and a backup brings them back',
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
        scenario7,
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
