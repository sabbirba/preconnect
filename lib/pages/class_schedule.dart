import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/api/exam_map.dart';
import 'package:preconnect/api/extra_classes.dart';
import 'package:preconnect/model/extra_class.dart';
import 'package:preconnect/pages/extra_classes.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/model/section_info.dart' as section;
import 'package:preconnect/pages/shared_widgets/exam_filter.dart';
import 'package:preconnect/pages/shared_widgets/scroll_helper.dart';
import 'package:preconnect/pages/shared_widgets/entry_card.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/pages/shared_widgets/session_selector.dart';
import 'package:preconnect/pages/campus_floors.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/pages/shared_widgets/alarm_actions.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/pages/shared_widgets/online_guard.dart';
import 'package:preconnect/tools/ramadan.dart';
import 'package:preconnect/tools/holiday.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:preconnect/tools/last_screen.dart';

class ClassSchedulePage extends StatefulWidget {
  const ClassSchedulePage({super.key});

  static final ValueNotifier<int> jumpSignal = ValueNotifier<int>(0);

  static Future<void> preload({bool forceRefresh = false}) async {
    await _ClassScheduleState.preloadData(forceRefresh: forceRefresh);
  }

  static void requestJump() {
    jumpSignal.value++;
  }

  @override
  State<ClassSchedulePage> createState() => _ClassScheduleState();
}

