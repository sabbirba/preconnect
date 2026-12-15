import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:intl/intl.dart';
import 'package:preconnect/api/exam_map.dart';
import 'package:preconnect/api/extra_classes.dart';
import 'package:preconnect/model/extra_class.dart';
import 'package:preconnect/tools/exam_visibility.dart';
import 'package:preconnect/tools/ios_alarm.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/api/custom_schedules.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/model/custom_schedule.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/pages/shared_widgets/scroll_helper.dart';
import 'package:preconnect/pages/shared_widgets/exam_filter.dart';
import 'package:preconnect/pages/shared_widgets/entry_card.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/pages/custom_sections/schedules_shared.dart';
import 'package:preconnect/api/profile.dart';
import 'package:preconnect/tools/snapshot_store.dart';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/pages/shared_widgets/online_guard.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/ramadan.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/android_alarm.dart';
import 'package:preconnect/pages/shared_widgets/exam_card.dart';

part 'alarm_sections/alarm_models.dart';

class AlarmPage extends StatefulWidget {
  const AlarmPage({super.key});

  static Future<void> preload() async {
    await _AlarmPageState.preloadData();
  }

  @override
  State<AlarmPage> createState() => _AlarmPageState();
}

class _AlarmPageState extends State<AlarmPage>
    with RefreshBusState, CachedPageState<AlarmPage, _AlarmData> {
  static final CachedPageController<_AlarmData> cache =
      CachedPageController<_AlarmData>(
        ({bool forceRefresh = false}) =>
            _loadAlarmData(forceRefresh: forceRefresh),
      );

  @override
  CachedPageController<_AlarmData> get pageCache => cache;

  final ScrollController _scrollController = ScrollController();
  late final HighlightScrollCoordinator _highlightScroll =
      HighlightScrollCoordinator(scrollController: _scrollController);
  final Map<String, int> _minutesBefore = {};
  List<Section>? _courseOptionsForSections;
  List<CustomSchedulesCourseOption>? _courseOptionsCache;

  List<ExtraClass> _extras = [];
  int? _extraSemesterId;
  String? _extraError;
  bool _isRefreshing = false;

  Future<void> _loadExtras() async {
    try {
      final (extras, semesterId) = await (
        ExtraClassesStore().load(),
        resolveCurrentSessionSemesterId(),
      ).all;
      if (!mounted) return;
      setState(() {
        _extras = extras;
        _extraSemesterId = semesterId;
        _extraError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _extraError = 'Could not load extra classes. Refresh to retry.',
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    latestData = cache.value ?? _loadAlarmDataSync();
    if (latestData != null) {
      cache.value = latestData;
    }
    pageFuture = latestData == null
        ? _fetchSchedule()
        : Future<_AlarmData>.value(latestData!);
    cache.addListener(onCacheUpdated);
    bindRefreshBus(_onRefreshSignal);
    unawaited(_loadAndSync());
  }

  Future<void> _loadAndSync() async {
    final extras = _loadExtras();
    await _warmAndBind();
    await extras;
    await _syncAlarms();
  }

  Set<String>? _liveClassKeys() {
    final official = latestData?.sections ?? const <Section>[];
    if (official.isEmpty || _extraError != null) return null;
    final overrides = latestData?.examOverrides ?? const {};
    bool finished(Section section, bool isOfficial) =>
        CourseSectionExamFilter.isFinishedAfterFinalExam(
          section: section,
          overrides: isOfficial ? overrides : const {},
        );
    final officialIds = official.map((section) => section.sectionId).toSet();
    final semesterId =
        _extraSemesterId ?? official.firstOrNull?.semesterSessionId;
    return {
      for (final section in official)
        if (!finished(section, true)) section.courseCode,
      for (final extra in _extras)
        if (extra.section.semesterSessionId == semesterId &&
            !officialIds.contains(extra.section.sectionId) &&
            !finished(extra.selectedSection, false))
          'extra_${extra.selectedSection.semesterSessionId}_${extra.selectedSection.sectionId}_',
    };
  }

  Future<void> _syncAlarms() async {
    const prefix = 'alarm_done_';
    final keys = [
      for (final key in AppStorage.instance.keysSync())
        if (key.startsWith(prefix)) key.substring(prefix.length),
    ];
    if (keys.isEmpty) return;
    final live = _liveClassKeys();
    bool isStale(String key) {
      if (live == null) return false;
      if (key.startsWith('extra_')) {
        return !live.any((prefix) => key.startsWith(prefix));
      }
      return !const ['exam_', 'custom_', 'advising_'].any(key.startsWith) &&
          !live.contains(key);
    }

    final stale = keys.where(isStale).toSet();
    for (final key in stale) {
      await IosAlarm.cancel(key);
    }
    final scheduled = await IosAlarm.scheduled(
      keys.where((key) => !stale.contains(key)),
    );
    final remove = {
      ...stale,
      if (scheduled != null)
        ...keys.where(
          (key) => !stale.contains(key) && !scheduled.contains(key),
        ),
    };
    if (remove.isEmpty) return;
    for (final key in remove) {
      await AppStorage.instance.remove('$prefix$key');
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    unbindRefreshBus(_onRefreshSignal);
    _scrollController.dispose();
    super.dispose();
  }

  void _onRefreshSignal() {
    if (!mounted || isRefreshingFrom('alarms')) return;
    if (isRefreshingFrom('extra_classes')) {
      unawaited(_loadExtras());
      return;
    }
    if (isRefreshingFromAny(RefreshBus.outsideSchedules)) return;
    unawaited(_handleRefresh(notify: false));
  }

  Future<void> _warmAndBind() async {
    final data = await preloadData();
    showData(data);
  }

  static Future<_AlarmData> preloadData({bool forceRefresh = false}) async {
    return cache.load(forceRefresh: forceRefresh);
  }

  Future<_AlarmData> _fetchSchedule({bool forceRefresh = false}) async {
    return preloadData(forceRefresh: forceRefresh);
  }

  static _AlarmData? _loadAlarmDataSync() {
    try {
      final raw = AppStorage.instance.getStringSync(StorageKeys.alarmsSnapshot);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return _decodeAlarmDataSnapshot(decoded.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  static Future<_AlarmData> _loadAlarmData({bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = await JsonSnapshotStore.read<_AlarmData>(
        key: StorageKeys.alarmsSnapshot,
        decode: _decodeAlarmDataSnapshot,
      );
      if (cached != null) {
        return cached;
      }
    }
    final advisingFuture = AdvisingService().getAdvisingInfo(
      fromFetch: forceRefresh,
    );
    final ramadanFuture = RamadanTiming.isRamadan(forceRefresh: forceRefresh);
    final customSchedulesFuture = CustomSchedulesService()
        .getItems(forceRefresh: forceRefresh)
        .catchError((e) => const <CustomSchedule>[]);
    final semesterSessionId = await resolveCurrentSessionSemesterIdWithRetry();
    final customSchedules = await customSchedulesFuture;
    if (semesterSessionId == null) {
      final isRamadan = await ramadanFuture;
      final advisingInfo = await advisingFuture;
      return _AlarmData(
        sections: const [],
        examEntries: const <_ExamAlarmEntry>[],
        isRamadan: isRamadan,
        customSchedules: customSchedules,
        advisingInfo: advisingInfo,
      );
    }
    final sections = await ScheduleService().getUnifiedStudentSchedule(
      semesterSessionId: semesterSessionId,
      forceRefresh: forceRefresh,
    );
    final overrides = await ExamScheduleService().getOverridesForSections(
      sections,
      forceRefresh: forceRefresh,
    );
    final examEntries = _buildExamEntries(sections, overrides);
    final isRamadan = await ramadanFuture;
    final advisingInfo = await advisingFuture;
    final data = _AlarmData(
      sections: sections,
      examEntries: examEntries,
      isRamadan: isRamadan,
      customSchedules: customSchedules,
      advisingInfo: advisingInfo,
      examOverrides: overrides,
    );
    cache.value = data;
    await _writeSnapshot(data);
    return data;
  }

  static Future<void> _writeSnapshot(_AlarmData data) {
    return JsonSnapshotStore.write(
      key: StorageKeys.alarmsSnapshot,
      value: _alarmSnapshotPayload(data),
    );
  }

  static _AlarmData? _decodeAlarmDataSnapshot(Map<String, dynamic> decoded) {
    final sectionsRaw = decoded['sections'];
    final examsRaw = decoded['examEntries'];
    final isRamadan = decoded['isRamadan'] == true;
    final customRaw = decoded['customSchedules'];
    final advisingRaw = decoded['advisingInfo'];
    final advisingInfo = advisingRaw is Map
        ? advisingRaw.map((k, v) => MapEntry('$k', v?.toString()))
        : null;
    if (sectionsRaw is! List || examsRaw is! List) return null;
    final sections = sectionsRaw
        .whereType<Map>()
        .map((entry) => Section.fromJson(entry.cast<String, dynamic>()))
        .toList(growable: false);
    final examEntries = examsRaw
        .whereType<Map>()
        .map((entry) => _ExamAlarmEntry.fromJson(entry.cast<String, dynamic>()))
        .toList(growable: false);
    final customSchedules = customRaw is List
        ? customRaw
              .whereType<Map>()
              .map(
                (entry) =>
                    CustomSchedule.fromJson(entry.cast<String, dynamic>()),
              )
              .toList(growable: false)
        : const <CustomSchedule>[];
    return _AlarmData(
      sections: sections,
      examEntries: examEntries,
      isRamadan: isRamadan,
      customSchedules: customSchedules,
      advisingInfo: advisingInfo,
    );
  }

  static Map<String, dynamic> _alarmSnapshotPayload(_AlarmData data) {
    return <String, dynamic>{
      'sections': data.sections.map((section) => section.toJson()).toList(),
      'examEntries': data.examEntries.map((entry) => entry.toJson()).toList(),
      'isRamadan': data.isRamadan,
      'customSchedules': data.customSchedules
          .map((item) => item.toJson())
          .toList(),
      'advisingInfo': data.advisingInfo,
    };
  }

  static List<_ExamAlarmEntry> _buildExamEntries(
    List<Section> sections,
    Map<String, ExamScheduleOverride> overrides,
  ) {
    final service = ExamScheduleService();
    final items = <_ExamAlarmEntry>[];
    for (final section in sections) {
      final resolved = service.resolveSection(
        section: section,
        overrides: overrides,
      );
      for (final slot in resolved.slots) {
        final at = AppTime.parseDateTime(slot.date, slot.startTime);
        if (at == null) continue;
        items.add(
          _ExamAlarmEntry(
            id: '${section.sectionId}-${slot.isFinal ? 'final' : 'mid'}',
            type: slot.type,
            courseCode: section.courseCode,
            sectionName: section.sectionName,
            roomNumber: slot.room ?? '',
            faculties: section.faculties,
            consumedSeat: section.consumedSeat,
            startTime: slot.startTime,
            endTime: slot.endTime,
            dateTime: at,
          ),
        );
      }
    }
    items.sort((a, b) {
      return ExamSorting.compareExamEntries(
        (a.type, a.dateTime, a.courseCode, a.sectionName),
        (b.type, b.dateTime, b.courseCode, b.sectionName),
      );
    });
    return items;
  }

  String? _resolveHighlightedExamKey(List<_ExamAlarmEntry> exams) {
    final now = DateTime.now();
    DateTime? nextExamTime;
    String? nextExamKey;

    for (final exam in exams) {
      final startTime = exam.dateTime;
      final endTime = exam.endDateTime ?? startTime;
      if (ExamVisibility.isWithinReminderWindow(
        startTime,
        end: endTime,
        now: now,
      )) {
        final effectiveTime = startTime.isAfter(now) ? startTime : now;
        if (nextExamTime == null || effectiveTime.isBefore(nextExamTime)) {
          nextExamTime = effectiveTime;
          nextExamKey = exam.id;
        }
      }
    }

    return nextExamKey;
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      await _handleRefresh();
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _handleRefresh({bool notify = true}) async {
    await _loadExtras();
    if (!mounted) return;
    if (!await ensureOnline(notify: notify)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      latestData = latestData ?? cache.value;
      pageFuture = preloadData(forceRefresh: true);
    });
    final data = await pageFuture;
    if (mounted) {
      setState(() {
        latestData = data;
      });
    }
  }

  bool _alarmUnavailableOnWeb() {
    if (!kIsWeb) return false;
    showAppBanner('Alarm setup is not available on web.');
    return true;
  }

  Future<void> _markAlarmDone(String alarmKey) async {
    await AppStorage.instance.setBool('alarm_done_$alarmKey', true);
    if (mounted) setState(() {});
    RefreshBus.instance.notify(reason: 'alarms');
  }

  Future<void> _setIosAlarm(
    String alarmKey, {
    required String title,
    DateTime? at,
    int? hour,
    int? minute,
    Set<int>? weekdays,
  }) async {
    if (!await IosAlarm.set(
      alarmKey,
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
    await _markAlarmDone(alarmKey);
  }

  Future<void> _openAndroidAlarm(
    BuildContext context, {
    required int hour,
    required int minute,
    required String message,
    required String alarmKey,
    required String openedMessage,
    List<int>? days,
  }) async {
    try {
      final opened = await AndroidAlarm.set(
        hour: hour,
        minute: minute,
        message: message,
        days: days,
      );
      if (opened != true) throw Exception('Unable to open alarm on Android.');
      if (!context.mounted) return;
      showAppBanner(openedMessage);
      await _markAlarmDone(alarmKey);
    } catch (_) {
      showAppBanner('Unable to open alarm on Android.');
    }
  }

  Future<void> _setAlarm(
    BuildContext context,
    List<String> days,
    String startTime,
    String courseCode,
    int minutesBefore, {
    required String alarmKey,
  }) async {
    if (_alarmUnavailableOnWeb()) return;
    final parsed = AppTime.parseHourMinute(startTime);
    if (parsed == null) {
      showAppBanner('Unable to parse class time.');
      return;
    }
    final classTime = DateTime(2025, 1, 2, parsed.$1, parsed.$2);
    final adjusted = classTime.subtract(Duration(minutes: minutesBefore));
    final dayShift = adjusted.day.compareTo(classTime.day);
    final message = '$courseCode Class Reminder ($minutesBefore min before)';

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final weekdays = _mapWeekdays(days, shift: dayShift);
      if (weekdays.isEmpty) return;
      await _setIosAlarm(
        alarmKey,
        title: '$courseCode Class Reminder',
        hour: adjusted.hour,
        minute: adjusted.minute,
        weekdays: weekdays,
      );
      return;
    }

    await _openAndroidAlarm(
      context,
      hour: adjusted.hour,
      minute: adjusted.minute,
      message: message,
      alarmKey: alarmKey,
      openedMessage: 'Alarm opened in Clock app.',
      days: [
        for (final day in days)
          if (AppTime.weekdayFromName(day) case final weekday?) weekday % 7 + 1,
      ],
    );
  }

  Future<void> _setOneTimeAlarm(
    BuildContext context, {
    required String alarmKey,
    required String title,
    required String label,
    required DateTime fireAt,
    required int minutesBefore,
    required String overMessage,
    List<int>? days,
  }) async {
    if (_alarmUnavailableOnWeb()) return;
    if (fireAt.isBefore(DateTime.now())) {
      showAppBanner(overMessage);
      return;
    }
    final description = '$label ($minutesBefore min before)';
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await _setIosAlarm(alarmKey, title: title, at: fireAt);
      return;
    }
    await _openAndroidAlarm(
      context,
      hour: fireAt.hour,
      minute: fireAt.minute,
      message: description,
      alarmKey: alarmKey,
      openedMessage:
          'Alarm opened in Clock app. Please verify the date and time.',
      days: days,
    );
  }

  Set<int> _mapWeekdays(List<String> days, {int shift = 0}) {
    final mapped = days.map(AppTime.weekdayFromName).whereType<int>().toSet();
    if (shift == 0) return mapped;
    return mapped.map((day) => AppTime.shiftWeekday(day, shift)).toSet();
  }

  List<CustomSchedulesCourseOption> _courseOptionsFor(List<Section> sections) {
    final cached = _courseOptionsCache;
    if (cached != null && identical(_courseOptionsForSections, sections)) {
      return cached;
    }
    final courseOptions = courseOptionsFromSections(sections);
    _courseOptionsForSections = sections;
    _courseOptionsCache = courseOptions;
    return courseOptions;
  }

  bool _isAdvisingActive(Map<String, String?>? advisingInfo) {
    if (advisingInfo == null) return false;
    final startDate = DateTime.tryParse(
      advisingInfo['advisingStartDate'] ?? '',
    );
    final endDate = DateTime.tryParse(advisingInfo['advisingEndDate'] ?? '');
    if (startDate == null || endDate == null) return false;
    return !DateTime.now().isAfter(endDate);
  }

  bool _isAlarmDone(String alarmKey) =>
      AppStorage.instance.getBoolSync('alarm_done_$alarmKey') == true;

  Widget _alarmTitleRow(
    BuildContext context, {
    required Widget badge,
    required String title,
    required String subtitle,
    bool isDone = false,
  }) {
    return Row(
      children: [
        badge,
        const Gap(12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: title),
                    if (isDone)
                      TextSpan(
                        text: ' · Done',
                        style: TextStyle(
                          color: AppPalette.textSecondary(context),
                        ),
                      ),
                  ],
                ),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const Gap(2),
              Text(
                subtitle,
                style: TextStyle(
                  color: AppPalette.textPrimary(context),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _alarmChips(
    BuildContext context,
    List<String> labels, {
    bool singleLine = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: 52),
      child: Text(
        labels.where((label) => label.trim().isNotEmpty).join(' · '),
        maxLines: singleLine ? 1 : null,
        overflow: singleLine ? TextOverflow.ellipsis : null,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppPalette.textSecondary(context),
        ),
      ),
    );
  }

  Widget _minutesStepper(BuildContext context, String alarmKey) {
    return Builder(builder: (context) => _stepper(context, alarmKey));
  }

  Widget _stepper(BuildContext context, String alarmKey) {
    final glass = AppGlass.enabled;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: glass ? AppGlass.fill(context) : null,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: glass
              ? AppGlass.rim(context)
              : AppPalette.textSecondary(context).withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        children: [
          _minutesStepButton(
            Icons.remove,
            enabled: _minutesBefore[alarmKey]! > 5,
            () {
              if (_minutesBefore[alarmKey]! > 5) {
                _minutesBefore[alarmKey] = _minutesBefore[alarmKey]! - 5;
              }
            },
          ),
          Expanded(
            child: Center(
              child: Text(
                '${_minutesBefore[alarmKey]} min before',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppPalette.textPrimary(context),
                ),
              ),
            ),
          ),
          _minutesStepButton(Icons.add, () {
            _minutesBefore[alarmKey] = _minutesBefore[alarmKey]! + 5;
          }),
        ],
      ),
    );
  }

  Widget _minutesStepButton(
    IconData icon,
    VoidCallback change, {
    bool enabled = true,
  }) {
    return InkWell(
      onTap: enabled ? () => setState(change) : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(6),
        child: AppIcon(
          icon,
          size: 18,
          color: enabled
              ? AppPalette.primary
              : AppPalette.textSecondary(context).withValues(alpha: 0.4),
        ),
      ),
    );
  }

  Widget _alarmButton(
    BuildContext context, {
    required String alarmKey,
    required String name,
    required Future<void> Function() onSet,
    String? removedMessage,
  }) {
    final isDone = _isAlarmDone(alarmKey);
    return SizedBox(
      width: double.infinity,
      child: AppActionButton(
        onPressed: () async {
          if (!isDone) return onSet();
          final confirmed = await showAppConfirmationWithActionDialog(
            context,
            icon: Icons.delete_outline_rounded,
            title: 'Remove Alarm?',
            message: 'This will remove the set alarm for $name.',
            confirmLabel: 'Remove',
            confirmColor: AppPalette.danger,
            onConfirm: () async {
              await AppStorage.instance.remove('alarm_done_$alarmKey');
              await IosAlarm.cancel(alarmKey);
            },
          );
          if (!confirmed || !context.mounted) return;
          showAppBanner(removedMessage ?? 'Alarm removed for $name.');
          setState(() {});
        },
        icon: isDone
            ? Icons.delete_outline_rounded
            : Icons.notifications_outlined,
        label: isDone ? 'Remove' : 'Set Alarm',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: 'Alarms',
      subtitle: 'Class & Exam',
      icon: Icons.alarm_outlined,
      actions: [
        AppRefreshButton(onPressed: () => _refresh(), isLoading: _isRefreshing),
      ],
      body: FutureBuilder<_AlarmData>(
        future: pageFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError && latestData == null) {
            return buildRefreshErrorState(
              onRefresh: _handleRefresh,
              error: snapshot.error,
            );
          }

          final data = latestData ?? snapshot.data;
          if (snapshot.connectionState == ConnectionState.waiting &&
              data == null) {
            return buildRefreshLoadingState(onRefresh: _handleRefresh);
          }
          final official = data?.sections ?? const <Section>[];
          final officialIds = official
              .map((section) => section.sectionId)
              .toSet();
          final semesterId =
              _extraSemesterId ?? official.firstOrNull?.semesterSessionId;
          final sections = [...official];
          final selectedExtras = _extras
              .where(
                (extra) =>
                    extra.section.semesterSessionId == semesterId &&
                    !officialIds.contains(extra.section.sectionId),
              )
              .map((extra) => extra.selectedSection)
              .toList();
          for (final selected in selectedExtras) {
            final groups = <(Object, Object), List<ClassSchedule>>{};
            for (final meeting in selected.sectionSchedule.classSchedules) {
              groups
                  .putIfAbsent((
                    AppTime.parseTime(meeting.startTime) ?? meeting.startTime,
                    AppTime.parseTime(meeting.endTime) ?? meeting.endTime,
                  ), () => [])
                  .add(meeting);
            }
            for (final meetings in groups.values) {
              sections.add(
                Section.fromJson({
                  ...selected.toJson(),
                  'roomNumber': roomsForDays(
                    selected.roomNumber,
                    meetings.map((meeting) => meeting.day),
                  ),
                  'sectionSchedule': {
                    ...selected.sectionSchedule.toJson(),
                    'classSchedules': meetings
                        .map((meeting) => meeting.toJson())
                        .toList(),
                  },
                }),
              );
            }
          }
          final exams = data?.examEntries ?? const <_ExamAlarmEntry>[];
          final custom = data?.customSchedules ?? const <CustomSchedule>[];
          final isRamadan = data?.isRamadan ?? false;
          final courseOptions = _courseOptionsFor([
            ...official,
            ...selectedExtras,
          ]);
          final advisingInfo = data?.advisingInfo;
          final advisingActive = _isAdvisingActive(advisingInfo);

          final advisingEndDate = advisingInfo != null
              ? DateTime.tryParse(advisingInfo['advisingEndDate'] ?? '')
              : null;
          final advisingIsPassed =
              advisingEndDate != null &&
              advisingEndDate.isBefore(DateTime.now());
          final showAdvisingSingle = advisingActive;

          final now = DateTime.now();
          bool customPassed(CustomSchedule item) => item.endTime != null
              ? item.endTime!.isBefore(now)
              : item.startTime.isBefore(now);
          bool sectionFinished(Section section) =>
              CourseSectionExamFilter.isFinishedAfterFinalExam(
                section: section,
                overrides: officialIds.contains(section.sectionId)
                    ? data?.examOverrides ?? const {}
                    : const {},
              );
          final filteredCustom = [
            ...custom.where((item) => !customPassed(item)),
            ...custom.where(customPassed),
          ];
          final filteredExams = exams.where((exam) => !exam.isPassed).toList();
          int weeklyRank(Section section) {
            var best = 1 << 30;
            for (final meeting in section.sectionSchedule.classSchedules) {
              final day = AppTime.weekdayFromName(meeting.day);
              final start = AppTime.toMinutes(meeting.startTime);
              if (day == null || start == null) continue;
              final rank = (day % DateTime.daysPerWeek) * 1440 + start;
              if (rank < best) best = rank;
            }
            return best;
          }

          sections.sort((a, b) {
            final byTime = weeklyRank(a).compareTo(weeklyRank(b));
            return byTime != 0
                ? byTime
                : compareNaturalText(a.courseCode, b.courseCode);
          });
          final filteredSections = [
            ...sections.where((section) => !sectionFinished(section)),
            ...sections.where(sectionFinished),
          ];

          if (!showAdvisingSingle &&
              filteredCustom.isEmpty &&
              filteredSections.isEmpty &&
              filteredExams.isEmpty) {
            if (_extraError != null) {
              return buildRefreshErrorState(
                onRefresh: _handleRefresh,
                error: _extraError,
              );
            }
            if (sections.isEmpty &&
                exams.isEmpty &&
                custom.isEmpty &&
                !advisingActive) {
              return buildRefreshEmptyState(
                onRefresh: _handleRefresh,
                message: 'No class, exam, or personal event found',
              );
            }
            return buildRefreshEmptyState(
              onRefresh: _handleRefresh,
              message: 'No active alarm',
            );
          }

          final highlightedExamKey = _resolveHighlightedExamKey(filteredExams);
          _highlightScroll.clearHighlightKey();

          final highlightedIndex = highlightedExamKey == null
              ? -1
              : filteredExams.indexWhere(
                  (exam) => exam.id == highlightedExamKey,
                );
          final itemCount =
              (showAdvisingSingle ? 1 : 0) +
              filteredCustom.length +
              filteredSections.length +
              filteredExams.length +
              1;
          final children = List<Widget>.generate(itemCount, (index) {
            if (showAdvisingSingle && index == 0) {
              final info = advisingInfo!;
              final startDate = DateTime.tryParse(
                info['advisingStartDate'] ?? '',
              );
              final endDate = DateTime.tryParse(info['advisingEndDate'] ?? '');
              if (startDate != null && endDate != null) {
                final title = AdvisingService.title(info);
                final subtitle = formatDateTimeRange(startDate, endDate);
                final alarmKey = 'advising_${startDate.millisecondsSinceEpoch}';
                _minutesBefore.putIfAbsent(alarmKey, () => 15);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _alarmTitleRow(
                          context,
                          badge: const SectionBadge(
                            label: 'AD',
                            color: AppPalette.primary,
                          ),
                          title: title,
                          subtitle: subtitle,
                          isDone: advisingIsPassed,
                        ),
                        const Gap(12),
                        _minutesStepper(context, alarmKey),
                        const Gap(12),
                        _alarmButton(
                          context,
                          alarmKey: alarmKey,
                          name: title,
                          removedMessage: 'Alarm removed.',
                          onSet: () => _setOneTimeAlarm(
                            context,
                            alarmKey: alarmKey,
                            title: title,
                            label: '$title Reminder',
                            fireAt: startDate.subtract(
                              Duration(minutes: _minutesBefore[alarmKey]!),
                            ),
                            minutesBefore: _minutesBefore[alarmKey]!,
                            overMessage: 'This event is already over.',
                            days: const <int>[],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
            }

            final valIndex = showAdvisingSingle ? index - 1 : index;
            if (valIndex ==
                filteredCustom.length +
                    filteredSections.length +
                    filteredExams.length) {
              return const Padding(padding: EdgeInsets.only(top: 12));
            }

            if (valIndex < filteredCustom.length) {
              final item = filteredCustom[valIndex];
              final alarmKey = 'custom_${item.itemId}';
              _minutesBefore.putIfAbsent(alarmKey, () => 15);
              final startTime = item.startTime.toLocal();
              final endTime = item.endTime?.toLocal();
              final subtitle = endTime == null
                  ? DateFormat('hh:mm a').format(startTime)
                  : '${DateFormat('hh:mm a').format(startTime)} - ${DateFormat('hh:mm a').format(endTime)}';
              final dateStr = formatDateTimeLabel(item.startTime);

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _alarmTitleRow(
                        context,
                        badge: SectionBadge(
                          label: personalSchedulesSectionBadgeLabel(
                            item,
                            courseOptions,
                          ),
                          color: AppPalette.primary,
                        ),
                        title: item.title,
                        subtitle: subtitle,
                        isDone: customPassed(item),
                      ),
                      const Gap(12),
                      _alarmChips(context, [dateStr]),
                      if (item.notes.trim().isNotEmpty) ...[
                        const Gap(8),
                        Text(
                          item.notes.trim(),
                          style: TextStyle(
                            fontSize: 12,
                            color: AppPalette.textSecondary(context),
                          ),
                        ),
                      ],
                      const Gap(12),
                      _minutesStepper(context, alarmKey),
                      const Gap(12),
                      _alarmButton(
                        context,
                        alarmKey: alarmKey,
                        name: item.title,
                        onSet: () => _setOneTimeAlarm(
                          context,
                          alarmKey: alarmKey,
                          title: item.title,
                          label: '${item.title} Reminder',
                          fireAt: item.startTime.subtract(
                            Duration(minutes: _minutesBefore[alarmKey]!),
                          ),
                          minutesBefore: _minutesBefore[alarmKey]!,
                          overMessage: 'This event is already over.',
                          days: const <int>[],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            final offsetIndex = valIndex - filteredCustom.length;
            if (offsetIndex >= filteredSections.length &&
                filteredExams.isNotEmpty) {
              final examIndex = offsetIndex - filteredSections.length;
              final exam = filteredExams[examIndex];
              final alarmKey = 'exam_${exam.id}';
              _minutesBefore.putIfAbsent(alarmKey, () => 15);
              final isHighlighted = highlightedExamKey == exam.id;
              if (isHighlighted) {
                _highlightScroll.markHighlighted(true);
              }
              return Padding(
                key: isHighlighted ? _highlightScroll.highlightKey : null,
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppCard(
                      isHighlighted: isHighlighted,
                      highlightColor: AppPalette.primary,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SectionBadge(
                                label: formatSectionBadge(exam.sectionName),
                                color: ExamCard.typeColor(
                                  isFinal: exam.type == 'Final',
                                ),
                              ),
                              const Gap(12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: exam.courseCode.trim(),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          TextSpan(
                                            text: ' ${exam.type}',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: ExamCard.typeColor(
                                                isFinal: exam.type == 'Final',
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Gap(6),
                                    Text(
                                      formatTimeRange(
                                        exam.startTime,
                                        exam.endTime,
                                      ),
                                      style: TextStyle(
                                        color: AppPalette.textPrimary(context),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Gap(8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    exam.roomNumber.trim().isEmpty
                                        ? 'TBA'
                                        : exam.roomNumber,
                                    style: TextStyle(
                                      color: AppPalette.textPrimary(context),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (exam.faculties.trim().isNotEmpty ||
                                      exam.consumedSeat > 0) ...[
                                    const Gap(2),
                                    Text.rich(
                                      TextSpan(
                                        children: [
                                          if (exam.faculties.trim().isNotEmpty)
                                            TextSpan(
                                              text: exam.faculties.trim(),
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: AppPalette.textPrimary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                          if (exam.consumedSeat > 0)
                                            TextSpan(
                                              text:
                                                  '${exam.faculties.trim().isEmpty ? '' : ' '}(${exam.consumedSeat})',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: AppPalette.textSecondary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      textAlign: TextAlign.right,
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          const Gap(12),
                          _alarmChips(context, [
                            AppTime.formatLongDate(exam.dateTime),
                            DateFormat('EEEE').format(exam.dateTime),
                          ]),
                          const Gap(12),
                          _minutesStepper(context, alarmKey),
                          const Gap(12),
                          _alarmButton(
                            context,
                            alarmKey: alarmKey,
                            name: '${exam.courseCode} ${exam.type}',
                            onSet: () => _setOneTimeAlarm(
                              context,
                              alarmKey: alarmKey,
                              title: '${exam.courseCode} ${exam.type} Reminder',
                              label: '${exam.courseCode} ${exam.type} Reminder',
                              fireAt: exam.dateTime.subtract(
                                Duration(minutes: _minutesBefore[alarmKey]!),
                              ),
                              minutesBefore: _minutesBefore[alarmKey]!,
                              overMessage: 'This exam is already over.',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            final section = filteredSections[offsetIndex];
            final schedules = section.sectionSchedule.classSchedules;
            if (schedules.isEmpty) return const SizedBox.shrink();

            final courseCode = section.courseCode;
            final schedule = schedules.first;
            final isExtra = !officialIds.contains(section.sectionId);
            final alarmKey = isExtra
                ? 'extra_${section.semesterSessionId}_${section.sectionId}_${schedule.startTime}_${schedule.endTime}'
                : courseCode;
            _minutesBefore.putIfAbsent(alarmKey, () => 5);

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ScheduleEntryCard(
                      sectionName: section.sectionName,
                      courseCode: courseCode,
                      schedule: schedule,
                      isRamadan: isRamadan,
                      roomNumber: section.roomNumber,
                      faculties: section.faculties,
                      consumedSeat: section.consumedSeat,
                      courseType: isExtra ? 'Extra' : section.courseType,
                      wrapInCard: false,
                      isDone: sectionFinished(section),
                    ),
                    const Gap(12),
                    _alarmChips(context, [
                      for (final s in schedules) titleCaseWords(s.day),
                    ], singleLine: true),
                    const Gap(12),
                    _minutesStepper(context, alarmKey),
                    const Gap(12),
                    _alarmButton(
                      context,
                      alarmKey: alarmKey,
                      name: courseCode,
                      onSet: () async {
                        final days = schedules.map((s) => s.day).toList();
                        final startTime = RamadanTiming.adjustRange(
                          schedule.startTime,
                          schedule.endTime,
                          isRamadan: isRamadan,
                        ).startTime;
                        if (startTime.isNotEmpty && days.isNotEmpty) {
                          await _setAlarm(
                            context,
                            days,
                            startTime,
                            isExtra
                                ? '$courseCode Section ${section.sectionName}'
                                : courseCode,
                            _minutesBefore[alarmKey]!,
                            alarmKey: alarmKey,
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          });
          unawaited(
            _highlightScroll.scrollToTarget(
              targetToken: highlightedExamKey,
              targetIndex: highlightedIndex >= 0
                  ? (showAdvisingSingle ? 1 : 0) +
                        filteredCustom.length +
                        filteredSections.length +
                        highlightedIndex
                  : null,
              itemCount: itemCount,
              onRetryBuild: () {
                if (mounted) {
                  setState(() {});
                }
              },
            ),
          );
          return AppRefreshList(
            onRefresh: _handleRefresh,
            controller: _scrollController,
            children: [
              if (_extraError != null)
                Text(
                  _extraError!,
                  style: const TextStyle(color: AppPalette.danger),
                ),
              ...children,
            ],
          );
        },
      ),
    );
  }
}
