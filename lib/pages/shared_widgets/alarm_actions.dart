import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/android_alarm.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/ios_alarm.dart';
import 'package:preconnect/tools/ramadan.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/time_utils.dart';

bool isAlarmSet(String key) =>
    AppStorage.instance.getBoolSync('alarm_done_$key') == true;

String classAlarmKey(Section section, {required bool isExtra}) {
  final schedule = section.sectionSchedule.classSchedules.firstOrNull;
  return isExtra
      ? 'extra_${section.semesterSessionId}_${section.sectionId}_${schedule?.startTime}_${schedule?.endTime}'
      : section.courseCode;
}

Future<void> setClassAlarm(
  Section section, {
  required bool isExtra,
  required bool isRamadan,
  int minutesBefore = 5,
}) async {
  if (_unavailableOnWeb()) return;
  final schedules = section.sectionSchedule.classSchedules;
  if (schedules.isEmpty) return;
  final parsed = AppTime.parseHourMinute(
    RamadanTiming.adjustRange(
      schedules.first.startTime,
      schedules.first.endTime,
      isRamadan: isRamadan,
    ).startTime,
  );
  if (parsed == null) {
    showAppBanner('Unable to parse class time.');
    return;
  }
  final key = classAlarmKey(section, isExtra: isExtra);
  final name = isExtra
      ? '${section.courseCode} Section ${section.sectionName}'
      : section.courseCode;
  final classTime = DateTime(2025, 1, 2, parsed.$1, parsed.$2);
  final fireAt = classTime.subtract(Duration(minutes: minutesBefore));
  final weekdays = {
    for (final schedule in schedules) ?AppTime.weekdayFromName(schedule.day),
  };
  if (weekdays.isEmpty) return;

  if (defaultTargetPlatform == TargetPlatform.iOS) {
    final shift = fireAt.day.compareTo(classTime.day);
    await _setOnIos(
      key,
      title: '$name Class Reminder',
      hour: fireAt.hour,
      minute: fireAt.minute,
      weekdays: {
        for (final day in weekdays)
          shift == 0 ? day : AppTime.shiftWeekday(day, shift),
      },
    );
    return;
  }
  await _setOnAndroid(
    key,
    at: fireAt,
    message: '$name Class Reminder ($minutesBefore min before)',
    openedMessage: 'Alarm opened in Clock app.',
    days: [for (final day in weekdays) day % 7 + 1],
  );
}

Future<void> setOneTimeAlarm({
  required String key,
  required String title,
  required String label,
  required DateTime startsAt,
  required int minutesBefore,
  required String overMessage,
  List<int>? days,
}) async {
  if (_unavailableOnWeb()) return;
  final fireAt = startsAt.toLocal().subtract(Duration(minutes: minutesBefore));
  if (fireAt.isBefore(DateTime.now())) {
    showAppBanner(overMessage);
    return;
  }
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    await _setOnIos(key, title: title, at: fireAt);
    return;
  }
  await _setOnAndroid(
    key,
    at: fireAt,
    message: '$label ($minutesBefore min before)',
    openedMessage:
        'Alarm opened in Clock app. Please verify the date and time.',
    days: days,
  );
}

Future<void> setExamAlarm({
  required String id,
  required String name,
  required DateTime startsAt,
  int minutesBefore = 15,
}) => setOneTimeAlarm(
  key: 'exam_$id',
  title: '$name Reminder',
  label: '$name Reminder',
  startsAt: startsAt,
  minutesBefore: minutesBefore,
  overMessage: 'This exam is already over.',
);

Future<void> confirmRemoveAlarm(
  BuildContext context,
  String key, {
  required String name,
  String? removedMessage,
}) async {
  final confirmed = await showAppConfirmationWithActionDialog(
    context,
    icon: Icons.delete_outline_rounded,
    title: 'Remove Alarm?',
    message: 'This will remove the set alarm for $name.',
    confirmLabel: 'Remove',
    confirmColor: AppPalette.danger,
    onConfirm: () async {
      await AppStorage.instance.remove('alarm_done_$key');
      await IosAlarm.cancel(key);
    },
  );
  if (!confirmed) return;
  showAppBanner(removedMessage ?? 'Alarm removed for $name.');
  RefreshBus.instance.notify(reason: 'alarms');
}

AppMenuItem alarmMenuItem(
  BuildContext context,
  String key, {
  required String name,
  required VoidCallback onSet,
}) => isAlarmSet(key)
    ? AppMenuItem(
        label: 'Remove Alarm',
        icon: Icons.notifications_off_outlined,
        onSelected: () => confirmRemoveAlarm(context, key, name: name),
      )
    : AppMenuItem(
        label: 'Set Alarm',
        icon: Icons.notifications_none_rounded,
        onSelected: onSet,
      );

bool _unavailableOnWeb() {
  if (!kIsWeb) return false;
  showAppBanner('Alarm setup is not available on web.');
  return true;
}

Future<void> _markSet(String key) async {
  await AppStorage.instance.setBool('alarm_done_$key', true);
  RefreshBus.instance.notify(reason: 'alarms');
}

Future<void> _setOnIos(
  String key, {
  required String title,
  DateTime? at,
  int? hour,
  int? minute,
  Set<int>? weekdays,
}) async {
  if (!await IosAlarm.set(
    key,
    title: title,
    at: at,
    hour: hour,
    minute: minute,
    weekdays: weekdays,
  )) {
    showAppBanner('Unable to set alarm.');
    return;
  }
  showAppBanner('Alarm set.');
  await _markSet(key);
}

Future<void> _setOnAndroid(
  String key, {
  required DateTime at,
  required String message,
  required String openedMessage,
  List<int>? days,
}) async {
  try {
    final opened = await AndroidAlarm.set(
      hour: at.hour,
      minute: at.minute,
      message: message,
      days: days,
    );
    if (!opened) throw Exception('Unable to open alarm on Android.');
    showAppBanner(openedMessage);
    await _markSet(key);
  } catch (_) {
    showAppBanner('Unable to open alarm on Android.');
  }
}