class _ClassScheduleState extends State<ClassSchedulePage>
    with
        SemesterPageState,
        RefreshBusState,
        CachedPageState<ClassSchedulePage, _ScheduleData> {
  static const int _initialVisibleWeekCount = 1;
  static final CachedPageController<_ScheduleData> cache =
      CachedPageController<_ScheduleData>(
        ({bool forceRefresh = false}) =>
            _ClassScheduleState._loadScheduleData(forceRefresh: forceRefresh),
      );

  @override
  CachedPageController<_ScheduleData> get pageCache => cache;

  final ScrollController _scrollController = ScrollController();
  late final HighlightScrollCoordinator _highlightScroll =
      HighlightScrollCoordinator(scrollController: _scrollController);
  int _visibleWeekCount = _initialVisibleWeekCount;
  List<ExtraClass> _extras = [];
  String? _extraError;
  Object? _mergedKey;
  _ScheduleData? _merged;

  int _extrasRequest = 0;

  Future<void> _loadExtras() async {
    final request = ++_extrasRequest;
    try {
      final extras = await ExtraClassesStore().load();
      if (mounted && request == _extrasRequest) {
        setState(() {
          _extras = extras;
          _extraError = null;
        });
      }
    } catch (_) {
      if (mounted && request == _extrasRequest) {
        setState(
          () => _extraError =
              'Could not load extra classes. Open Extra Classes to retry.',
        );
      }
    }
  }

  Future<void> _openExtras() async {
    final semesterId =
        selectedSemesterSessionId ?? await resolveCurrentSessionSemesterId();
    if (!mounted) return;
    if (semesterId == null) {
      showAppBanner('Select a semester before adding extra classes.');
      return;
    }
    await LastScreen.open<void>(
      context,
      'extras',
      ExtraClassesPage(
        semesterSessionId: semesterId,
        officialSections: latestData?.sections ?? const [],
        isRamadan: latestData?.isRamadan ?? false,
      ),
    );
    if (mounted) await _loadExtras();
  }

  @override
  void initState() {
    super.initState();
    final initialSyncData = cache.value ?? _loadScheduleDataSync();
    latestData = initialSyncData;
    pageFuture = initialSyncData != null
        ? Future<_ScheduleData>.value(initialSyncData)
        : preloadData();
    unawaited(_warmAndBind());
    unawaited(_loadExtras());
    unawaited(loadHolidayStatus());
    unawaited(updateSemesterName());
    unawaited(_reopenLast().catchError((Object _) {}));
    ClassSchedulePage.jumpSignal.addListener(_onJumpRequested);
    cache.addListener(onCacheUpdated);
    bindRefreshBus(_onRefreshSignal);
  }

  Future<void> _reopenLast() async {
    await restoreSemester('classes.semester', _onSemesterSessionChanged);
    await pageFuture;
    if (mounted) LastScreen.reopen(context, 'extras', (_) => _openExtras());
  }

  @override
  void onCacheUpdated() {
    if (selectedSemesterSessionId == null) super.onCacheUpdated();
  }

  Future<void> _warmAndBind() async {
    if (latestData != null) return;
    final currentSessionId = await resolveCurrentSessionSemesterId();
    final targetSessionId = selectedSemesterSessionId ?? currentSessionId;
    if (targetSessionId == null) return;
    final data = await _loadSemesterSchedule(
      targetSessionId,
      forceRefresh: false,
    );
    showData(data);
  }

  static _ScheduleData? _loadScheduleDataSync([int? semesterSessionId]) {
    final sections = ScheduleService().getStudentSectionsSync(
      semesterSessionId,
    );
    if (sections == null || sections.isEmpty) return null;
    final currentSessionId = AppStorage.instance.getIntSync(
      StorageKeys.currentSessionSemesterId,
    );
    final targetSessionId = semesterSessionId ?? currentSessionId;
    final isCurrentSemester =
        targetSessionId == null || targetSessionId == currentSessionId;
    final overrides = targetSessionId != null
        ? ExamScheduleService().getOverridesForSemesterSync(targetSessionId)
        : const <String, ExamScheduleOverride>{};
    return _buildScheduleDataFromSectionsStatic(
      sections,
      shouldHighlightCurrentSemester: isCurrentSemester,
      isRamadan: false,
      examOverrides: overrides,
      holidayStatus: HolidayTiming.cachedStatus,
    );
  }

  static Future<_ScheduleData> preloadData({bool forceRefresh = false}) async {
    return cache.load(forceRefresh: forceRefresh);
  }

  static Future<_ScheduleData> _loadScheduleData({
    bool forceRefresh = false,
  }) async {
    final ramadanFuture = RamadanTiming.isRamadan(forceRefresh: forceRefresh);
    final holidayFuture = HolidayTiming.getTodayStatus(
      forceRefresh: forceRefresh,
    );
    final currentSessionSemesterId = forceRefresh
        ? null
        : await resolveCurrentSessionSemesterIdWithRetry();
    final (sections, examOverrides) = await ExamScheduleService().loadSemester(
      currentSessionSemesterId,
      forceRefresh: forceRefresh,
    );
    final (isRamadan, holidayStatus) = await (ramadanFuture, holidayFuture).all;

    return _buildScheduleDataFromSectionsStatic(
      sections,
      shouldHighlightCurrentSemester: true,
      isRamadan: isRamadan,
      examOverrides: examOverrides,
      holidayStatus: holidayStatus,
    );
  }

  @override
  void dispose() {
    ClassSchedulePage.jumpSignal.removeListener(_onJumpRequested);
    _scrollController.dispose();
    unbindRefreshBus(_onRefreshSignal);
    super.dispose();
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    if (isRefreshingFrom('extra_classes')) {
      unawaited(_loadExtras());
      return;
    }
    if (isRefreshingFromAny(['auth', 'cache_cleared'])) {
      unawaited(_loadExtras());
    }
    if (isRefreshingFrom('class_schedule')) return;
    if (isRefreshingFromAny(RefreshBus.outsideSchedules)) return;
    unawaited(_handleRefresh(notify: false));
  }

  void _onJumpRequested() {
    _highlightScroll.resetScrollState();
    if (!mounted) return;
    setState(() {
      _visibleWeekCount = _initialVisibleWeekCount;
    });
  }

  static _ScheduleData _buildScheduleDataFromSectionsStatic(
    List<section.Section> sections, {
    required bool shouldHighlightCurrentSemester,
    required bool isRamadan,
    required Map<String, ExamScheduleOverride> examOverrides,
    HolidayStatus? holidayStatus,
    Set<String> extraSectionKeys = const {},
  }) {
    if (sections.isEmpty) {
      return _ScheduleData(
        grouped: {},
        sections: sections,
        examOverrides: examOverrides,
        scrollSchedule: null,
        scrollDateTime: null,
        isRamadan: isRamadan,
      );
    }

    final Map<String, List<_ScheduleRow>> grouped = {};
    section.ClassSchedule? scrollSchedule;
    DateTime? scrollDateTime;
    final now = DateTime.now();
    final seen = <String>{};

    for (final section in sections) {
      for (final classSchedule in section.sectionSchedule.classSchedules) {
        final key =
            '${section.courseCode}|${section.sectionName}|${classSchedule.day}|${classSchedule.startTime}|${classSchedule.endTime}|${section.roomNumber}';
        if (!seen.add(key)) {
          continue;
        }
        grouped.putIfAbsent(classSchedule.day, () => []);
        grouped[classSchedule.day]!.add(
          _ScheduleRow.fromSection(
            section,
            classSchedule,
            isExtra: extraSectionKeys.contains(section.identityKey),
          ),
        );

        if (shouldHighlightCurrentSemester) {
          final candidate = _nextOccurrenceStatic(
            day: classSchedule.day,
            startTime: classSchedule.startTime,
            endTime: classSchedule.endTime,
            startDate: section.sectionSchedule.classStartDate,
            endDate: section.sectionSchedule.classEndDate,
            isRamadan: isRamadan,
            now: now,
            holidayStatus: holidayStatus,
          );
          if (candidate != null &&
              (scrollDateTime == null || candidate.isBefore(scrollDateTime))) {
            scrollDateTime = candidate;
            scrollSchedule = classSchedule;
          }
        }
      }
    }

    for (final entries in grouped.values) {
      entries.sort((a, b) {
        final aSchedule = a.schedule;
        final bSchedule = b.schedule;
        final aStart = RamadanTiming.effectiveStartMinutes(
          aSchedule.startTime,
          aSchedule.endTime,
          isRamadan: isRamadan,
        );
        final bStart = RamadanTiming.effectiveStartMinutes(
          bSchedule.startTime,
          bSchedule.endTime,
          isRamadan: isRamadan,
        );
        if (aStart != bStart) return aStart.compareTo(bStart);
        final aEnd = RamadanTiming.effectiveEndMinutes(
          aSchedule.startTime,
          aSchedule.endTime,
          isRamadan: isRamadan,
        );
        final bEnd = RamadanTiming.effectiveEndMinutes(
          bSchedule.startTime,
          bSchedule.endTime,
          isRamadan: isRamadan,
        );
        return aEnd.compareTo(bEnd);
      });
    }

    return _ScheduleData(
      grouped: grouped,
      sections: sections,
      examOverrides: examOverrides,
      scrollSchedule: scrollSchedule,
      scrollDateTime: scrollDateTime,
      isRamadan: isRamadan,
    );
  }

  static DateTime? _nextOccurrenceStatic({
    required String day,
    required String startTime,
    required String endTime,
    String? startDate,
    String? endDate,
    required bool isRamadan,
    required DateTime now,
    HolidayStatus? holidayStatus,
  }) {
    final slot = weeklySlot(
      day: day,
      startTime: startTime,
      endTime: endTime,
      isRamadan: isRamadan,
    );
    if (slot == null) return null;
    final (:weekday, start: startMinutes, end: endMinutes) = slot;

    var candidate = nextWeeklyOccurrence(
      weekday: weekday,
      startMinutes: startMinutes,
      endMinutes: endMinutes,
      now: now,
    );

    final s = AppTime.parseDate(startDate);
    final e = AppTime.parseDate(endDate);
    while (candidate != null &&
        s != null &&
        candidate.isBefore(DateTime(s.year, s.month, s.day))) {
      candidate = candidate.add(const Duration(days: 7));
    }
    while (candidate != null &&
        holidayStatus != null &&
        holidayStatus.isHolidayOn(candidate)) {
      candidate = candidate.add(const Duration(days: 7));
    }
    if (candidate != null &&
        e != null &&
        candidate.isAfter(DateTime(e.year, e.month, e.day, 23, 59, 59))) {
      return null;
    }

    return candidate;
  }

  Future<void> _handleRefresh({bool notify = true}) async {
    if (!await ensureOnline(notify: notify)) {
      return;
    }
    if (!mounted) return;
    final currentSessionId = await resolveCurrentSessionSemesterId(
      forceRefresh: selectedSemesterSessionId == null,
    );
    final targetSemesterId = selectedSemesterSessionId ?? currentSessionId;
    setState(() {
      _highlightScroll.resetScrollState();
      _visibleWeekCount = _initialVisibleWeekCount;
      pageFuture = targetSemesterId != null
          ? _loadSemesterSchedule(targetSemesterId, forceRefresh: true)
          : preloadData(forceRefresh: true);
    });
    await Future.wait<void>([
      pageFuture.then<void>((_) {}),
      loadHolidayStatus(forceRefresh: true),
    ]);
    if (notify) {
      RefreshBus.instance.notify(reason: 'class_schedule');
    }
  }

  _ScheduleData? _mergeExtras(
    _ScheduleData? officialData, {
    required int? semesterId,
    required bool isCurrentSemester,
  }) {
    final key = (
      officialData,
      _extras,
      semesterId,
      isCurrentSemester,
      currentHolidayStatus,
    );
    if (key == _mergedKey) return _merged;
    final officialIds = (officialData?.sections ?? const <section.Section>[])
        .map((item) => item.sectionId)
        .toSet();
    final extraSections = _extras
        .where(
          (item) =>
              item.section.semesterSessionId == semesterId &&
              !officialIds.contains(item.section.sectionId),
        )
        .expand((item) => item.meetingSections)
        .toList();
    final data = extraSections.isEmpty
        ? officialData
        : _buildScheduleDataFromSectionsStatic(
            [...?officialData?.sections, ...extraSections],
            shouldHighlightCurrentSemester: isCurrentSemester,
            isRamadan: officialData?.isRamadan ?? false,
            examOverrides: officialData?.examOverrides ?? const {},
            holidayStatus: currentHolidayStatus,
            extraSectionKeys: extraSections
                .map((item) => item.identityKey)
                .toSet(),
          );
    _mergedKey = key;
    _merged = data;
    return data;
  }

  DateTime? _findSemesterCutoff(
    List<section.Section> studentSections,
    Map<String, ExamScheduleOverride> overrides,
  ) {
    DateTime? maxDate;
    final examService = ExamScheduleService();
    for (final s in studentSections) {
      final resolved = examService.resolveSection(
        section: s,
        overrides: overrides,
      );
      final dateStr = resolved.finalDate;
      if (dateStr != null && dateStr.isNotEmpty) {
        final dt = AppTime.parseDateTime(dateStr, resolved.finalStartTime);
        if (dt != null && (maxDate == null || dt.isAfter(maxDate))) {
          maxDate = dt;
        }
      }
      final endDate = AppTime.parseDate(s.sectionSchedule.classEndDate);
      if (endDate != null) {
        final day = DateTime(endDate.year, endDate.month, endDate.day);
        if (maxDate == null || day.isAfter(maxDate)) maxDate = day;
      }
    }
    return maxDate == null
        ? null
        : DateTime(maxDate.year, maxDate.month, maxDate.day, 23, 59, 59);
  }

  List<_RenderedScheduleSection> _buildRenderedSections(
    Map<String, List<_ScheduleRow>> grouped, {
    required bool shouldHighlightCurrentSemester,
    DateTime? cutoff,
  }) {
    if (!shouldHighlightCurrentSemester) {
      return AppTime.weekdayNames
          .where(grouped.containsKey)
          .map(
            (day) =>
                _RenderedScheduleSection(day: day, date: null, weekOffset: 0),
          )
          .toList();
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final totalDays = _visibleWeekCount * 7;
    final sections = <_RenderedScheduleSection>[];

    for (var dayOffset = 0; dayOffset < totalDays; dayOffset++) {
      final date = today.add(Duration(days: dayOffset));
      if (cutoff != null && date.isAfter(cutoff)) break;
      final day = AppTime.weekdayNames[date.weekday - 1];
      final list = grouped[day];
      if (list == null || !list.any((s) => s.isActiveOn(date))) continue;
      sections.add(
        _RenderedScheduleSection(
          day: day,
          date: date,
          weekOffset: dayOffset ~/ 7,
        ),
      );
    }

    return sections;
  }

  void _onSemesterSessionChanged(SemesterSessionItem item) {
    final changed = selectedSemesterSessionId != item.semesterSessionId;
    if (selectedSemesterName != item.description || changed) {
      saveSemester('classes.semester', item);
      final syncData = _loadScheduleDataSync(item.semesterSessionId);
      setState(() {
        selectedSemesterSessionId = item.semesterSessionId;
        selectedSemesterName = item.description;
        latestData = syncData;
        pageFuture = _loadSemesterSchedule(item.semesterSessionId);
      });
    }
  }

  Future<_ScheduleData> _loadSemesterSchedule(
    int semesterSessionId, {
    bool forceRefresh = false,
  }) async {
    final (sections, examOverrides) = await ExamScheduleService().loadSemester(
      semesterSessionId,
      forceRefresh: forceRefresh,
    );
    final (isRamadan, currentSessionId) = await (
      RamadanTiming.isRamadan(),
      resolveCurrentSessionSemesterId(),
    ).all;
    final isCurrentSemester =
        currentSessionId == null || semesterSessionId == currentSessionId;
    final holidayStatus = isCurrentSemester
        ? await HolidayTiming.getTodayStatus(forceRefresh: forceRefresh)
        : HolidayStatus.empty;
    final data = _buildScheduleDataFromSectionsStatic(
      sections,
      shouldHighlightCurrentSemester: isCurrentSemester,
      isRamadan: isRamadan,
      examOverrides: examOverrides,
      holidayStatus: holidayStatus,
    );
    if (mounted) setState(() => latestData = data);
    return data;
  }

  @override
  Widget build(BuildContext context) {
    final subtitleText = titleCaseWords(selectedSemesterName ?? '');

    final currentSessionId = AppStorage.instance.getIntSync(
      StorageKeys.currentSessionSemesterId,
    );
    final isCurrentSemester =
        selectedSemesterSessionId == null ||
        currentSessionId == null ||
        selectedSemesterSessionId == currentSessionId;

    return AppPageScaffold(
      title: 'Classes',
      underHeader: true,
      subtitle: subtitleText,
      actions: [
        HeaderActionButton(
          icon: Icons.add_circle_outline_rounded,
          tooltip: 'Extra Classes',
          onTap: _openExtras,
        ),
        SemesterSessionSelector(
          selectedSemesterSessionId: selectedSemesterSessionId,
          onSessionChanged: _onSemesterSessionChanged,
          iconOnly: true,
        ),
      ],
      body: FutureBuilder<_ScheduleData>(
        future: pageFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError && latestData == null) {
            return buildRefreshErrorState(
              onRefresh: _handleRefresh,
              error: snapshot.error,
            );
          }

          final officialData = latestData ?? snapshot.data;
          final data = _mergeExtras(
            officialData,
            semesterId: selectedSemesterSessionId ?? currentSessionId,
            isCurrentSemester: isCurrentSemester,
          );
          if (snapshot.connectionState == ConnectionState.waiting &&
              data == null) {
            return buildRefreshLoadingState(onRefresh: _handleRefresh);
          }
          final grouped = data?.grouped ?? {};
          final studentSections = data?.sections ?? const <section.Section>[];
          final overrides =
              data?.examOverrides ?? const <String, ExamScheduleOverride>{};
          final scrollSchedule = data?.scrollSchedule;
          final scrollDateTime = data?.scrollDateTime;
          final shouldHighlightCurrentSemester = isCurrentSemester;
          final isRamadan = data?.isRamadan ?? false;
          final finishedSectionKeys =
              CourseSectionExamFilter.finishedSectionKeys(
                studentSections,
                overrides,
              );
          bool isFinished(_ScheduleRow item) =>
              isCurrentSemester &&
              finishedSectionKeys.contains(
                ExamMapService.sectionKey(
                  courseCode: item.courseCode,
                  sectionName: item.sectionName,
                ),
              );
          final visibleGrouped = <String, List<_ScheduleRow>>{};
          final finishedRows = <String, (_ScheduleRow, List<String>)>{};
          for (final day in AppTime.weekdayNames) {
            final rows = grouped[day];
            if (rows == null) continue;
            final active = <_ScheduleRow>[];
            for (final item in rows) {
              if (!isFinished(item)) {
                active.add(item);
                continue;
              }
              final key =
                  '${item.courseCode}|${item.sectionName}|${item.schedule.startTime}|${item.schedule.endTime}';
              finishedRows
                  .putIfAbsent(key, () => (item, <String>[]))
                  .$2
                  .add(day);
            }
            if (active.isNotEmpty) visibleGrouped[day] = active;
          }
          if (grouped.isEmpty) {
            return buildRefreshEmptyState(
              onRefresh: _handleRefresh,
              message: 'No classes available.',
            );
          }

          final cutoff = _findSemesterCutoff(studentSections, overrides);
          var renderedSections = _buildRenderedSections(
            visibleGrouped,
            shouldHighlightCurrentSemester: shouldHighlightCurrentSemester,
            cutoff: cutoff,
          );

          if (finishedRows.isEmpty &&
              (visibleGrouped.isEmpty ||
                  (shouldHighlightCurrentSemester &&
                      renderedSections.isEmpty))) {
            return buildRefreshEmptyState(
              onRefresh: _handleRefresh,
              message: 'No active classes.',
            );
          }

          final children = <Widget>[
            if (_extraError != null)
              Text(
                _extraError!,
                style: const TextStyle(color: AppPalette.danger),
              ),
          ];
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final todayWeekday = AppTime.weekdayNames[now.weekday - 1];
          final hasClassesToday = visibleGrouped.containsKey(todayWeekday);
          final holidayStatus = isCurrentSemester
              ? currentHolidayStatus
              : HolidayStatus.empty;
          final isTodayHoliday = holidayStatus.isHolidayOn(now);
          final todayScheduleStatus = AppTodayScheduleStatus.resolve(
            holidayStatus: holidayStatus,
          );

          if (isTodayHoliday) {
            renderedSections = renderedSections
                .where((sectionInfo) {
                  final date = sectionInfo.date;
                  return date == null ||
                      date.year != now.year ||
                      date.month != now.month ||
                      date.day != now.day;
                })
                .toList(growable: false);
          }

          if (isTodayHoliday || !hasClassesToday) {
            final todayDateLabel = formatLongDate(now);
            children.add(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSectionHeader(
                    title: 'Today is ${formatWeekdayTitle(todayWeekday)}',
                    trailing: todayDateLabel,
                  ),
                  const Gap(12),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AppScheduleTile(
                      title: todayScheduleStatus.title,
                      subtitle: todayScheduleStatus.subtitle,
                      badge: todayScheduleStatus.badge,
                      color: AppPalette.primary,
                    ),
                  ),
                  const Gap(4),
                ],
              ),
            );
          }

          String? highlightToken;
          int? highlightIndex;
          var cardIndex = 0;
          final totalCards = renderedSections.fold<int>(0, (sum, sectionInfo) {
            final daySchedules = visibleGrouped[sectionInfo.day] ?? const [];
            final dayDate = sectionInfo.date;
            if (dayDate == null) return sum + daySchedules.length;
            if (holidayStatus.isHolidayOn(dayDate)) {
              return sum + 1;
            }
            return sum +
                daySchedules.where((s) => s.isActiveOn(dayDate)).length;
          });
          _highlightScroll.clearHighlightKey();
          for (var i = 0; i < renderedSections.length; i++) {
            final sectionInfo = renderedSections[i];
            final day = sectionInfo.day;
            final schedules = visibleGrouped[day]!;
            final dayDate = sectionInfo.date;
            final activeSchedules = dayDate != null
                ? schedules
                      .where((s) => s.isActiveOn(dayDate))
                      .toList(growable: false)
                : schedules;
            if (activeSchedules.isEmpty) continue;
            final dayDateLabel = dayDate == null ? '' : formatLongDate(dayDate);
            final holidayName = dayDate != null
                ? holidayStatus.holidayNameOn(dayDate)
                : null;
            final isDayOff = holidayName != null;

            final scheduleWidgets = <Widget>[];
            if (isDayOff) {
              scheduleWidgets.add(
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppScheduleTile(
                    title: 'University Holiday',
                    subtitle:
                        (holidayName.isNotEmpty &&
                            holidayName.toLowerCase() != 'university holiday')
                        ? holidayName
                        : 'Enjoy your day off.',
                    badge: 'OFF',
                    color: AppPalette.primary,
                  ),
                ),
              );
              cardIndex++;
            } else {
              for (final entry in activeSchedules) {
                final s = entry.schedule;
                final isScrollTarget =
                    highlightToken == null &&
                    shouldHighlightCurrentSemester &&
                    scrollSchedule == s &&
                    scrollDateTime != null &&
                    dayDate != null &&
                    scrollDateTime.year == dayDate.year &&
                    scrollDateTime.month == dayDate.month &&
                    scrollDateTime.day == dayDate.day;
                if (isScrollTarget) {
                  highlightToken =
                      '${sectionInfo.weekOffset}_${day}_${s.startTime}_${s.endTime}_${entry.courseCode}';
                  highlightIndex ??= cardIndex;
                }
                final isHighlighted = isScrollTarget;
                _highlightScroll.markHighlighted(isHighlighted);
                scheduleWidgets.add(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: RepaintBoundary(
                      child: AppHoldMenu(
                        items: (context) =>
                            _classMenu(context, entry, isRamadan: isRamadan),
                        child: ScheduleEntryCard(
                          key: isHighlighted
                              ? _highlightScroll.highlightKey
                              : null,
                          sectionName: entry.sectionName,
                          courseCode: entry.courseCode,
                          schedule: s,
                          isRamadan: isRamadan,
                          roomNumber: entry.roomNumber,
                          faculties: entry.faculties,
                          consumedSeat: entry.consumedSeat,
                          courseType: entry.isExtra
                              ? 'Extra'
                              : entry.courseType.trim(),
                          highlighted: isHighlighted,
                          onTap: roomMapAction(context, entry.roomNumber),
                        ),
                      ),
                    ),
                  ),
                );
                cardIndex++;
              }
            }

            children.add(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSectionHeader(
                    title: formatWeekdayTitle(day),
                    trailing: dayDateLabel.isNotEmpty ? dayDateLabel : null,
                  ),
                  const Gap(12),
                  ...scheduleWidgets,
                  const Gap(4),
                ],
              ),
            );
          }

          final lastDate = renderedSections.isNotEmpty
              ? renderedSections.last.date
              : null;
          final canLoadMoreWeeks =
              shouldHighlightCurrentSemester &&
              renderedSections.isNotEmpty &&
              (cutoff == null ||
                  (!now.isAfter(cutoff) &&
                      !today
                          .add(Duration(days: _visibleWeekCount * 7))
                          .isAfter(cutoff) &&
                      (lastDate == null || lastDate.isBefore(cutoff))));

          if (canLoadMoreWeeks) {
            children.add(
              buildCenteredOutlinedActionButton(
                label: 'Next Week',
                onPressed: () => setState(() => _visibleWeekCount += 1),
              ),
            );
          }
          if (finishedRows.isNotEmpty) {
            children.add(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSectionHeader(
                    title: 'Completed',
                    help: 'Completed Classes',
                  ),
                  const Gap(12),
                  for (final (row, days) in finishedRows.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ScheduleEntryCard(
                        sectionName: row.sectionName,
                        courseCode: row.courseCode,
                        schedule: row.schedule,
                        isRamadan: isRamadan,
                        roomNumber: row.roomNumber,
                        faculties: row.faculties,
                        consumedSeat: row.consumedSeat,
                        weekdays: days,
                        isDone: true,
                      ),
                    ),
                ],
              ),
            );
          }

          if (highlightToken != null) {
            unawaited(
              _highlightScroll.scrollToTarget(
                targetToken: highlightToken,
                targetIndex: highlightIndex,
                itemCount: totalCards,
                onRetryBuild: () {
                  if (mounted) {
                    setState(() {});
                  }
                },
              ),
            );
          }

          return AppRefreshList(
            padding: kCardListPadding,
            onRefresh: _handleRefresh,
            controller: _scrollController,
            children: children,
          );
        },
      ),
    );
  }
}

