import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/model/advising_phase.dart';
import 'package:preconnect/model/seat_timetable.dart';
import 'package:preconnect/pages/shared_widgets/seat_filters.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/drafts.dart';
import 'package:preconnect/tools/last_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late LastScreen screens;
  late GlobalKey<NavigatorState> navigator;

  Widget? pageFor(String name, String value) => switch (name) {
    'advising' || 'map' => Scaffold(body: Text('$name $value')),
    _ => null,
  };

  Future<void> launch(WidgetTester tester, {Widget? home}) async {
    await tester.pumpWidget(const SizedBox());
    screens = LastScreen.fresh()..pageFor = pageFor;
    navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        navigatorKey: navigator,
        navigatorObservers: [screens],
        home: home ?? const Scaffold(body: Text('Home')),
      ),
    );
    screens.restore();
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String id) async {
    LastScreen.open<void>(
      navigator.currentContext!,
      id,
      Scaffold(body: Text('opened $id')),
    ).ignore();
    await tester.pumpAndSettle();
  }

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('screens_');
    addTearDown(() => directory.delete(recursive: true));
    await AppStorage.initialize(cacheDirectory: directory);
  });

  void check(String name, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(name, (tester) async {
        Drafts.instance
          ..write('screens', '')
          ..write('scroll', '');
        await body(tester);
        await tester.pump(const Duration(milliseconds: 400));
      });

  check('saves at once, so closing fast keeps the screen', (tester) async {
    await launch(tester);
    LastScreen.open<void>(
      navigator.currentContext!,
      'advising',
      const SizedBox(),
    ).ignore();
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    Drafts.instance.reset();
    expect(Drafts.instance.read('screens'), 'advising');
  });

  check('opens the screens that were open when the app closed', (tester) async {
    await launch(tester);
    await open(tester, 'map:09F-15T');
    await open(tester, 'advising');
    await launch(tester);
    expect(find.text('advising '), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('map 09F-15T'), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    await launch(tester);
    expect(find.text('Home'), findsOneWidget);
  });

  check('never saves the page that skips the app lock', (tester) async {
    await launch(tester);
    navigator.currentState!
        .push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(
              name: '/secure_access',
              arguments: 'token',
            ),
            builder: (_) => const Scaffold(body: Text('Hidden')),
          ),
        )
        .ignore();
    await tester.pumpAndSettle();
    expect(Drafts.instance.read('screens'), isEmpty);
    await open(tester, 'advising');
    await launch(tester);
    expect(find.text('advising '), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  check('a page that needs data is opened by its parent, once', (tester) async {
    await launch(tester);
    await open(tester, 'bus:R1');
    await open(tester, 'advising');
    var asked = 0;
    late StateSetter rebuild;
    Widget parent({required bool opens}) => StatefulBuilder(
      builder: (context, setState) {
        rebuild = setState;
        LastScreen.reopen(context, 'bus', (id) {
          asked++;
          if (opens) {
            LastScreen.open<void>(context, 'bus:$id', Text('bus $id')).ignore();
          }
        });
        return const Text('Bus');
      },
    );
    await launch(tester, home: parent(opens: true));
    expect(find.text('advising '), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('bus R1'), findsOneWidget);
    expect(asked, 1);
    await launch(tester, home: parent(opens: false));
    rebuild(() {});
    await tester.pumpAndSettle();
    expect(asked, 2);
  });

  check('opening something else stops the rest from reopening', (tester) async {
    await launch(tester);
    await open(tester, 'bus:R1');
    await launch(tester);
    expect(find.text('Home'), findsOneWidget);
    await open(tester, 'advising');
    expect(Drafts.instance.read('screens'), 'advising');
  });

  check('goes back to the same place in a list, but only at launch', (
    tester,
  ) async {
    Widget list() => screens.keepScroll(
      'exams',
      ListView(children: [for (var i = 0; i < 80; i++) Text('Row $i')]),
    );
    ScrollPosition position() =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position;
    Future<void> show() async {
      await launch(tester);
      navigator.currentState!
          .pushReplacement(
            MaterialPageRoute<void>(builder: (_) => Scaffold(body: list())),
          )
          .ignore();
      await tester.pumpAndSettle();
    }

    await show();
    position().jumpTo(300);
    await tester.pump(const Duration(milliseconds: 400));
    await show();
    expect(position().pixels, 300);
    screens.forget();
    navigator.currentState!
        .pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(key: UniqueKey(), body: list()),
          ),
        )
        .ignore();
    await tester.pumpAndSettle();
    expect(position().pixels, 0);
  });

  test('filters and choices come back the way they were', () {
    const filters = SeatFilters(
      query: 'CSE110',
      availableOnly: true,
      day: 'SUNDAY',
      time: SeatTimetable(startTime: '08:00', endTime: '09:20'),
      hideConflicts: true,
    );
    filters.save('filters');
    expect(SeatFilters.saved('filters'), filters);
    SeatFilters.cleared.save('filters');
    expect(SeatFilters.saved('filters'), SeatFilters.cleared);
    expect(SeatFilters.saved('never saved'), SeatFilters.cleared);
    Drafts.instance.write('phase', AdvisingPhase.phaseTwo.name);
    expect(
      Drafts.instance.choice('phase', AdvisingPhase.values),
      AdvisingPhase.phaseTwo,
    );
    Drafts.instance.write('phase', 'removed in a later version');
    expect(Drafts.instance.choice('phase', AdvisingPhase.values), isNull);
  });
}
