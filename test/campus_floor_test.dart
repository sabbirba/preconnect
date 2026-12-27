import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/model/campus_floor.dart';
import 'package:preconnect/pages/campus_floors.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final floors = CampusFloor.source.decode(
    jsonDecode(File('campus_floors.json').readAsStringSync()),
  )!;
  final rooms = [
    for (final floor in floors)
      for (final room in floor.rooms)
        if (room.code.isNotEmpty) (floor, room),
  ];

  test('every room code is listed once on its own floor', () {
    expect(rooms, hasLength(222));
    expect({for (final (_, room) in rooms) room.code}, hasLength(222));
    for (final (floor, room) in rooms) {
      expect(int.parse(room.code.substring(0, 2)), int.parse(floor.id));
      expect(floor.placeAt(room.bounds.center), room);
    }
  });

  test('every door is on the wall of its room', () {
    for (final (_, room) in rooms) {
      expect(room.doors, isNotEmpty, reason: room.code);
      for (final door in room.doors) {
        final inside = [
          -3.0,
          3.0,
        ].where((step) => room.shape.contains(door.translate(step, 0)));
        expect(inside, hasLength(1), reason: '${room.code} $door');
      }
    }
  });

  test('every room has a route from a lift lobby to its door', () {
    for (final (floor, room) in rooms) {
      final route = floor.routeTo(room);
      expect(route, isNotNull, reason: room.code);
      expect(route!.start, endsWith('Lift Lobby'));
      expect(room.doors, contains(route.points.last), reason: room.code);
      expect(route.metres, inInclusiveRange(5, 200), reason: room.code);
    }
  });

  test('every washroom with an entrance can be reached', () {
    final washrooms = [
      for (final floor in floors)
        for (final room in floor.rooms)
          if (const {'male', 'female'}.contains(room.type) &&
              room.doors.isNotEmpty)
            (floor, room),
    ];
    expect(washrooms, hasLength(50));
    for (final (floor, room) in washrooms) {
      expect(
        floor.routeTo(room),
        isNotNull,
        reason: '${floor.name} ${room.name} ${room.bounds}',
      );
    }
  });

  test('every floor is there and every place with a door can be reached', () {
    expect(floors.map((floor) => floor.id), [
      'B3',
      'B2',
      'B1',
      'G',
      for (var floor = 1; floor <= 13; floor++) '$floor',
    ]);
    final places = {
      for (final floor in floors)
        for (final room in floor.rooms)
          if (room.doors.isNotEmpty) ...{
            '${floor.id} ${room.name}': floor.routeTo(room),
          },
    };
    expect({
      for (final MapEntry(:key, :value) in places.entries)
        if (value == null) key,
    }, isEmpty);
    expect(
      places.keys,
      containsAll([
        '6 Female Prayer Room',
        '6 Male Prayer Room',
        '6 Male Ablution',
        '6 Canteen',
        "6 Girls' Lounge",
        "6 Boys' Lounge",
        '1 Medical Centre',
        '1 Shops, Food and ATM',
      ]),
    );
  });

  test('male and female signs stay clear of the accessible washroom', () {
    for (final floor in floors) {
      final accessible = floor.rooms.where((room) => room.type == 'accessible');
      for (final room in floor.rooms) {
        final area = floor.signAreaOf(room);
        if (room.gender == null) {
          expect(area, room.bounds, reason: room.name);
          continue;
        }
        expect(area.shortestSide, greaterThan(28), reason: room.name);
        expect(
          accessible.any((other) => other.bounds.overlaps(area)),
          isFalse,
          reason: '${floor.name} ${room.name}',
        );
      }
    }
    final sixth = floors.firstWhere((floor) => floor.id == '6');
    expect(
      {for (final room in sixth.rooms) room.name: ?room.gender},
      {
        'Female Prayer Room': 'female',
        'Male Prayer Room': 'male',
        'Male Ablution': 'male',
        'Male Washroom': 'male',
        'Female Washroom': 'female',
        "Boys' Lounge": 'male',
        "Girls' Lounge": 'female',
      },
    );
  });

  test('a route can start from a live position', () {
    for (final (floor, room) in rooms) {
      final lobby = floor.rooms.firstWhere((room) => room.type == 'lobby');
      final route = floor.routeTo(room, at: lobby.bounds.center)!;
      expect(route.start, 'you');
      expect(route.fromLift, isFalse);
      expect(
        route.metres,
        greaterThanOrEqualTo(floor.routeTo(room)!.metres - 5),
        reason: room.code,
      );
    }
  });

  test('a real position lands on the right spot of the map', () {
    for (final floor in floors) {
      final lift = floor.pointAt(23.773144, 90.424744)!;
      expect(floor.placeAt(lift)!.name, 'Lift PL1', reason: floor.name);
      final north = floor.pointAt(23.773144 + 9 / 111000, 90.424744)! - lift;
      expect(north.distance, closeTo(95.4, 1));
      expect(north.dy, lessThan(-94));
    }
    expect(CampusFloor.unitsOf(9), closeTo(95.4, 0.1));
  });

  test('the turns add up to the whole route', () {
    for (final (floor, room) in rooms) {
      final route = floor.routeTo(room)!;
      final steps = CampusFloor.stepsOf(route);
      expect(steps.first.turn, 0, reason: room.code);
      expect(steps.skip(1).every((step) => step.turn != 0), isTrue);
      final total = steps.fold(0, (sum, step) => sum + step.metres);
      expect((route.metres - total).abs(), lessThanOrEqualTo(12));
    }
    final floor = floors.firstWhere((floor) => floor.id == '12');
    final room = floor.rooms.firstWhere((room) => room.code == '12A-11C');
    expect(CampusFloor.stepsOf(floor.routeTo(room)!).map((step) => step.turn), [
      0,
      1,
      -1,
    ]);
  });

  testWidgets('opens a class room, searches and changes floor', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(CampusFloor.source.loadBundled);
    await tester.pumpWidget(
      const MaterialApp(home: CampusFloorsPage(room: '09A-02C')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('09A-02C  Classroom • Block A'), findsOneWidget);
    expect(find.textContaining('m from North Lift Lobby'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'computer lab 9');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('12F-30L  '));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('12F-30L  Computer Lab 9 • Block F'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), '12A-11C');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('12A-11C  ').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('m from South Lift Lobby'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '09A-02C');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('09A-02C  ').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.textContaining('09A-02C'), findsNothing);
    await tester.tap(find.text('G'));
    await tester.pumpAndSettle();
    expect(find.text('Ground Floor'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Female Washrooms'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Female Washrooms'));
    await tester.pumpAndSettle();
    expect(find.text('All'), findsNothing);
    await tester.tap(find.text('Female Washrooms'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Labs'));
    await tester.pumpAndSettle();
    expect(find.text('9th Floor'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('a trip between floors uses lifts that stop on both', () {
    for (final here in floors) {
      for (final goal in floors.where((floor) => floor != here)) {
        final room = goal.rooms
            .where((room) => room.doors.isNotEmpty)
            .firstOrNull;
        if (room == null) continue;
        final northOnly = !here.hasSouthLobby || !goal.hasSouthLobby;
        final next = goal.routeTo(room, northOnly: northOnly)!;
        final isSouth = next.start.startsWith('South');
        if (northOnly) expect(isSouth, isFalse);
        final lift = here.liftLobby(isSouth: isSouth);
        final route = here.routeTo(lift, at: here.bounds.center);
        expect(route, isNotNull, reason: '${here.name} to ${goal.name}');
        expect(route!.points.last, lift.bounds.center);
        expect(here.routeTo(lift), isNull);
      }
    }
  });

  testWidgets('asks for the floor and guides by lift to another floor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    MockStreamHandlerEventSink? sink;
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (call) async => {for (final id in call.arguments as List) id: 1},
      )
      ..setMockStreamHandler(
        const EventChannel('preconnect/position'),
        MockStreamHandler.inline(
          onListen: (_, events) {
            sink = events;
          },
        ),
      );
    addTearDown(
      () => messenger.setMockStreamHandler(
        const EventChannel('preconnect/position'),
        null,
      ),
    );
    await tester.runAsync(CampusFloor.source.loadBundled);
    await tester.pumpWidget(
      const MaterialApp(home: CampusFloorsPage(room: '12A-11C')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('m from South Lift Lobby'), findsOneWidget);

    await tester.tap(find.byTooltip('Compass'));
    await tester.pumpAndSettle();
    expect(find.text('Which Floor Are You On?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('here-3')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Go to North Lift Lobby and take the lift to 12th Floor, then about',
      ),
      findsOneWidget,
    );

    sink!.success({
      'latitude': 23.7729,
      'longitude': 90.424744,
      'accuracy': 6.0,
      'heading': 0.0,
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('m to North Lift Lobby, take'), findsOneWidget);

    await tester.tap(find.text("I'm on 12th Floor"));
    await tester.pumpAndSettle();
    expect(find.textContaining('m from you'), findsOneWidget);
    expect(find.text("I'm on 12th Floor"), findsNothing);

    await tester.tap(find.byTooltip('Compass'));
    await tester.pumpAndSettle();
    expect(find.textContaining('m from South Lift Lobby'), findsOneWidget);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the compass turns and the dot follows live positions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    MockStreamHandlerEventSink? sink;
    var listening = false;
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('preconnect/position'),
      MockStreamHandler.inline(
        onListen: (_, events) {
          sink = events;
          listening = true;
        },
        onCancel: (_) => listening = false,
      ),
    );
    await tester.runAsync(CampusFloor.source.loadBundled);
    await tester.pumpWidget(const MaterialApp(home: CampusFloorsPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Compass'));
    await tester.pumpAndSettle();
    expect(listening, isFalse);
    await tester.tap(find.byKey(const ValueKey('here-G')));
    await tester.pumpAndSettle();
    expect(listening, isTrue);
    for (final heading in [0.0, 90.0, 270.0]) {
      sink!.success({
        'latitude': 23.7729,
        'longitude': 90.424744,
        'accuracy': 6.0,
        'heading': heading,
      });
      await tester.pumpAndSettle();
      final needle = tester.widget<Transform>(
        find.descendant(
          of: find.byTooltip('Compass'),
          matching: find.byType(Transform),
        ),
      );
      final turned = -math.atan2(
        needle.transform.entry(1, 0),
        needle.transform.entry(0, 0),
      );
      expect(math.cos(turned - heading * math.pi / 180), closeTo(1, 1e-6));
      final view = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;
      final ahead = CampusFloor.angleOf(heading);
      final up =
          MatrixUtils.transformPoint(
            view.value,
            Offset(math.sin(ahead), -math.cos(ahead)),
          ) -
          MatrixUtils.transformPoint(view.value, Offset.zero);
      expect(up.dx, closeTo(0, 1e-3));
      expect(up.dy, lessThan(0));
      final ground = floors.firstWhere((floor) => floor.id == 'G');
      final dot = MatrixUtils.transformPoint(
        view.value,
        ground.pointAt(23.7729, 90.424744)!,
      );
      expect(dot.dx, closeTo((390 - 52) / 2, 1));
    }
    await tester.tap(find.byTooltip('Compass'));
    await tester.pumpAndSettle();
    expect(listening, isFalse);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('only rooms on the map can open it', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    expect(
      roomMapAction(context, '10H-38C'),
      campusFloorsEnabled ? isNotNull : isNull,
    );
    expect(roomMapAction(context, 'AN1-01C'), isNull);
    expect(roomMapAction(context, 'Online'), isNull);
    expect(roomMapItem(context, null), isNull);
  });
}