List<AppMenuItem> _classMenu(
  BuildContext context,
  _ScheduleRow entry, {
  required bool isRamadan,
}) {
  final source = entry.source;
  final time = RamadanTiming.adjustRange(
    entry.schedule.startTime,
    entry.schedule.endTime,
    isRamadan: isRamadan,
  );
  final days = {
    for (final schedule in source.sectionSchedule.classSchedules)
      formatWeekdayTitle(schedule.day),
  };
  return [
    alarmMenuItem(
      context,
      classAlarmKey(source, isExtra: entry.isExtra),
      name: entry.courseCode,
      onSet: () =>
          setClassAlarm(source, isExtra: entry.isExtra, isRamadan: isRamadan),
    ),
    ?roomMapItem(context, entry.roomNumber),
    AppMenuItem(
      label: 'Share',
      icon: Icons.ios_share_rounded,
      onSelected: () => shareAppText(
        context,
        [
          '${entry.courseCode} Section ${entry.sectionName}',
          '${days.join(', ')} ${formatTimeRange(time.startTime, time.endTime)}',
          if ((entry.roomNumber ?? '').trim().isNotEmpty)
            'Room ${entry.roomNumber!.trim()}',
          if ((entry.faculties ?? '').trim().isNotEmpty)
            'Faculty ${entry.faculties!.trim()}',
        ].join('\n'),
      ),
    ),
  ];
}

