import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/model/course_setup.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _marks = CourseMarks([
  MarkPart(
    name: 'Quiz',
    weight: 20,
    best: 2,
    scores: [
      MarkScore(got: 7.25, outOf: 10),
      MarkScore(outOf: 10),
      MarkScore(got: 9, outOf: 10),
    ],
  ),
  MarkPart(name: 'Final', weight: 80, scores: [MarkScore(got: 61, outOf: 80)]),
  MarkPart(name: kBonusPart, weight: 3, scores: [MarkScore(got: 3, outOf: 3)]),
]);

Map<String, dynamic> _file({
  Object? version = 1,
  Object? course = 'CSE110',
  Object? parts,
}) => {
  'app': 'preconnect',
  'kind': 'course-setup',
  'version': version,
  'course': course,
  'parts':
      parts ??
      [
        {
          'name': 'Final',
          'weight': 100,
          'scores': [
            {'outOf': 100},
          ],
        },
      ],
};

CourseSetup _decode(Object? json) => CourseSetup.decode(jsonEncode(json));

Matcher _rejects(String message) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', message),
);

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

  testWidgets('a pasted setup is shown first, then replaces the parts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    var copied = CourseSetup.of(
      'CSE321',
      const CourseMarks([
        MarkPart(name: 'Viva', weight: 100, scores: [MarkScore(outOf: 50)]),
      ]),
    ).encode();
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
    tester.view.physicalSize = const Size(700, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await _settle(tester);
    }

    await tester.pumpWidget(_page());
    await _settle(tester);
    await tap(find.text('CSE320').first);
    await tap(find.byTooltip('Course Setup'));
    await tap(find.text('Import'));
    await tap(find.text('Paste Code'));
    expect(find.text('Use This Setup?'), findsOneWidget);
    expect(find.textContaining('WARNING'), findsOneWidget);
    expect(find.textContaining('Viva: 100'), findsOneWidget);
    await tap(find.text('Use'));
    expect(find.text('Worth 100'), findsOneWidget);

    await tap(find.byTooltip('Course Setup'));
    await tap(find.text('Copy Code'));
    final shared = CourseSetup.decode(copied);
    expect(shared.course, 'CSE320');
    expect(shared.parts.single.name, 'Viva');
    expect(tester.takeException(), isNull);
  });

  test('a setup carries the parts and nothing personal', () {
    final setup = CourseSetup.of('CSE110', _marks);
    final json = jsonDecode(setup.encode()) as Map<String, dynamic>;
    expect(json.keys, ['app', 'kind', 'version', 'course', 'parts']);
    expect(setup.encode(), isNot(contains('got')));
    expect(setup.encode(), isNot(contains(kBonusPart)));
    final back = _decode(json);
    expect(back.course, 'CSE110');
    expect(back.parts.first.best, 2);
    expect(back.parts.first.scores, hasLength(3));
  });

  test('using a setup keeps marks in matching parts and names the rest', () {
    final setup = _decode(
      _file(
        parts: [
          {
            'name': 'quiz',
            'weight': 40,
            'scores': [
              {'outOf': 15},
              {'outOf': 15},
            ],
          },
          {
            'name': 'Mid',
            'weight': 60,
            'scores': [
              {'outOf': 30},
            ],
          },
        ],
      ),
    );
    final next = setup.applyTo(_marks);
    expect(next.parts.map((part) => part.name), ['quiz', 'Mid', kBonusPart]);
    expect(next.parts.first.scores.map((score) => (score.got, score.outOf)), [
      (7.25, 10),
      (null, 15),
      (9, 10),
    ]);
    expect(setup.removedFrom(_marks), {'Final': 1});
    final message = setup.describe('CSE220', _marks);
    expect(message, startsWith('WARNING: this setup is for CSE110'));
    expect(message, contains('These marks will be REMOVED:\nFinal: 1 mark'));
    expect(setup.describe('cse 110', null), isNot(contains('WARNING')));
    expect(setup.applyTo(null).graded, 0);
  });

  test('bad, newer and other files are refused', () {
    for (final json in <Object?>[
      _file(course: ''),
      _file(course: 4),
      _file(parts: <Object>[]),
      _file(parts: 'x'),
      _file(
        parts: [
          {
            'name': 'Final',
            'weight': 90,
            'scores': [
              {'outOf': 90},
            ],
          },
        ],
      ),
      _file(
        parts: [
          {'name': 'Final', 'weight': 100, 'scores': <Object>[]},
        ],
      ),
      _file(
        parts: [
          {
            'name': 'Final',
            'weight': 100,
            'best': 0,
            'scores': [
              {'outOf': -1},
            ],
          },
        ],
      ),
      _file(version: '1'),
    ]) {
      expect(
        () => _decode(json),
        _rejects('This course setup is damaged.'),
        reason: jsonEncode(json),
      );
    }
    expect(
      () => _decode(_file(version: 2)),
      _rejects('Update PreConnect to use this setup.'),
    );
    expect(
      () => _decode({'app': 'preconnect', 'kind': 'cgpa-calculator'}),
      _rejects('This is not a course setup code.'),
    );
    for (final code in ['{oops', 'GT1.abc', 'x' * (kCourseSetupLimit + 1)]) {
      expect(
        () => CourseSetup.decode(code),
        _rejects('This is not a course setup code.'),
      );
    }
  });
}
