import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/pages/chat.dart';
import 'package:preconnect/pages/chat_room.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a chat notification opens its room straight from the cache once',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('preconnect_chat_open_'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await tester.runAsync(() async {
        await AppStorage.initialize(cacheDirectory: directory);
        await AppStorage.instance.setString(
          StorageKeys.chatRoomsSnapshot,
          jsonEncode([
            for (final (id, title) in [('r1', 'ACT201'), ('r2', 'CSE110')])
              {
                'id': id,
                'kind': 'course',
                'title': title,
                'active': true,
                'pushTopic': 'chatr_$id',
                'lastMessageAt': 1794200000000,
                'semesterSessionId': 627,
                'memberCount': 2,
                'slowSeconds': 0,
              },
          ]),
        );
      });
      ChatService.instance.rooms.value = const [];

      await tester.pumpWidget(
        const MaterialApp(home: ChatPage(openRoomId: 'r2')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final opened = tester.widgetList<ChatRoomPage>(find.byType(ChatRoomPage));
      expect(opened.map((page) => page.room.id), ['r2']);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
