import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_navigator.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/backup_files.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'cgpa_calc_data_default';

class _Files extends BackupFiles {
  String? content;
  String? name;
  XFile? next;
  bool fails = false;

  @override
  Future<void> share(String content, String name, Rect? origin) async {
    if (fails) throw const FileSystemException('full');
    this.content = content;
    this.name = name;
  }

  @override
  Future<XFile?> pick() async {
    if (fails) throw const FileSystemException('denied');
    return next;
  }

  void offer(String text) => next = XFile.fromData(utf8.encode(text));
}

Section _section(String code, {int session = 7}) => Section.fromJson({
  'sectionId': code.hashCode,
  'courseCode': code,
  'name': '$code Title',
  'sectionName': '1',
  'semesterSessionId': session,
  'courseCredit': 3,
  'sectionSchedule': <String, dynamic>{'classSchedules': <dynamic>[]},
});

Widget _page(_Files files, List<Section> sections, double textScale) =>
    MaterialApp(
      key: UniqueKey(),
      navigatorKey: AppNavigator.key,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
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
        backupFiles: files,
      ),
    );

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

  Future<void> show(
    WidgetTester tester,
    _Files files, {
    int session = 7,
    Size size = const Size(430, 3200),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      _page(files, [_section('CSE320', session: session)], textScale),
    );
    await _settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await _settle(tester);
  }

  Future<void> expire(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);
  }

  Future<void> enterFinal(WidgetTester tester, String mark) async {
    await tap(tester, find.text('CSE320').first);
    await tester.enterText(find.byType(TextField).at(12), mark);
    await _settle(tester);
    Navigator.of(tester.element(find.byType(AppSegments<bool>))).pop();
    await _settle(tester);
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('Restore')),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
    }
    await _settle(tester);
  }

  String badge(WidgetTester tester) =>
      tester.widget<SectionBadge>(find.byType(SectionBadge).first).label;

  String? stored() => AppStorage.instance.getStringSync(_key);

  Future<void> roundTrip(WidgetTester tester) async {
    final files = _Files();
    await show(tester, files);
    await enterFinal(tester, '24');
    final saved = stored()!;
    expect(badge(tester), 'B+');

    await tap(tester, find.text('Back Up'));
    expect(files.name, matches(r'^preconnect_marks_\d{4}-\d{2}-\d{2}\.json$'));
    final file = jsonDecode(files.content!) as Map<String, dynamic>;
    expect(jsonEncode(file['data']), saved);

    await tester.runAsync(() => AppStorage.instance.clear());
    await show(tester, files);
    expect(badge(tester), 'A');

    files.offer(files.content!);
    await tap(tester, find.text('Restore'));
    expect(
      find.textContaining('This backup holds marks for 1 course.'),
      findsOneWidget,
    );
    expect(stored(), isNull);
    await confirm(tester);
    expect(find.text('Backup restored.'), findsOneWidget);
    expect(badge(tester), 'B+');
    expect(stored(), saved);
    expect(tester.takeException(), isNull);
    await expire(tester);
  }

  Future<void> replaces(WidgetTester tester) async {
    final files = _Files()
      ..offer(
        jsonEncode({
          'app': 'preconnect',
          'kind': 'cgpa-calculator',
          'version': 1,
          'savedAt': '2026-01-01T00:00:00Z',
          'data': {'targetCgpa': 3.5},
        }),
      );
    await show(tester, files);
    await enterFinal(tester, '24');
    await tap(tester, find.text('Restore'));
    await confirm(tester);
    expect(badge(tester), 'A');
    final data = jsonDecode(stored()!) as Map<String, dynamic>;
    expect(data['targetCgpa'], 3.5);
    expect(data['courseMarks'] ?? <String, dynamic>{}, isEmpty);
    await expire(tester);
  }

  Future<void> changesNothing(WidgetTester tester) async {
    final files = _Files();
    await show(tester, files);
    await enterFinal(tester, '24');
    final saved = stored();
    await tap(tester, find.text('Back Up'));
    final good = files.content!;

    await tap(tester, find.text('Restore'));
    expect(find.byType(Dialog), findsNothing);

    files.offer(good);
    await tap(tester, find.text('Restore'));
    await tap(tester, find.text('Cancel'));
    expect(stored(), saved);
    expect(find.text('Backup restored.'), findsNothing);

    for (final (text, message) in [
      ('{oops', 'This is not a PreConnect marks backup.'),
      (
        good.replaceFirst('"version":1', '"version":9'),
        'Update PreConnect to use this backup.',
      ),
      (' ' * (1024 * 1024 + 1), 'This file is too large to be a backup.'),
    ]) {
      files.offer(text);
      await tap(tester, find.text('Restore'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text(message), findsOneWidget);
      expect(stored(), saved);
      await expire(tester);
    }

    files.fails = true;
    await tap(tester, find.text('Restore'));
    expect(find.text('Could not read the backup file.'), findsOneWidget);
    await expire(tester);
    await tap(tester, find.text('Back Up'));
    expect(find.text('Could not back up your marks.'), findsOneWidget);
    expect(badge(tester), 'B+');
    expect(stored(), saved);
    await expire(tester);
  }

  Future<void> olderSemester(WidgetTester tester) async {
    final files = _Files();
    await show(tester, files);
    await enterFinal(tester, '24');
    await tap(tester, find.text('Back Up'));
    await tester.runAsync(() => AppStorage.instance.clear());

    await show(tester, files, session: 8);
    files.offer(files.content!);
    await tap(tester, find.text('Restore'));
    expect(
      find.textContaining(
        'Marks for 1 course from another semester will not show.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('This backup holds expected grades for 1 course.'),
      findsOneWidget,
    );
    await confirm(tester);
    expect(badge(tester), 'B+');
    await tap(tester, find.text('CSE320').first);
    await tap(tester, find.text('Marks').first);
    expect(find.text('No Marks Yet'), findsOneWidget);
    Navigator.of(tester.element(find.byType(AppSegments<bool>))).pop();
    await _settle(tester);
    await expire(tester);
  }

  Future<void> emptyCalculator(WidgetTester tester) async {
    final files = _Files();
    await show(tester, files);
    await tap(tester, find.text('Back Up'));
    expect(find.text('There is nothing to back up yet.'), findsOneWidget);
    expect(files.content, isNull);
    await expire(tester);
  }

  Future<void> narrowPhone(WidgetTester tester) async {
    final files = _Files();
    await show(tester, files);
    await enterFinal(tester, '24');
    await tap(tester, find.text('Back Up'));
    files.offer(files.content!);

    final report = FlutterError.onError!;
    FlutterError.onError = (details) {
      if (!details.exceptionAsString().contains('overflowed')) report(details);
    };
    try {
      await show(
        tester,
        files,
        session: 8,
        size: const Size(320, 640),
        textScale: 2,
      );
      await tester.scrollUntilVisible(
        find.text('Restore'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await _settle(tester);
    } finally {
      FlutterError.onError = report;
    }
    final card = tester.getRect(
      find.ancestor(of: find.text('Back Up'), matching: find.byType(AppCard)),
    );
    expect(card.right, lessThanOrEqualTo(320));
    for (final label in ['Back Up', 'Restore']) {
      final button = tester.getRect(
        find.widgetWithText(AppActionButton, label),
      );
      final text = tester.getRect(find.text(label));
      expect(card.expandToInclude(button), card);
      expect(button.expandToInclude(text), button);
    }
    await tap(tester, find.text('Restore'));
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('Cancel'));
    await tap(tester, find.byTooltip('Help').last);
    await tester.scrollUntilVisible(
      find.text('Keep It Private'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await _settle(tester);
    expect(find.text('Keep It Private'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('Keep It Private'))).pop();
    await _settle(tester);
  }

  testWidgets(
    'backups restore marks, skip what cannot show and bad files change nothing',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('preconnect_backup_'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      for (final scenario in [
        roundTrip,
        replaces,
        changesNothing,
        olderSemester,
        emptyCalculator,
        narrowPhone,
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
