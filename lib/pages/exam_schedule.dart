import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:preconnect/api/exam_map.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/shared_widgets/scroll_helper.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/pages/shared_widgets/session_selector.dart';
import 'package:preconnect/pages/shared_widgets/exam_card.dart';
import 'package:preconnect/pages/campus_floors.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/pages/shared_widgets/alarm_actions.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/exam_visibility.dart';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/pages/shared_widgets/online_guard.dart';
import 'package:preconnect/tools/holiday.dart';
import 'package:preconnect/tools/time_utils.dart';

class ExamSchedule extends StatefulWidget {
  const ExamSchedule({super.key});

  static final ValueNotifier<int> jumpSignal = ValueNotifier<int>(0);

  static Future<void> preload({bool forceRefresh = false}) async {
    await _ExamScheduleState.preloadData(forceRefresh: forceRefresh);
  }

  static void requestJump() {
    jumpSignal.value++;
  }

  @override
  State<ExamSchedule> createState() => _ExamScheduleState();
}

class _ExamScheduleState extends State<ExamSchedule>
    with
        SemesterPageState,
        RefreshBusState,
        CachedPageState<ExamSchedule, _ExamScheduleData> {
  static final CachedPageController<_ExamScheduleData> cache =
      CachedPageController<_ExamScheduleData>(
        ({bool forceRefresh = false}) =>
            _ExamScheduleState._loadExamData(forceRefresh: forceRefresh),
      );

  @override
  CachedPageController<_ExamScheduleData> get pageCache => cache;

  final ScrollController _scrollController = ScrollController();
  late final HighlightScrollCoordinator _highlightScroll =
      HighlightScrollCoordinator(scrollController: _scrollController);
  int? _currentSessionSemesterId;
  _ExamScheduleData? _resolvedForData;
  bool? _resolvedForIsPastSemester;
  int? _resolvedForMinute;
  _ResolvedExamLists? _resolvedListsCache;

  @override
  void initState() {
    super.initState();
    final initialSyncData = cache.value ?? _loadExamScheduleDataSync();
    latestData = initialSyncData;
    pageFuture = initialSyncData != null
        ? Future<_ExamScheduleData>.value(initialSyncData)
        : _initializeExamSchedule();
    unawaited(_loadCurrentSessionSemesterId());
    unawaited(loadHolidayStatus());
    unawaited(_warmAndBind());
    unawaited(updateSemesterName());
    unawaited(restoreSemester('exams.semester', _onSemesterSessionChanged));
    ExamSchedule.jumpSignal.addListener(_onJumpRequested);
    cache.addListener(onCacheUpdated);
    bindRefreshBus(_onRefreshSignal);
  }

  @override
  void onCacheUpdated() {
    if (selectedSemesterSessionId == null) super.onCacheUpdated();
  }

  Future<void> _warmAndBind() async {
    if (latestData != null) return;
    final data = await _fetchExamData(forceRefresh: false);
    showData(data);
  }

  static Future<_ExamScheduleData> preloadData({
    bool forceRefresh = false,
  }) async {
    return cache.load(forceRefresh: forceRefresh);
  }

  static Future<_ExamScheduleData> _loadExamData({
    bool forceRefresh = false,
  }) async {
    return _loadExamDataFor(
      await resolveCurrentSessionSemesterIdWithRetry(),
      forceRefresh: forceRefresh,
    );
  }

  static Future<_ExamScheduleData> _loadExamDataFor(
    int? semesterSessionId, {
    bool forceRefresh = false,
  }) async {
    final (sections, overrides) = await ExamScheduleService().loadSemester(
      semesterSessionId,
      forceRefresh: forceRefresh,
    );
    return _ExamScheduleData(sections: sections, overrides: overrides);
  }

  Future<_ExamScheduleData> _initializeExamSchedule() async {
    unawaited(_loadCurrentSessionSemesterId());
    return _fetchExamData();
  }

  @override
  void dispose() {
    ExamSchedule.jumpSignal.removeListener(_onJumpRequested);
    _scrollController.dispose();
    unbindRefreshBus(_onRefreshSignal);
    super.dispose();
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    if (isRefreshingFrom('exam_schedule')) {
      final target = selectedSemesterSessionId ?? _currentSessionSemesterId;
      if (target != null) {
        setState(() => pageFuture = _loadSemesterExamSchedule(target));
      }
      return;
    }
    if (isRefreshingFromAny(RefreshBus.outsideSchedules)) return;
    unawaited(_handleRefresh(notify: false));
  }

  void _onJumpRequested() {
    _highlightScroll.resetScrollState();
    if (!mounted) return;
    setState(() {
      _resolvedListsCache = null;
    });
  }

  Future<_ExamScheduleData> _fetchExamData({bool forceRefresh = false}) async {
    final targetSemesterSessionId =
        selectedSemesterSessionId ??
        _currentSessionSemesterId ??
        await resolveCurrentSessionSemesterIdWithRetry();
    final data = await _loadExamDataFor(
      targetSemesterSessionId,
      forceRefresh: forceRefresh,
    );
    cache.value = data;
    if (mounted) setState(() => latestData = data);
    return data;
  }

  Future<void> _loadCurrentSessionSemesterId() async {
    final currentSessionSemesterId =
        await resolveCurrentSessionSemesterIdWithRetry();
    if (!mounted || currentSessionSemesterId == null) return;
    if (_currentSessionSemesterId == currentSessionSemesterId) return;
    setState(() {
      _currentSessionSemesterId = currentSessionSemesterId;
    });
    if (selectedSemesterSessionId == null) {
      unawaited(_handleRefresh(notify: false));
    }
  }

  Future<void> _handleRefresh({bool notify = true}) async {
    if (!await ensureOnline(notify: notify)) {
      return;
    }
    if (!mounted) return;
    final targetSemesterId =
        selectedSemesterSessionId ?? _currentSessionSemesterId;
    setState(() {
      pageFuture = targetSemesterId != null
          ? _loadSemesterExamSchedule(targetSemesterId, forceRefresh: true)
          : preloadData(forceRefresh: true);
    });
    await Future.wait<void>([
      pageFuture.then<void>((_) {}),
      loadHolidayStatus(forceRefresh: true),
    ]);
    if (notify) {
      RefreshBus.instance.notify(reason: 'exam_schedule');
    }
  }

  static _ExamScheduleData? _loadExamScheduleDataSync([
    int? semesterSessionId,
  ]) {
    final targetSessionId =
        semesterSessionId ??
        AppStorage.instance.getIntSync(StorageKeys.currentSessionSemesterId);
    final sections = ScheduleService().getStudentSectionsSync(targetSessionId);
    if (sections == null || sections.isEmpty) return null;
    final overrides = targetSessionId != null
        ? ExamScheduleService().getOverridesForSemesterSync(targetSessionId)
        : const <String, ExamScheduleOverride>{};
    return _ExamScheduleData(sections: sections, overrides: overrides);
  }

  void _onSemesterSessionChanged(SemesterSessionItem item) {
    final changed = selectedSemesterSessionId != item.semesterSessionId;
    if (selectedSemesterName != item.description || changed) {
      saveSemester('exams.semester', item);
      final syncData = _loadExamScheduleDataSync(item.semesterSessionId);
      setState(() {
        selectedSemesterSessionId = item.semesterSessionId;
        selectedSemesterName = item.description;
        _resolvedListsCache = null;
        latestData = syncData;
        pageFuture = _loadSemesterExamSchedule(item.semesterSessionId);
      });
    }
  }

  Future<_ExamScheduleData> _loadSemesterExamSchedule(
    int semesterSessionId, {
    bool forceRefresh = false,
  }) async {
    final data = await _loadExamDataFor(
      semesterSessionId,
      forceRefresh: forceRefresh,
    );
    if (mounted) setState(() => latestData = data);
    return data;
  }

  @override
  Widget build(BuildContext context) {
    final subtitleText = titleCaseWords(selectedSemesterName ?? '');

    final isCurrentSemester =
        selectedSemesterSessionId == null ||
        _currentSessionSemesterId == null ||
        selectedSemesterSessionId == _currentSessionSemesterId;

    return AppPageScaffold(
      title: 'Exams',
      underHeader: true,
      subtitle: subtitleText,
      actions: [
        SemesterSessionSelector(
          selectedSemesterSessionId:
              selectedSemesterSessionId ?? _currentSessionSemesterId,
          onSessionChanged: _onSemesterSessionChanged,
          iconOnly: true,
        ),
      ],
      body: FutureBuilder<_ExamScheduleData>(
        future: pageFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError && latestData == null) {
            return buildRefreshErrorState(
              onRefresh: _handleRefresh,
              error: snapshot.error,
            );
          }

          final examData = latestData ?? snapshot.data;
          if (snapshot.connectionState == ConnectionState.waiting &&
              examData == null) {
            return buildRefreshLoadingState(onRefresh: _handleRefresh);
          }

          if (examData == null) {
            return buildRefreshEmptyState(
              onRefresh: _handleRefresh,
              message: 'No exams available.',
            );
          }

          if (examData.sections.isEmpty) {
            return buildRefreshEmptyState(
              onRefresh: _handleRefresh,
              message: 'No exams available.',
            );
          }

          final sections = examData.sections;
          final isPastSemester =
              selectedSemesterSessionId != null &&
              _currentSessionSemesterId != null &&
              selectedSemesterSessionId != _currentSessionSemesterId;
          final resolvedLists = _resolvedExamListsFor(
            examData,
            isPastSemester: isPastSemester,
          );
          final resolvedBySectionId = resolvedLists.resolvedBySectionId;
          var midExams = resolvedLists.midExams;
          var finalExams = resolvedLists.finalExams;
          List<ExamSlot> slots(Section section) =>
              resolvedBySectionId[section.sectionId]!.slots;
          final now = DateTime.now();
          final holidayStatus = isCurrentSemester
              ? currentHolidayStatus
              : HolidayStatus.empty;
          final isTodayHoliday = holidayStatus.isHolidayOn(now);

          if (midExams.isEmpty && finalExams.isEmpty && !isTodayHoliday) {
            final hasAnyExamData = sections.any(
              (s) => slots(s).any((x) => x.date != null || x.startTime != null),
            );
            return buildRefreshEmptyState(
              onRefresh: _handleRefresh,
              message: hasAnyExamData
                  ? 'No exams found.'
                  : 'No exams available.',
            );
          }

          final today = DateTime(now.year, now.month, now.day);
          bool isToday(String? value) {
            final date = AppTime.parseDate(value);
            return date != null &&
                date.year == today.year &&
                date.month == today.month &&
                date.day == today.day;
          }

          if (isTodayHoliday) {
            midExams = midExams
                .where((section) => !isToday(slots(section)[0].date))
                .toList(growable: false);
            finalExams = finalExams
                .where((section) => !isToday(slots(section)[1].date))
                .toList(growable: false);
          }

          DateTime? nextExamTime;
          String? nextExamKey;
          if (isCurrentSemester) {
            for (final s in sections) {
              if (isTodayHoliday && slots(s).any((x) => isToday(x.date))) {
                continue;
              }
              for (final x in slots(s)) {
                final time = AppTime.parseDateTime(x.date, x.startTime);
                if (time != null &&
                    ExamVisibility.isUpcomingOrOngoingSchedule(
                      date: x.date,
                      start: x.startTime,
                      end: x.endTime,
                      now: now,
                    ) &&
                    (nextExamTime == null || time.isBefore(nextExamTime))) {
                  nextExamTime = time;
                  nextExamKey = '${s.sectionId}-${x.isFinal ? 'final' : 'mid'}';
                }
              }
            }
          }

          final highlightedKey = nextExamKey;

          final children = <Widget>[];
          final hasExamToday = sections.any(
            (section) => slots(section).any((x) => isToday(x.date)),
          );
          final todayScheduleStatus = AppTodayScheduleStatus.resolve(
            holidayStatus: holidayStatus,
            fallbackTitle: 'No Exam Today',
          );

          if (isTodayHoliday || !hasExamToday) {
            final todayWeekday = DateFormat('EEEE').format(now).toUpperCase();
            final todayDateLabel = formatLongDate(now);
            children.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSectionHeader(
                      title: 'Today is ${formatWeekdayTitle(todayWeekday)}',
                      trailing: todayDateLabel,
                    ),
                    const Gap(12),
                    AppScheduleTile(
                      badge: todayScheduleStatus.badge,
                      title: todayScheduleStatus.title,
                      subtitle: todayScheduleStatus.subtitle,
                      color: AppPalette.accent,
                    ),
                  ],
                ),
              ),
            );
          }

          _highlightScroll.clearHighlightKey();

          for (final (label, exams, isMidterm) in [
            ('Midterm', midExams, true),
            ('Final', finalExams, false),
          ]) {
            if (exams.isEmpty) continue;
            String? lastDateLabel;
            for (final section in exams) {
              final exam = slots(section)[isMidterm ? 0 : 1];
              final dateLabel = ExamCard.formatExamDate(exam.date);
              final showHeader = dateLabel != lastDateLabel;
              lastDateLabel = dateLabel;
              final isHighlighted =
                  highlightedKey ==
                  '${section.sectionId}-${isMidterm ? 'mid' : 'final'}';
              _highlightScroll.markHighlighted(isHighlighted);
              final pdfUrl = exam.pdfUrl;
              final isDone =
                  !isPastSemester &&
                  !ExamVisibility.isUpcomingOrOngoingSchedule(
                    date: exam.date,
                    start: exam.startTime,
                    end: exam.endTime,
                    now: now,
                  );
              children.add(
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showHeader) ...[
                        if (children.isNotEmpty) const Gap(4),
                        AppSectionHeader(
                          title: dateLabel,
                          trailing: label,
                          trailingColor: ExamCard.typeColor(
                            isFinal: !isMidterm,
                          ),
                        ),
                        const Gap(12),
                      ],
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: pdfUrl == null || pdfUrl.isEmpty
                              ? roomMapAction(context, exam.room)
                              : () {
                                  unawaited(openPdfUrl(pdfUrl));
                                },
                          child: AppHoldMenu(
                            items: (context) {
                              final name = '${section.courseCode} $label';
                              final startsAt = AppTime.parseDateTime(
                                exam.date,
                                exam.startTime,
                              );
                              final id =
                                  '${section.sectionId}-${isMidterm ? 'mid' : 'final'}';
                              return [
                                if (startsAt != null && !isDone)
                                  alarmMenuItem(
                                    context,
                                    'exam_$id',
                                    name: name,
                                    onSet: () => setExamAlarm(
                                      id: id,
                                      name: name,
                                      startsAt: startsAt,
                                    ),
                                  ),
                                ?roomMapItem(context, exam.room),
                                AppMenuItem(
                                  label: 'Share',
                                  icon: Icons.ios_share_rounded,
                                  onSelected: () => shareAppText(
                                    context,
                                    [
                                      '$name Exam, Section ${section.sectionName}',
                                      dateLabel,
                                      ExamCard.formatExamTime(
                                        exam.startTime,
                                        exam.endTime,
                                      ),
                                      'Room ${ExamCard.formatExamRoom(exam.room)}',
                                    ].join('\n'),
                                  ),
                                ),
                              ];
                            },
                            child: RepaintBoundary(
                              child: ExamCard(
                                highlightKey: isHighlighted
                                    ? _highlightScroll.highlightKey
                                    : null,
                                isHighlighted: isHighlighted,
                                courseCode: section.courseCode,
                                sectionName: section.sectionName,
                                startTime: exam.startTime,
                                endTime: exam.endTime,
                                roomNumber: exam.room,
                                faculties: section.faculties,
                                consumedSeat: section.consumedSeat,
                                isFinal: !isMidterm,
                                isDone: isDone,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
          }

          unawaited(
            _highlightScroll.scrollToTarget(
              targetToken: highlightedKey,
              onRetryBuild: () {
                if (mounted) {
                  setState(() {});
                }
              },
            ),
          );

          return SelectionArea(
            child: AppRefreshList(
              padding: kCardListPadding,
              onRefresh: _handleRefresh,
              controller: _scrollController,
              children: children,
            ),
          );
        },
      ),
    );
  }

  _ResolvedExamLists _resolvedExamListsFor(
    _ExamScheduleData examData, {
    bool isPastSemester = false,
  }) {
    final minute = DateTime.now().millisecondsSinceEpoch ~/ 60000;
    final cached = _resolvedListsCache;
    if (cached != null &&
        identical(_resolvedForData, examData) &&
        _resolvedForIsPastSemester == isPastSemester &&
        _resolvedForMinute == minute) {
      return cached;
    }

    final sections = examData.sections;
    final overrides = examData.overrides;
    final examService = ExamScheduleService();
    final resolvedBySectionId = <int, ExamSectionResolved>{
      for (final section in sections)
        section.sectionId: examService.resolveSection(
          section: section,
          overrides: overrides,
        ),
    };
    ExamSlot slot(Section section, {required bool isMid}) =>
        resolvedBySectionId[section.sectionId]!.slots[isMid ? 0 : 1];

    bool hasExamValue(Section section, {required bool isMid}) {
      final x = slot(section, isMid: isMid);
      return x.date != null || x.startTime != null;
    }

    final midExams = sections
        .where((s) => hasExamValue(s, isMid: true))
        .toList();
    final finalExams = sections
        .where((s) => hasExamValue(s, isMid: false))
        .toList();

    for (final (exams, isMid) in [(midExams, true), (finalExams, false)]) {
      exams.sort((a, b) {
        final x = slot(a, isMid: isMid);
        final y = slot(b, isMid: isMid);
        final cmp = ExamSorting.compareExamEntries(
          (
            x.type,
            AppTime.parseDateTime(x.date, x.startTime),
            a.courseCode,
            a.sectionName,
          ),
          (
            y.type,
            AppTime.parseDateTime(y.date, y.startTime),
            b.courseCode,
            b.sectionName,
          ),
        );
        return cmp;
      });
    }

    final result = _ResolvedExamLists(
      resolvedBySectionId: resolvedBySectionId,
      midExams: midExams,
      finalExams: finalExams,
    );
    _resolvedForData = examData;
    _resolvedForIsPastSemester = isPastSemester;
    _resolvedForMinute = minute;
    _resolvedListsCache = result;
    return result;
  }
}

class _ResolvedExamLists {
  const _ResolvedExamLists({
    required this.resolvedBySectionId,
    required this.midExams,
    required this.finalExams,
  });

  final Map<int, ExamSectionResolved> resolvedBySectionId;
  final List<Section> midExams;
  final List<Section> finalExams;
}

class _ExamScheduleData {
  const _ExamScheduleData({required this.sections, required this.overrides});

  final List<Section> sections;
  final Map<String, ExamScheduleOverride> overrides;
}
