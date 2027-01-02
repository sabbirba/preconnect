import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/auth.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/api/exam_map.dart';
import 'package:preconnect/api/extra_classes.dart';
import 'package:preconnect/model/friend_schedule.dart';
import 'package:preconnect/model/section_info.dart' as section;
import 'package:preconnect/pages/friend_sections/compare_schedules.dart';
import 'package:preconnect/pages/friend_sections/friend_header.dart';
import 'package:preconnect/pages/shared_widgets/scroll_helper.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/pages/shared_widgets/exam_card.dart';
import 'package:preconnect/pages/shared_widgets/entry_card.dart';
import 'package:preconnect/pages/campus_floors.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/exam_visibility.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/ramadan.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/last_screen.dart';

class FriendDetailPage extends StatefulWidget {
  const FriendDetailPage({
    super.key,
    required this.friend,
    this.displayName,
    this.isFavorite = false,
    this.isRamadan = false,
    required this.onToggleFavorite,
    required this.onEditNickname,
    required this.onDelete,
  });

  final FriendSchedule friend;
  final String? displayName;
  final bool isFavorite;
  final bool isRamadan;
  final Future<void> Function() onToggleFavorite;
  final Future<String?> Function() onEditNickname;
  final Future<bool> Function() onDelete;

  @override
  State<FriendDetailPage> createState() => _FriendDetailPageState();
}

