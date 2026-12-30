import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/model/chat.dart';
import 'package:preconnect/pages/chat_pages.dart';
import 'package:preconnect/pages/lost_found.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

LostFoundPost post({
  String id = 'post1',
  String student = 'student1',
  bool found = false,
  String category = 'Wallet',
  DateTime? when,
  bool resolved = false,
}) => LostFoundPost.fromJson({
  'id': id,
  'student': student,
  'type': found ? 'found' : 'lost',
  'category': category,
  'title': 'Black wallet',
  'when': (when ?? DateTime(2026, 12, 7, 10)).toUtc().toIso8601String(),
  'status': resolved ? 'resolved' : 'open',
  'created': DateTime(2026, 12, 7, 11).toUtc().toIso8601String(),
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cards show the poster name and mark your own posts', () {
    expect(
      posterLabel('MD. SABBIR BIN ABBAS', mine: true),
      'Md. Sabbir Bin Abbas (You)',
    );
    expect(posterLabel('Rafi Ahmed', mine: false), 'Rafi Ahmed');
    expect(posterLabel('', mine: true), 'You');
    expect(posterLabel(' ', mine: false), 'Student');
  });

  test('posts read type, privacy and status from the server', () {
    final found = LostFoundPost.fromJson({
      'id': 'post2',
      'student': 'student2',
      'type': 'found',
      'category': 'Keys',
      'title': 'Key ring',
      'private': true,
      'photos': ['a.jpg'],
      'nowAt': 'With me',
      'when': '2026-12-07 04:00:00.000Z',
      'status': 'open',
      'expand': {
        'student': {'id': 'student2', 'name': 'Rafi Ahmed'},
      },
    });
    expect(found.studentName, 'Rafi Ahmed');
    expect(found.found, isTrue);
    expect(found.isPrivate, isTrue);
    expect(found.photos, ['a.jpg']);
    expect(found.heading, 'Found: Key ring');
    expect(found.when.toUtc(), DateTime.utc(2026, 12, 7, 4));
    final again = LostFoundPost.fromJson(found.toJson());
    expect(again.heading, found.heading);
    expect(again.when, found.when);
    expect(again.studentName, 'Rafi Ahmed');
    expect(post(resolved: true).resolved, isTrue);
  });

  test('a found post matches an open lost post of the same kind', () {
    final lost = post();
    final match = post(id: 'post3', student: 'student2', found: true);
    expect(lostFoundMatches(lost, match), isTrue);
    expect(
      lostFoundMatches(
        lost,
        post(id: 'post4', student: 'student2', found: true, category: 'Keys'),
      ),
      isFalse,
    );
    expect(
      lostFoundMatches(
        lost,
        post(
          id: 'post5',
          student: 'student2',
          found: true,
          when: DateTime(2026, 12, 1),
        ),
      ),
      isFalse,
    );
    expect(lostFoundMatches(lost, post(id: 'post6', found: true)), isFalse);
    expect(
      lostFoundMatches(
        lost,
        post(id: 'post7', student: 'student2', found: true, resolved: true),
      ),
      isFalse,
    );
  });

  testWidgets('Lost & Found sits under the Lounge and opens from the cache', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('preconnect_lost_found_'),
    ))!;
    addTearDown(() => directory.delete(recursive: true));
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await tester.runAsync(() async {
      await AppStorage.initialize(cacheDirectory: directory);
      await AppStorage.instance.setString(
        StorageKeys.chatRoomsSnapshot,
        jsonEncode([
          for (final (id, kind, title) in [
            ('r1', 'lounge', 'Lounge'),
            ('r2', 'direct', 'Lost: Black wallet'),
            ('r3', 'course', 'CSE110'),
            ('r4', 'swap', 'CSE230-02 Swap'),
          ])
            {
              'id': id,
              'kind': kind,
              'title': title,
              'active': true,
              'pushTopic': 'chatr_$id',
              'lastMessageAt': 1794200000000,
              'semesterSessionId': kind == 'course' ? 627 : 0,
              'memberCount': 2,
              'slowSeconds': 0,
            },
        ]),
      );
      await AppStorage.instance.setString(
        StorageKeys.lostFoundPosts,
        jsonEncode([
          {
            'id': 'post1',
            'student': 'student2',
            'type': 'found',
            'category': 'Keys',
            'studentName': 'Rafi Ahmed',
            'title': 'Key ring',
            'place': 'UB10101',
            'when': '2026-12-07 04:00:00.000Z',
            'status': 'open',
            'created': '2026-12-07 05:00:00.000Z',
          },
        ]),
      );
    });
    ChatService.instance.rooms.value = const [];

    await tester.pumpWidget(const MaterialApp(home: ChatPageLoader()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final lounge = tester.getTopLeft(find.text('Lounge').last).dy;
    final board = tester.getTopLeft(find.text('Lost & Found')).dy;
    expect(board, greaterThan(lounge));
    expect(find.text('Found: Key ring'), findsOneWidget);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Lost: Black wallet'), findsOneWidget);
    expect(find.text('Swaps'), findsOneWidget);
    expect(find.text('CSE230-02'), findsOneWidget);
    expect(find.text('CSE230-02 Swap'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Messages')).dy,
      lessThan(tester.getTopLeft(find.text('Courses')).dy),
    );

    await tester.longPress(find.text('Lost: Black wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Chat?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Chat?'), findsNothing);
    expect(find.text('Lost: Black wallet'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-r2')), findsOneWidget);

    await tester.tap(find.text('Lost & Found'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LostFoundPage), findsOneWidget);
    expect(find.text('Key ring'), findsOneWidget);
    expect(find.text('Rafi Ahmed'), findsOneWidget);
    expect(find.text('Message'), findsOneWidget);

    await tester.tap(find.byTooltip('Report'));
    await tester.pumpAndSettle();
    expect(find.text('Report Post'), findsOneWidget);
    final send = find.widgetWithText(AppActionButton, 'Report');
    expect(tester.widget<AppActionButton>(send).onPressed, isNull);
    await tester.enterText(
      find.byType(TextField).last,
      'Not a real item. ' * 7,
    );
    await tester.pump();
    expect(tester.widget<AppActionButton>(send).onPressed, isNotNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
