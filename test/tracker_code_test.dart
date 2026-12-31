import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/model/tracker_code.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/pages/shared_widgets/code_share.dart';
import 'package:preconnect/tools/qr_reader.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/cipher.dart';

Map<String, dynamic> _open(String code) {
  expect(code, startsWith(kTrackerCodePrefix));
  final body = code.substring(kTrackerCodePrefix.length);
  expect(body, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
  final text = utf8.decode(
    GZipDecoder().decodeBytes(base64Url.decode(base64Url.normalize(body))),
  );
  expect(text, isNot(contains('\n')));
  return jsonDecode(text) as Map<String, dynamic>;
}

List<TrackerEntry> _heavy() => [
  for (var course = 0; course < 6; course++)
    TrackerEntry(
      code: 'CSE${320 + course}',
      title: 'Automata and Computability $course',
      credits: '3',
      points: 3.3,
      marks: CourseMarks([
        for (final (index, name) in const [
          'Quiz',
          'Assignment',
          'Lab',
          'Mid',
          'Project',
          'Final',
        ].indexed)
          MarkPart(
            name: name,
            weight: index == 5 ? 25 : 15,
            best: index < 2 ? 3 : null,
            scores: [
              for (var score = 0; score < 4; score++)
                MarkScore(
                  got: (course * 7 + index * 5 + score * 3) % 20 + .5,
                  outOf: 20,
                ),
            ],
          ),
      ]),
    ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppContent.loadBundled);

  test('a code holds one semester with best-of counts and picked grades', () {
    final json = _open(
      trackerCode('Fall 2026', const [
        TrackerEntry(
          code: 'CSE220',
          title: 'Data Structures',
          credits: '3',
          points: 3.3,
          marks: CourseMarks([
            MarkPart(
              name: 'Quiz',
              weight: 15,
              best: 1,
              scores: [MarkScore(got: 8, outOf: 10), MarkScore(outOf: 10)],
            ),
            MarkPart(
              name: 'Final',
              weight: 85,
              scores: [MarkScore(got: 90, outOf: 85)],
            ),
          ]),
        ),
        TrackerEntry(
          code: 'ENG102',
          title: 'English',
          credits: '3',
          points: 3.7,
          quick: true,
        ),
      ]),
    );
    expect(json.keys, ['version', 'semesters']);
    expect(json['version'], 4);
    final semester = (json['semesters'] as List).single as Map;
    expect(semester['name'], 'Fall 2026');
    final [first, second] = semester['courses'] as List;
    expect(first['name'], 'CSE220 Data Structures');
    expect(first['bestOf'], {
      'quiz': {'count': 1, 'weight': '15'},
    });
    expect((first['components'] as List).last['score'], '85');
    expect(second['mode'], 'quick');
    expect(second['manualCGPA'], '3.7');
    expect(second['components'], isEmpty);
  });

  testWidgets('a heavy semester still fits in one QR picture', (tester) async {
    final code = trackerCode('Fall 2026', _heavy());
    expect(code.length, lessThan(2900));
    await tester.runAsync(() async {
      final picture = await decodeImageFromList(await qrPicture(code));
      final pixels = await picture.toByteData();
      expect(
        readQrPixels(
          pixels!.buffer.asUint8List(),
          picture.width,
          picture.height,
        ),
        code,
      );
    });
  });

  testWidgets('Backup gives a Grade Tracker code without the student', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'studentId': '00000000',
      'cgpa_calc_data_00000000': jsonEncode({
        'currentGrades': {'CSE320': 'B+'},
      }),
    });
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
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    tester.view.physicalSize = const Size(700, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> settle() async {
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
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
              'sectionSchedule': <String, dynamic>{
                'classSchedules': <dynamic>[],
              },
            }),
          ],
          currentCgpa: '',
          suggested: const [],
          onRefresh: () async => null,
        ),
      ),
    );
    await settle();
    await tester.tap(find.byTooltip('Backup'));
    await settle();
    await tester.tap(find.text('Grade Tracker'));
    await settle();
    expect(
      find.text('Anyone with this code can read the marks in it.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Copy Code'));
    await settle();
    final json = _open(copied!);
    final semester = (json['semesters'] as List).single as Map;
    expect(semester['name'], 'Fall 2026');
    final course = (semester['courses'] as List).single as Map;
    expect(course['manualCGPA'], '3.3');
    expect(jsonEncode(json), isNot(contains('00000000')));
    expect(tester.takeException(), isNull);
  });
}