class _ScheduleData {
  const _ScheduleData({
    required this.grouped,
    required this.sections,
    required this.examOverrides,
    required this.scrollSchedule,
    required this.scrollDateTime,
    required this.isRamadan,
  });

  final Map<String, List<_ScheduleRow>> grouped;
  final List<section.Section> sections;
  final Map<String, ExamScheduleOverride> examOverrides;
  final section.ClassSchedule? scrollSchedule;
  final DateTime? scrollDateTime;
  final bool isRamadan;
}

class _RenderedScheduleSection {
  const _RenderedScheduleSection({
    required this.day,
    required this.date,
    required this.weekOffset,
  });

  final String day;
  final DateTime? date;
  final int weekOffset;
}

class _ScheduleRow {
  const _ScheduleRow({
    required this.source,
    required this.isExtra,
    required this.schedule,
    required this.courseCode,
    required this.sectionName,
    required this.roomNumber,
    required this.faculties,
    required this.consumedSeat,
    required this.courseType,
    required this.startDate,
    required this.endDate,
  });

  factory _ScheduleRow.fromSection(
    section.Section value,
    section.ClassSchedule schedule, {
    bool isExtra = false,
  }) {
    return _ScheduleRow(
      source: value,
      isExtra: isExtra,
      schedule: schedule,
      courseCode: value.courseCode,
      sectionName: value.sectionName,
      roomNumber: roomForDay(value.roomNumber, schedule.day),
      faculties: value.faculties,
      consumedSeat: value.consumedSeat,
      courseType: value.courseType,
      startDate: value.sectionSchedule.classStartDate,
      endDate: value.sectionSchedule.classEndDate,
    );
  }

  final section.Section source;
  final section.ClassSchedule schedule;
  final bool isExtra;
  final String courseCode;
  final String sectionName;
  final String? roomNumber;
  final String? faculties;
  final int? consumedSeat;
  final String courseType;
  final String startDate;
  final String endDate;

  bool isActiveOn(DateTime date) {
    final s = AppTime.parseDate(startDate);
    final e = AppTime.parseDate(endDate);
    if (s != null && date.isBefore(DateTime(s.year, s.month, s.day))) {
      return false;
    }
    if (e != null &&
        date.isAfter(DateTime(e.year, e.month, e.day, 23, 59, 59))) {
      return false;
    }
    return true;
  }
}