class _FriendDetailPageState extends State<FriendDetailPage>
    with RefreshBusState<FriendDetailPage> {
  late bool _isFavorite = widget.isFavorite;
  late bool _isRamadan = widget.isRamadan;
  late String? _displayName = widget.displayName?.trim().isNotEmpty == true
      ? widget.displayName
      : null;
  final ScrollController _scrollController = ScrollController();
  late final HighlightScrollCoordinator _highlightScroll =
      HighlightScrollCoordinator(scrollController: _scrollController);
  String _currentSemester = '';
  Map<String, ExamScheduleOverride> _examOverrides = {};
  bool _loadingExamOverrides = true;

  @override
  void initState() {
    super.initState();
    _loadCurrentSemester();
    final semester = ExamScheduleService().resolveSemesterSessionId(
      widget.friend.courses,
    );
    if (semester != null && semester > 0) {
      _examOverrides = ExamScheduleService().getOverridesForSemesterSync(
        semester,
      );
      _loadingExamOverrides = _examOverrides.isEmpty;
    }
    _loadExamOverrides();
    bindRefreshBus(_onRefreshSignal);
    LastScreen.reopen(context, 'compare', (_) => _openCompare());
  }

  Future<void> _loadExamOverrides() async {
    try {
      final service = ExamScheduleService();
      final own = service.resolveSemesterSessionId(widget.friend.courses);
      final overrides = await service.getOverridesForSections(
        widget.friend.courses,
        forcedSemesterSessionId: own != null && own > 0
            ? own
            : await resolveCurrentSessionSemesterIdWithRetry(),
      );
      if (mounted) {
        setState(() {
          _examOverrides = overrides;
          _loadingExamOverrides = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingExamOverrides = false);
      }
    }
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    if (!isRefreshingFromAny(const {'exam_schedule', 'datasets'})) return;
    unawaited(_loadExamOverrides());
    unawaited(
      RamadanTiming.isRamadan()
          .then((value) {
            if (mounted && value != _isRamadan) {
              setState(() => _isRamadan = value);
            }
          })
          .catchError((Object _) {}),
    );
  }

  Future<void> _loadCurrentSemester() async {
    final semester =
        await AppStorage.instance.getString(StorageKeys.currentSemester) ?? '';
    if (mounted && semester.isNotEmpty) {
      setState(() {
        _currentSemester = semester;
      });
    }
  }

  String _getSemesterName(FriendSchedule friend) {
    final sem = friend.semester?.trim() ?? '';
    if (sem.isNotEmpty) return formatSemesterTitle(sem);
    return formatSemesterTitle(_currentSemester);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<List<Course>?> _loadMyCourses({bool force = false}) async {
    if (!await AuthService().isLoggedIn()) return null;
    final semesterSessionId = await resolveCurrentSessionSemesterIdWithRetry();
    if (semesterSessionId == null) return null;
    if (force) {
      await ScheduleService().fetchStudentScheduleForSemester(
        semesterSessionId: semesterSessionId,
        fromGet: true,
      );
    }
    final jsonString = await ScheduleService().getStudentScheduleForSemester(
      semesterSessionId: semesterSessionId,
    );
    if (jsonString == null || jsonString.isEmpty) return null;
    final parsed = jsonDecode(jsonString);
    final coursesData = parsed is Map ? parsed['courses'] : parsed;
    final list = coursesData is List ? coursesData : null;
    final courses = list
        ?.whereType<Map>()
        .map((e) => Course.fromJson(e.cast<String, dynamic>()))
        .toList();
    if (courses == null) return null;
    final extras = await ExtraClassesStore()
        .sectionsFor(
          semesterSessionId,
          section.parseSectionsFromScheduleJson(jsonString),
        )
        .catchError((_) => const <section.Section>[]);
    return [
      ...courses,
      ...extras.map((item) => Course.fromJson(item.toJson())),
    ];
  }

  Future<void> _openCompare() async {
    try {
      final myCourses = await _loadMyCourses();
      if (!mounted) return;
      if (myCourses == null || myCourses.isEmpty) {
        showAppBanner('Sign in to compare schedules.');
        return;
      }
      final myPhotoPath =
          (await AppStorage.instance.getString(StorageKeys.photoFilePath) ?? '')
              .trim();
      final myPhotoUrl = ApiConfig.photoUrl(myPhotoPath);
      if (!mounted) return;
      unawaited(
        LastScreen.open<void>(
          context,
          'compare',
          CompareSchedulesPage(
            personalSchedule: myCourses,
            friendItem: widget.friend,
            myPhotoUrl: myPhotoUrl,
            isRamadan: _isRamadan,
            onRefresh: () => _loadMyCourses(force: true),
          ),
        ),
      );
    } catch (_) {
      showAppBanner('Could not read the schedule.');
    }
  }

  String? _pickHighlightedEntryKey(List<Map<String, dynamic>> flatEntries) {
    final now = DateTime.now();
    DateTime? nextStart;
    String? nextKey;

    for (final entry in flatEntries) {
      final day = entry['day']?.toString() ?? '';
      final start = AppTime.toMinutes(entry['startTime']?.toString());
      final end = AppTime.toMinutes(entry['endTime']?.toString());
      final key = entry['entryKey']?.toString();
      final weekday = AppTime.weekdayFromName(day);
      if (key == null || weekday == null || start == null || end == null) {
        continue;
      }

      final occurrence = nextWeeklyOccurrence(
        weekday: weekday,
        startMinutes: start,
        endMinutes: end,
        now: now,
      );
      if (occurrence != null &&
          (nextStart == null || occurrence.isBefore(nextStart))) {
        nextStart = occurrence;
        nextKey = key;
      }
    }

    return nextKey;
  }

  @override
  void didUpdateWidget(covariant FriendDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isFavorite != widget.isFavorite) {
      _isFavorite = widget.isFavorite;
    }
    if (oldWidget.displayName != widget.displayName) {
      _displayName = widget.displayName?.trim().isNotEmpty == true
          ? widget.displayName
          : null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final nameToShow = _displayName?.trim().isNotEmpty == true
        ? _displayName!
        : widget.friend.name;
    final courseCount = uniqueCourseCount(widget.friend.courses);
    final headerTitle = countLabel(courseCount, 'Course');

    return AppPageScaffold(
      title: headerTitle,
      underHeader: true,
      subtitle: 'Schedule',
      actions: [
        IconButton(
          tooltip: _isFavorite ? 'Remove from Favorites' : 'Add to Favorites',
          onPressed: () async {
            setState(() => _isFavorite = !_isFavorite);
            await widget.onToggleFavorite();
          },
          icon: AppIcon(
            _isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
            color: _isFavorite ? AppPalette.favorite : null,
          ),
        ),
        IconButton(
          tooltip: 'Edit Nickname',
          onPressed: () async {
            final updated = await widget.onEditNickname();
            if (!mounted || updated == null) return;
            setState(() => _displayName = updated);
          },
          icon: const AppIcon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: 'Remove Schedule',
          onPressed: () async {
            final navigator = Navigator.of(context);
            final deleted = await widget.onDelete();
            if (!mounted || !deleted) return;
            navigator.maybePop();
          },
          icon: const AppIcon(Icons.delete_outline_rounded),
        ),
      ],
      body: AppPageList(
        padding: kCardListPadding,
        controller: _scrollController,
        children: [
          AppCard(
            child: Row(
              children: [
                FriendAvatar(
                  name: widget.friend.name,
                  photoUrl: widget.friend.photoUrl,
                ),
                const Gap(12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nameToShow,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                      (() {
                        final semesterName = _getSemesterName(
                          widget.friend,
                        ).toUpperCase();
                        final subtitleText = [
                          if (widget.friend.id.isNotEmpty) widget.friend.id,
                          if (semesterName.isNotEmpty) semesterName,
                        ].join(' • ');
                        if (subtitleText.isNotEmpty) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              subtitleText,
                              style: TextStyle(
                                fontSize: 11,
                                color: textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      })(),
                    ],
                  ),
                ),
                if (widget.friend.courses.isNotEmpty)
                  IconButton(
                    tooltip: 'Compare Schedules',
                    style: appCompactIconButtonStyle(
                      foregroundColor: AppPalette.primary,
                      borderColor: AppPalette.primary.withValues(alpha: 0.6),
                      borderRadius: 12,
                    ),
                    onPressed: _openCompare,
                    icon: const AppIcon(Icons.compare_arrows_rounded),
                  ),
              ],
            ),
          ),
          const Gap(16),
          if (widget.friend.courses.isEmpty)
            AppCard(
              child: Center(
                child: Text(
                  'No schedule shared.',
                  style: TextStyle(color: textSecondary),
                ),
              ),
            )
          else ...[
            ..._buildScheduleByDay(),
            ..._buildExamSchedule(),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildScheduleByDay() {
    final Map<String, List<Map<String, dynamic>>> grouped = {};
    final flatEntries = <Map<String, dynamic>>[];

    for (final course in widget.friend.courses) {
      for (final schedule in course.schedule) {
        final adjusted = RamadanTiming.adjustRange(
          schedule.startTime,
          schedule.endTime,
          isRamadan: _isRamadan,
        );
        final day = schedule.day.trim().isEmpty
            ? schedule.day
            : schedule.day[0].toUpperCase() +
                  schedule.day.substring(1).toLowerCase();
        grouped.putIfAbsent(day, () => []).add({
          'course': course,
          'schedule': schedule,
          'day': day,
          'courseCode': course.courseCode,
          'sectionName': course.sectionName,
          'roomNumber': course.roomNumber,
          'faculties': course.faculties,
          'startTime': adjusted.startTime,
          'endTime': adjusted.endTime,
          'entryKey':
              '$day|${course.courseCode}|${adjusted.startTime}|${adjusted.endTime}',
        });
        flatEntries.add({
          'course': course,
          'schedule': schedule,
          'day': day,
          'startTime': adjusted.startTime,
          'endTime': adjusted.endTime,
          'entryKey':
              '$day|${course.courseCode}|${adjusted.startTime}|${adjusted.endTime}',
        });
      }
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final renderedSections = <(String, DateTime)>[];
    for (var dayOffset = 0; dayOffset < 7; dayOffset++) {
      final date = today.add(Duration(days: dayOffset));
      final day = formatWeekdayTitle(AppTime.weekdayNames[date.weekday - 1]);
      if (!grouped.containsKey(day)) continue;
      renderedSections.add((day, date));
    }

    final widgets = <Widget>[];
    final highlightedEntryKey = _pickHighlightedEntryKey(flatEntries);
    final targetIndex = highlightedEntryKey == null
        ? null
        : flatEntries.indexWhere(
            (entry) => entry['entryKey'] == highlightedEntryKey,
          );
    _highlightScroll.clearHighlightKey();
    for (final sectionInfo in renderedSections) {
      final day = sectionInfo.$1;
      final dayDate = sectionInfo.$2;
      final dayDateLabel = formatLongDate(dayDate);
      final entries = grouped[day]!;
      entries.sort((a, b) {
        final aStart = AppTime.toMinutes(a['startTime']?.toString()) ?? 24 * 60;
        final bStart = AppTime.toMinutes(b['startTime']?.toString()) ?? 24 * 60;
        if (aStart != bStart) return aStart.compareTo(bStart);
        final aEnd = AppTime.toMinutes(a['endTime']?.toString()) ?? 24 * 60;
        final bEnd = AppTime.toMinutes(b['endTime']?.toString()) ?? 24 * 60;
        if (aEnd != bEnd) return aEnd.compareTo(bEnd);
        return (a['courseCode']?.toString() ?? '').compareTo(
          b['courseCode']?.toString() ?? '',
        );
      });
      widgets.add(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                AppSectionTitle(title: day),
                if (dayDateLabel.isNotEmpty)
                  AppSectionTitle(title: dayDateLabel),
              ],
            ),
            const Gap(12),
            ...entries.map((entry) {
              final isHighlighted = entry['entryKey'] == highlightedEntryKey;
              _highlightScroll.markHighlighted(isHighlighted);
              final section.Section course = entry['course'];
              final section.ClassSchedule schedule = entry['schedule'];
              final room = roomForDay(course.roomNumber, schedule.day);
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ScheduleEntryCard(
                  key: isHighlighted ? _highlightScroll.highlightKey : null,
                  sectionName: course.sectionName,
                  courseCode: course.courseCode,
                  schedule: schedule,
                  isRamadan: _isRamadan,
                  roomNumber: room,
                  faculties: course.faculties,
                  consumedSeat: course.consumedSeat,
                  courseType: course.courseType,
                  onTap: roomMapAction(context, room),
                  highlighted: isHighlighted,
                  highlightColor: AppPalette.primary,
                ),
              );
            }),
            const Gap(6),
          ],
        ),
      );
    }
    if (highlightedEntryKey != null) {
      unawaited(
        _highlightScroll.scrollToTarget(
          targetToken: highlightedEntryKey,
          targetIndex: targetIndex,
          itemCount: flatEntries.length,
          onRetryBuild: () {
            if (mounted) {
              setState(() {});
            }
          },
        ),
      );
    }
    return widgets;
  }

  List<Widget> _buildExamSchedule() {
    if (_loadingExamOverrides) {
      return const [Gap(16), Center(child: AppSpinner())];
    }
    final exams = [
      for (final course in widget.friend.courses)
        for (final slot
            in ExamScheduleService()
                .resolveSection(
                  section: course,
                  overrides: _examOverrides,
                  studentId: widget.friend.id,
                )
                .slots)
          if ((slot.date ?? '').trim().isNotEmpty) (course, slot),
    ];
    exams.sort((a, b) {
      if (a.$2.isFinal != b.$2.isFinal) return a.$2.isFinal ? 1 : -1;
      return ExamSorting.compareExamEntries(
        (
          a.$2.type,
          AppTime.parseDateTime(a.$2.date, a.$2.startTime),
          a.$1.courseCode,
          a.$1.sectionName,
        ),
        (
          b.$2.type,
          AppTime.parseDateTime(b.$2.date, b.$2.startTime),
          b.$1.courseCode,
          b.$1.sectionName,
        ),
      );
    });

    return [
      for (final (course, slot) in exams)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSectionHeader(
                title: ExamCard.formatExamDate(slot.date),
                trailing: slot.type,
                trailingColor: ExamCard.typeColor(isFinal: slot.isFinal),
              ),
              const Gap(6),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: slot.pdfUrl == null || slot.pdfUrl!.isEmpty
                      ? roomMapAction(context, slot.room)
                      : () {
                          unawaited(openPdfUrl(slot.pdfUrl!));
                        },
                  child: ExamCard(
                    courseCode: course.courseCode,
                    sectionName: course.sectionName,
                    startTime: slot.startTime,
                    endTime: slot.endTime,
                    roomNumber: slot.room,
                    faculties: course.faculties,
                    consumedSeat: course.consumedSeat,
                    isFinal: slot.isFinal,
                    isDone: !ExamVisibility.isUpcomingOrOngoingSchedule(
                      date: slot.date,
                      start: slot.startTime,
                      end: slot.endTime,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
  }
}
