import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/api/extra_classes.dart';
import 'package:preconnect/model/extra_class.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/extra_classes.dart';
import 'package:preconnect/pages/class_schedule.dart';
import 'package:preconnect/pages/shared_widgets/entry_card.dart';
import 'package:preconnect/pages/shared_widgets/exam_card.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

Section sampleSection(
  int id, {
  int semester = 1,
  String startDate = '',
  String endDate = '',
}) => Section.fromJson({
  'sectionId': id,
  'courseCode': 'EXAMPLE$id',
  'sectionName': '01',
  'semesterSessionId': semester,
  'studentPortfolioId': 999,
  'roomNumber': 'Example Room',
  'sectionSchedule': {
    'classStartDate': startDate,
    'classEndDate': endDate,
    'midExamDate': '2030-05-01',
    'classSchedules': [
      {'day': 'SUNDAY', 'startTime': '08:00:00', 'endTime': '09:20:00'},
      {'day': 'MONDAY', 'startTime': '09:30:00', 'endTime': '10:50:00'},
    ],
  },
});

class _RejectingStore extends InMemorySharedPreferencesStore {
  _RejectingStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

class _MemoryExtras extends ExtraClassesStore {
  _MemoryExtras([this.items = const []]);
  List<ExtraClass> items;

  @override
  Future<List<ExtraClass>> load() async => items;

  @override
  Future<void> save(ExtraClass item) async {
    items = [...items.where((existing) => existing.key != item.key), item];
  }

