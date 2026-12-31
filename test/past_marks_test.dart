import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/model/past_marks.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/tools/account_seal.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/cipher.dart';

Map<String, dynamic> _saved(num got, {bool picked = false}) => {
  'session': 20261,
  'picked': picked,
  'own': true,
  'parts': [
    {
      'name': 'Final',
      'weight': 100,
      'scores': [
        {'got': got, 'outOf': 100},
      ],
    },
  ],
};

Map<String, dynamic> _entry(num got) =>
    pastEntry(_saved(got), session: 20261, title: 'Data', credit: '3');

const _key = 'cgpa_calc_data_default';

Map<String, dynamic> _stored() =>
    jsonDecode(AppStorage.instance.getStringSync(_key)!)
        as Map<String, dynamic>;

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pumpAndSettle();
}

Widget _page() => MaterialApp(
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
    currentSections: [
      Section.fromJson({
        'sectionId': 1,
        'courseCode': 'CSE330',
        'name': 'Numerical Methods',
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

  testWidgets(
    'old marks are kept, survive backups old and new, and can be deleted',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      String part(Object value) =>
          base64Url.encode(utf8.encode(jsonEncode(value)));
      FlutterSecureStorage.setMockInitialValues({
        'id_token': '${part({})}.${part({'sub': 'test-account'})}.${part('x')}',
      });
      mockCipher();
      var copied = '';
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

      Future<void> show() async {
        await tester.pumpWidget(_page());
        await _settle(tester);
      }

      await AppStorage.instance.setString(
        _key,
        jsonEncode({
          'courseMarks': {'CSE320': _saved(91)},
          'currentTerm': 1,
        }),
      );
      await show();
      expect(_stored()['courseMarks'], isEmpty);
      expect(_stored()['pastMarks']['20261']['CSE320']['grade'], 'A');
      expect(find.text('Past Marks'), findsOneWidget);

      await tap(find.byTooltip('Backup'));
      await tap(find.text('Copy Code'));
      final code = copied;
      expect((await openForAccount(code))['pastMarks'], _stored()['pastMarks']);
      await tap(find.text('Import'));
      copied = await sealForAccount(
        jsonEncode({
          'currentGrades': {'CSE330': 'B'},
          'gradeSessions': {'CSE330': 20263},
        }),
      );
      await tap(find.text('Paste Code'));
      expect(find.textContaining('past marks on this device'), findsOneWidget);
      await tap(find.text('Import').last);
      expect(_stored()['pastMarks']['20261'], contains('CSE320'));
      expect(_stored()['currentGrades'], {'CSE330': 'B'});

      await tap(find.text('See Marks'));
      expect(find.text('91 / 100'), findsWidgets);
      expect(find.byType(TextField), findsNothing);
      await tap(find.text('Delete Past Marks'));
      await tap(find.text('Delete'));
      expect(_stored(), isNot(contains('pastMarks')));
      expect(find.text('Past Marks'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test('an archived course keeps its name, semester and grade', () {
    expect(_entry(91), {
      'title': 'Data',
      'credit': '3',
      'semester': 'Spring 26',
      'grade': 'A',
      'picked': false,
      'own': true,
      'parts': _saved(91)['parts'],
    });
    final picked = pastEntry(
      _saved(91, picked: true),
      session: 7,
      title: '',
      credit: '',
      pickedGrade: 'C+',
    );
    expect(picked['grade'], 'C+');
    expect(picked.keys, isNot(contains('semester')));
    expect(picked.keys, isNot(contains('title')));
  });

  test('merging prefers the newer copy and keeps the newest semesters', () {
    final merged = mergePast(
      {
        '20261': {'CSE320': _entry(1), 'MAT216': _entry(2)},
      },
      {
        '20261': {'CSE320': _entry(99)},
      },
    );
    expect(merged['20261']!.keys, ['CSE320', 'MAT216']);
    expect(merged['20261']!['CSE320']['grade'], 'A+');

    final many = mergePast(
      {
        for (var i = 0; i < kPastSemesters + 3; i++)
          '${20000 + i}': {'CSE320': _entry(1)},
      },
      {
        '20100': {
          for (var i = 0; i < kPastCourses + 3; i++) 'XYZ$i': _entry(1),
        },
      },
    );
    expect(many, hasLength(kPastSemesters));
    expect(many.keys, contains('20100'));
    expect(many.keys, isNot(contains('20003')));
    expect(many['20100'], hasLength(kPastCourses));
    expect(readPast('x'), isEmpty);
    expect(readPast({'20261': <String, dynamic>{}}), isEmpty);
  });
}
