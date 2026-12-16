import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/alarms.dart';
import 'package:preconnect/tools/app_navigator.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/ios_alarm.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('other platforms never reach the iOS alarm channel', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('preconnect/ios_alarm');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(
      await IosAlarm.set('key', title: 'Title', at: DateTime(2030)),
      isFalse,
    );
    await IosAlarm.cancel('key');
    expect(calls, isEmpty);
  });

  testWidgets(
    'iPhone alarms use AlarmKit, drop stale and unscheduled alarms, hide finished exams and cancel on remove',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('preconnect_alarmkit_'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = <MethodCall>[];
      var allow = true;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('preconnect/ios_alarm');
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'set' => allow,
          'scheduled' => <String>[],
          _ => true,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> settle() async {
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
      }

      final now = DateTime.now();
      Section section(int id, String code, String day, String start) =>
          Section.fromJson({
            'sectionId': id,
            'courseCode': code,
            'sectionName': '0$id',
            'semesterSessionId': 1,
            'sectionSchedule': {
              'classEndDate': now
                  .add(const Duration(days: 30))
                  .toIso8601String(),
              'classSchedules': [
                {'day': day, 'startTime': start, 'endTime': '09:20'},
              ],
            },
          });
      final examDay = now.add(const Duration(days: 5));
      final examAt = DateTime(examDay.year, examDay.month, examDay.day, 14);
      final pastAt = now.subtract(const Duration(days: 2));
      Map<String, Object> exam(String id, String code, DateTime at) => {
        'id': id,
        'type': 'Final',
        'courseCode': code,
        'sectionName': '01',
        'startTime': '14:00',
        'endTime': '16:00',
        'dateTime': at.millisecondsSinceEpoch,
      };
      SharedPreferences.setMockInitialValues({
        'currentSessionSemesterId': '1',
        'alarm_done_DROP101': 'true',
        'alarm_done_exam_final-old': 'true',
        'alarms_snapshot_v1': jsonEncode({
          'sections': [
            section(1, 'CSE101', 'SUNDAY', '08:00').toJson(),
            section(2, 'MID101', 'MONDAY', '00:03').toJson(),
          ],
          'examEntries': [
            exam('final-next', 'EXAM101', examAt),
            exam('final-old', 'OLD101', pastAt),
          ],
          'customSchedules': [],
        }),
      });
      await tester.runAsync(
        () => AppStorage.initialize(cacheDirectory: directory),
      );
      tester.view.physicalSize = const Size(500, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(navigatorKey: AppNavigator.key, home: const AlarmPage()),
      );
      await tester.pumpAndSettle();

      await settle();
      expect(calls.map((call) => call.method), ['cancel', 'scheduled']);
      expect(calls.first.arguments, {'key': 'DROP101'});
      expect(calls.last.arguments, {
        'keys': ['exam_final-old'],
      });
      expect(AppStorage.instance.getBoolSync('alarm_done_DROP101'), isNull);
      expect(
        AppStorage.instance.getBoolSync('alarm_done_exam_final-old'),
        isNull,
      );
      calls.clear();
      expect(find.textContaining('OLD101', findRichText: true), findsNothing);
      expect(find.textContaining('· Done', findRichText: true), findsNothing);
      expect(
        find.textContaining('EXAM101', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Set Alarm', skipOffstage: false), findsNWidgets(3));

      Future<void> tapButton(String label, int index) async {
        final button = find.text(label, skipOffstage: false).at(index);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await settle();
      }

      await tapButton('Set Alarm', 0);
      expect(calls.single.method, 'set');
      expect(calls.single.arguments, {
        'key': 'CSE101',
        'title': 'CSE101 Class Reminder',
        'hour': 7,
        'minute': 55,
        'weekdays': [DateTime.sunday],
      });
      expect(find.text('Alarm set.'), findsOneWidget);
      expect(find.text('Remove', skipOffstage: false), findsOneWidget);

      await tapButton('Set Alarm', 0);
      expect(calls.last.arguments, {
        'key': 'MID101',
        'title': 'MID101 Class Reminder',
        'hour': 23,
        'minute': 58,
        'weekdays': [DateTime.sunday],
      });

      allow = false;
      await tapButton('Set Alarm', 0);
      expect(calls.last.arguments, {
        'key': 'exam_final-next',
        'title': 'EXAM101 Final Reminder',
        'at': examAt
            .subtract(const Duration(minutes: 15))
            .millisecondsSinceEpoch,
      });
      expect(find.text('Could not set the alarm.'), findsOneWidget);
      expect(find.text('Set Alarm', skipOffstage: false), findsOneWidget);
      expect(find.text('Remove', skipOffstage: false), findsNWidgets(2));

      await tapButton('Remove', 0);
      await tester.tap(find.text('Remove', skipOffstage: false).last);
      await settle();
      expect(calls.last.method, 'cancel');
      expect(calls.last.arguments, {'key': 'CSE101'});
      expect(AppStorage.instance.getBoolSync('alarm_done_CSE101'), isNot(true));
      expect(calls.where((call) => call.method == 'set'), hasLength(3));
      await IosAlarm.cancelAll();
      expect(calls.last.method, 'cancelAll');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