  @override
  Future<void> remove(String key) async {
    items = items.where((item) => item.key != key).toList();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppContent.loadBundled);

  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final store = ExtraClassesStore();

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('preconnect_extra_');
    SharedPreferences.setMockInitialValues({});
    await AppStorage.initialize(cacheDirectory: directory);
  });

  tearDown(() async => directory.delete(recursive: true));

  test(
    'selected days survive restart while all days remain editable',
    () async {
      final section = sampleSection(1);
      await store.save(ExtraClass(section: section, days: {'sunday'}));
      await AppStorage.initialize(cacheDirectory: directory);
      final saved = (await store.load()).single;
      expect(saved.days, {'SUNDAY'});
      expect(
        saved.selectedSection.sectionSchedule.classSchedules.single.day,
        'SUNDAY',
      );
      expect(saved.section.sectionSchedule.classSchedules, hasLength(2));
      expect(saved.selectedSection.sectionSchedule.midExamDate, isNull);
      expect(saved.section.sectionSchedule.midExamDate, isNull);
      expect(saved.section.studentPortfolioId, 0);
      expect(section.sectionSchedule.classSchedules, hasLength(2));
      expect(section.sectionSchedule.midExamDate, '2030-05-01');
      await store.save(ExtraClass(section: saved.section, days: {'MONDAY'}));
      expect((await store.load()).single.days, {'MONDAY'});
    },
  );

  test(
    'overlapping saves from separate stores preserve both selections',
    () async {
      final first = ExtraClass(section: sampleSection(1), days: {'SUNDAY'});
      final second = ExtraClass(
        section: sampleSection(2, semester: 2),
        days: {'MONDAY'},
      );
      await Future.wait([store.save(first), ExtraClassesStore().save(second)]);
      expect(await store.load(), hasLength(2));
      await store.remove(first.key);
      expect((await store.load()).single.key, second.key);
    },
  );

  test('sectionsFor returns only saved days for the semester', () async {
    await store.save(ExtraClass(section: sampleSection(7), days: {'monday'}));
    await store.save(
      ExtraClass(section: sampleSection(8, semester: 2), days: {'sunday'}),
    );
    await store.save(ExtraClass(section: sampleSection(9), days: {'sunday'}));

    final sections = await store.sectionsFor(1, [sampleSection(9)]);

    expect(sections.map((section) => section.sectionId), [7]);
    expect(
      sections.single.sectionSchedule.classSchedules.map((item) => item.day),
      ['MONDAY'],
    );
  });

  test('each saved day carries the room for that day', () async {
    final combined = Section.fromJson({
      ...sampleSection(7).toJson(),
      'roomNumber': 'SUN 8:00AM: A-1; MON 9:30AM: B-2',
    });
    await store.save(ExtraClass(section: combined, days: {'sunday', 'monday'}));

    final sections = await store.sectionsFor(1, const []);

    expect(
      {
        for (final section in sections)
          section.sectionSchedule.classSchedules.single.day: section.roomNumber,
      },
      {'SUNDAY': 'A-1', 'MONDAY': 'B-2'},
    );
  });

  test('invalid selections cannot replace saved classes', () async {
    await store.save(ExtraClass(section: sampleSection(1), days: {'SUNDAY'}));
    for (final days in [
      <String>{},
      {'FRIDAY'},
      {'INVALID'},
    ]) {
      await expectLater(
        store.save(ExtraClass(section: sampleSection(1), days: days)),
        throwsArgumentError,
      );
    }
    expect((await store.load()).single.days, {'SUNDAY'});
  });

  test('rejected persistence fails visibly and leaves storage empty', () async {
    SharedPreferencesStorePlatform.instance = _RejectingStore();
    SharedPreferences.resetStatic();
    await AppStorage.initialize(cacheDirectory: directory);
    await expectLater(
      store.save(ExtraClass(section: sampleSection(1), days: {'SUNDAY'})),
      throwsStateError,
    );
    expect(await store.load(), isEmpty);
  });

  test(
    'damaged saved selections are surfaced and never silently overwritten',
    () async {
      await AppStorage.instance.setString(
        ExtraClassesStore.storageKey,
        'invalid',
      );
      await expectLater(store.load(), throwsFormatException);
      await expectLater(
        store.save(ExtraClass(section: sampleSection(1), days: {'SUNDAY'})),
        throwsFormatException,
      );
      expect(
        await AppStorage.instance.getString(ExtraClassesStore.storageKey),
        'invalid',
      );
    },
  );

  test(
    'clearing account storage removes extra classes without a stale cache',
    () async {
      await store.save(ExtraClass(section: sampleSection(1), days: {'SUNDAY'}));
      await AppStorage.instance.clear();
      expect(await store.load(), isEmpty);
    },
  );

  for (final matching in [true, false]) {
    testWidgets(
      'extra classes ${matching ? 'join matching' : 'retain different'} times within each section',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final data = sampleSection(2).toJson();
        final schedule = Map<String, dynamic>.from(
          data['sectionSchedule'] as Map,
        );
        schedule['classSchedules'] = [
          {'day': 'SUNDAY', 'startTime': '08:00:00', 'endTime': '09:20:00'},
          {
            'day': 'MONDAY',
            'startTime': matching ? '8:00 AM' : '09:30:00',
            'endTime': matching ? '9:20 AM' : '10:50:00',
          },
        ];
        data['sectionSchedule'] = schedule;
        final section = Section.fromJson(data);
        final other = Section.fromJson({
          ...data,
          'sectionId': 3,
          'sectionName': '02',
        });
        final memoryStore = _MemoryExtras();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: matching ? Brightness.dark : Brightness.light,
            ),
            home: ExtraClassesPage(
              semesterSessionId: 1,
              officialSections: const [],
              isRamadan: false,
              store: memoryStore,
              loadSections: () async => [section, other],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ScheduleEntryCard), findsNWidgets(matching ? 2 : 4));
        expect(find.byTooltip('Add Classes'), findsNWidgets(2));
        expect(find.byTooltip('Export Combined Routine'), findsNothing);
        expect(find.text('Available Sections'), findsNothing);
        expect(
          tester
              .widget<AppPageScaffold>(find.byType(AppPageScaffold))
              .actions
              .first,
          isA<AppRefreshButton>(),
        );
        final search = tester.getRect(find.byType(AppSearchField));
        final card = tester.getRect(find.byType(AppCard).first);
        expect(card.left, search.left);
        expect(card.top - search.bottom, 12);
        expect(find.text('All Sections'), findsNothing);
        expect(find.byTooltip('Refresh'), findsNothing);
        expect(find.byTooltip('Help'), findsOneWidget);
        await tester.tap(find.byTooltip('Help'));
        await tester.pumpAndSettle();
        expect(find.text('Extra Classes Help'), findsOneWidget);
        expect(find.text('Overlapping Classes'), findsOneWidget);
        expect(
          find.textContaining('both classes stay in your routine'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Local Routine'),
          180,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Local Routine'), findsOneWidget);
        Navigator.of(tester.element(find.text('Local Routine'))).pop();
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Sunday • Monday', findRichText: true),
          matching ? findsNWidgets(2) : findsNothing,
        );
        await tester.tap(find.byTooltip('Add Classes').first);
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(memoryStore.items.single.days, {'SUNDAY', 'MONDAY'});
        expect(find.text('Edit Days'), findsNothing);
        expect(find.text('Remove'), findsNothing);
        expect(find.byTooltip('Remove Classes'), findsOneWidget);
        expect(find.text('All Sections'), findsOneWidget);
        expect(
          tester.getCenter(find.byTooltip('Remove Classes')).dx,
          closeTo(tester.getCenter(find.byTooltip('Add Classes')).dx, 1),
        );
        final addedCard = tester.widget<AppCard>(
          find
              .ancestor(
                of: find.byTooltip('Remove Classes'),
                matching: find.byType(AppCard),
              )
              .first,
        );
        expect(addedCard.isHighlighted, isTrue);
        expect(addedCard.highlightColor, AppPalette.primary);
        expect(section.sectionSchedule.classSchedules, hasLength(2));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'extra classes add and remove directly without editors or conflict messages',
    (tester) async {
      final memoryStore = _MemoryExtras();
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: ExtraClassesPage(
            store: memoryStore,
            semesterSessionId: 1,
            officialSections: [sampleSection(1)],
            isRamadan: false,
            loadSections: () async => [
              sampleSection(1),
              sampleSection(2),
              sampleSection(3, semester: 2),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('EXAMPLE3 Section 01'), findsNothing);
      expect(find.byTooltip('Add Classes'), findsOneWidget);
      await tester.tap(find.byTooltip('Add Classes'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(memoryStore.items.single.days, {'SUNDAY', 'MONDAY'});
      expect(find.text('Edit Days'), findsNothing);
      expect(find.text('Remove'), findsNothing);
      expect(find.byType(AppSelectChip), findsNothing);
      expect(
        find.textContaining(RegExp('clash|conflict', caseSensitive: false)),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Remove Classes'));
      await tester.pumpAndSettle();
      expect(memoryStore.items, isEmpty);
      expect(find.text('All Sections'), findsNothing);
    },
  );

  testWidgets('extra class cards split per-day rooms and show the group', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final split = Section.fromJson({
      ...sampleSection(5).toJson(),
      'sectionName': '01 (BBA)',
      'roomNumber': 'SUN 8:00AM: 07A-08C; MON 9:30AM: 09G-31T',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: ExtraClassesPage(
          store: _MemoryExtras(),
          semesterSessionId: 1,
          officialSections: const [],
          isRamadan: false,
          loadSections: () async => [split],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('EXAMPLE5 (BBA)', findRichText: true),
      findsWidgets,
    );
    expect(find.textContaining('07A-08C', findRichText: true), findsOneWidget);
    expect(find.textContaining('09G-31T', findRichText: true), findsOneWidget);
    expect(find.textContaining('SUN 8:00AM', findRichText: true), findsNothing);
  });

  testWidgets('saved classes can be removed when catalogue loading fails', (
    tester,
  ) async {
    final memoryStore = _MemoryExtras([
      ExtraClass(section: sampleSection(2), days: {'SUNDAY'}),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: ExtraClassesPage(
          store: memoryStore,
          semesterSessionId: 1,
          officialSections: const [],
          isRamadan: false,
          loadSections: () async => throw const SocketException('offline'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove Classes'), findsOneWidget);
    expect(find.text('Could not load sections.'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove Classes'));
    await tester.pumpAndSettle();
    expect(memoryStore.items, isEmpty);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('exam cards color midterms and finals apart from classes', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final (isFinal, color) in [
        (false, AppPalette.info),
        (true, AppPalette.accent),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: ExamCard(
                courseCode: 'EXAMPLE',
                sectionName: '01',
                isHighlighted: true,
                isFinal: isFinal,
              ),
            ),
          ),
        );
        expect(
          tester.widget<AppCard>(find.byType(AppCard)).highlightColor,
          color,
        );
        expect(
          tester.widget<SectionBadge>(find.byType(SectionBadge)).color,
          color,
        );
        expect(color, isNot(AppPalette.primary));
      }
    }
  });

  testWidgets(
    'overlapping extra classes keep both class cards without warnings',
    (tester) async {
      final today = DateTime.now();
      final date = today.add(const Duration(days: 2));
      const weekdays = [
        'MONDAY',
        'TUESDAY',
        'WEDNESDAY',
        'THURSDAY',
        'FRIDAY',
        'SATURDAY',
        'SUNDAY',
      ];
      Section scheduled(int id) => Section.fromJson({
        ...sampleSection(id).toJson(),
        'sectionSchedule': {
          'classStartDate': today
              .subtract(const Duration(days: 1))
              .toIso8601String(),
          'classEndDate': today.add(const Duration(days: 30)).toIso8601String(),
          'classSchedules': [
            {
              'day': weekdays[date.weekday - 1],
              'startTime': '08:00',
              'endTime': '09:20',
            },
          ],
        },
      });
      SharedPreferences.setMockInitialValues({
        'currentSessionSemesterId': '1',
        'student_schedule_v1_1': jsonEncode([scheduled(1).toJson()]),
        'student_semester_sessions_v1': jsonEncode([
          {'semesterSessionId': 1, 'description': 'Example Semester'},
        ]),
        'student_semester_sessions_v1_fetched_at': today.millisecondsSinceEpoch
            .toString(),
        ExtraClassesStore.storageKey: jsonEncode([
          ExtraClass(
            section: scheduled(2),
            days: {weekdays[date.weekday - 1]},
          ).toJson(),
        ]),
      });
      await tester.runAsync(
        () => AppStorage.initialize(cacheDirectory: directory),
      );
      tester.view.physicalSize = const Size(500, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MaterialApp(home: ClassSchedulePage()));
      await tester.pumpAndSettle();
      final cards = tester
          .widgetList<ScheduleEntryCard>(find.byType(ScheduleEntryCard))
          .toList();
      expect(
        cards.map((card) => card.courseCode),
        containsAll(['EXAMPLE1', 'EXAMPLE2']),
      );
      expect(cards.where((card) => card.highlighted), hasLength(1));
      expect(
        find.textContaining(RegExp('clash|conflict', caseSensitive: false)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
