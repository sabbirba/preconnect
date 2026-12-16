import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/tools/ios_alarm.dart';
import 'package:intl/intl.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/api/custom_schedules.dart';
import 'package:preconnect/model/custom_schedule.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/pages/custom_sections/editor_sheet.dart'
    show showCustomSchedulesEditorSheet;
import 'package:preconnect/pages/custom_sections/schedules_shared.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/android_alarm.dart';

class CustomSchedulesPage extends StatefulWidget {
  const CustomSchedulesPage({super.key});

  static Future<void> preload() async {
    await _CustomSchedulesPageState.preloadData();
  }

  @override
  State<CustomSchedulesPage> createState() => _CustomSchedulesPageState();
}

class _CustomSchedulesPageState extends State<CustomSchedulesPage>
    with RefreshBusState, WidgetsBindingObserver {
  static final CachedPageController<List<CustomSchedule>> itemsCache =
      CachedPageController<List<CustomSchedule>>(({
        bool forceRefresh = false,
      }) async {
        final service = CustomSchedulesService();
        try {
          final items = await service.getItems(forceRefresh: forceRefresh);
          return await service.autoCompleteOverdueItems(items);
        } catch (_) {
          return await service.getCachedItems() ?? const <CustomSchedule>[];
        }
      });
  static final PreloadCache<List<CustomSchedulesCourseOption>> _courseOptions =
      PreloadCache<List<CustomSchedulesCourseOption>>();
  static Future<void>? _preloadFuture;

  late Future<List<CustomSchedule>> _future;
  List<CustomSchedule>? _latestItems;
  List<CustomSchedulesCourseOption> _latestCourseOptions =
      const <CustomSchedulesCourseOption>[];
  Future<List<CustomSchedulesCourseOption>>? _courseOptionsLoadInFlight;
  bool _isBusy = false;
  List<CustomSchedule>? _dayGroupsForItems;
  List<_MyDayGroup>? _dayGroupsCache;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _latestItems = itemsCache.value;
    if (_courseOptions.value != null) {
      _latestCourseOptions = _courseOptions.value!;
    }
    _future = itemsCache.value == null
        ? _loadItems()
        : Future<List<CustomSchedule>>.value(itemsCache.value!);
    unawaited(_warmAndBind());
    unawaited(_primeCachedItems());
    bindRefreshBus(_onRefreshSignal);
  }

  Future<void> _warmAndBind() async {
    await preloadData();
    if (!mounted) return;
    setState(() {
      _future = Future<List<CustomSchedule>>.value(
        itemsCache.value ?? const <CustomSchedule>[],
      );
      _latestItems = itemsCache.value;
      if (_courseOptions.value != null) {
        _latestCourseOptions = _courseOptions.value!;
      }
    });
  }

  static Future<void> preloadData({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        itemsCache.value != null &&
        _courseOptions.value != null &&
        _courseOptions.value!.isNotEmpty) {
      return;
    }
    if (!forceRefresh) {
      final inFlight = _preloadFuture;
      if (inFlight != null) {
        await inFlight;
        return;
      }
    }

    final future = _loadPreloadData(forceRefresh: forceRefresh);
    _preloadFuture = future;
    try {
      await future;
    } finally {
      if (identical(_preloadFuture, future)) {
        _preloadFuture = null;
      }
    }
  }

  static Future<void> _loadPreloadData({bool forceRefresh = false}) async {
    itemsCache.value = await itemsCache.load(forceRefresh: forceRefresh);

    try {
      _courseOptions.value = await _courseOptionsForCurrentSemester();
    } catch (_) {
      _courseOptions.value ??= const <CustomSchedulesCourseOption>[];
    }
  }

  static Future<List<CustomSchedulesCourseOption>>
  _courseOptionsForCurrentSemester() async {
    final semesterId = await resolveCurrentSessionSemesterIdWithRetry();
    if (semesterId == null) return const <CustomSchedulesCourseOption>[];
    final sections = await ScheduleService().getUnifiedStudentSchedule(
      semesterSessionId: semesterId,
    );
    return courseOptionsFromSections(sections);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unbindRefreshBus(_onRefreshSignal);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(_refresh(forceRefresh: true, notify: false));
    }
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    if (isRefreshingFrom('schedule')) return;
    if (isRefreshingFrom('cache_cleared')) {
      if (mounted) {
        setState(() {
          _future = CustomSchedulesService().getItems(forceRefresh: true);
        });
      }
      return;
    }
    if (isRefreshingFromAny(RefreshBus.outsideSchedules)) return;
    unawaited(_refresh(forceRefresh: false, notify: false));
  }

  Future<List<CustomSchedule>> _loadItems({bool forceRefresh = false}) async {
    return itemsCache.load(forceRefresh: forceRefresh);
  }

  Future<void> _primeCachedItems() async {
    if (itemsCache.value != null) {
      if (!mounted) return;
      setState(() {
        _latestItems = itemsCache.value;
      });
      return;
    }
    final cached = await CustomSchedulesService().getCachedItems();
    if (!mounted || cached == null) return;
    setState(() {
      _latestItems = cached;
    });
    itemsCache.value = cached;
  }

  Future<List<CustomSchedulesCourseOption>> _loadCourseOptions({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _courseOptions.value != null &&
        _courseOptions.value!.isNotEmpty) {
      if (_latestCourseOptions.isEmpty && mounted) {
        setState(() {
          _latestCourseOptions = _courseOptions.value!;
        });
      }
      return _courseOptions.value!;
    }
    if (!forceRefresh && _latestCourseOptions.isNotEmpty) {
      return _latestCourseOptions;
    }
    if (_courseOptionsLoadInFlight != null) {
      return _courseOptionsLoadInFlight!;
    }

    final loadFuture = () async {
      try {
        final options = await _courseOptionsForCurrentSemester();
        if (mounted) {
          setState(() {
            _latestCourseOptions = options;
          });
        }
        _courseOptions.value = options;
        return options;
      } catch (_) {
        return const <CustomSchedulesCourseOption>[];
      } finally {
        _courseOptionsLoadInFlight = null;
      }
    }();

    _courseOptionsLoadInFlight = loadFuture;
    return loadFuture;
  }

  Future<void> _refresh({bool forceRefresh = true, bool notify = true}) async {
    if (_isBusy) return;
    if (notify && !mounted) return;
    setState(() {
      _isBusy = true;
      _future = _loadItems(forceRefresh: forceRefresh);
    });
    unawaited(_loadCourseOptions(forceRefresh: forceRefresh));
    try {
      final items = await _future;
      if (!mounted) return;
      setState(() {
        _latestItems = items;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _openEditor({CustomSchedule? item}) async {
    final currentContext = context;
    var courseOptions = _latestCourseOptions;
    if (courseOptions.isEmpty) {
      final syncSections = ScheduleService().getStudentSectionsSync();
      courseOptions = syncSections != null && syncSections.isNotEmpty
          ? courseOptionsFromSections(syncSections)
          : await _loadCourseOptions();
    }
    if (!currentContext.mounted) return;
    final draft = await showCustomSchedulesEditorSheet(
      currentContext,
      item: item,
      courseOptions: courseOptions,
      onDelete: item == null ? null : () => _deleteItem(item),
      onToggleDone: item == null
          ? null
          : (isDone) => _setDoneStatus(item, isDone),
      onSetAlarm:
          ({
            required String courseCode,
            required String title,
            required DateTime reminderAt,
          }) {
            return _setMyAlarm(
              context: currentContext,
              alarmKey: item == null
                  ? 'custom_${reminderAt.millisecondsSinceEpoch}'
                  : 'custom_${item.itemId}',
              courseCode: courseCode,
              title: title,
              reminderAt: reminderAt,
            );
          },
    );
    if (draft == null || !mounted) return;

    final kindLabel = personalSchedulesFormatKind(draft.kind);
    try {
      final normalizedTitle = _normalizeMyTitleForSave(draft.title);
      if (item == null) {
        await CustomSchedulesService().createItem(
          kind: draft.kind,
          title: normalizedTitle,
          startTime: draft.startTime,
          endTime: draft.endTime,
          reminderAt: draft.reminderAt,
          courseCode: draft.courseCode,
          sectionName: draft.sectionName,
          notes: draft.notes,
          isDone: draft.isDone,
        );
        showAppBanner('$kindLabel added.');
      } else {
        await CustomSchedulesService().updateItem(
          itemId: item.itemId,
          kind: draft.kind,
          title: normalizedTitle,
          startTime: draft.startTime,
          endTime: draft.endTime,
          clearEndTime: draft.endTime == null,
          reminderAt: draft.reminderAt,
          clearReminderAt: false,
          courseCode: draft.courseCode,
          sectionName: draft.sectionName,
          notes: draft.notes,
          isDone: draft.isDone,
        );
        showAppBanner('$kindLabel updated.');
      }
      RefreshBus.instance.notify(reason: 'schedule');
      await _refresh(forceRefresh: true, notify: false);
    } catch (_) {
      showAppBanner('Could not save ${kindLabel.toLowerCase()}.');
    }
  }

  Future<void> _setDoneStatus(CustomSchedule item, bool done) async {
    if (item.isDone == done) return;
    final currentContext = context;
    if (_isBusy) return;
    final previousItems = _latestItems;
    if (previousItems != null) {
      final optimistic = previousItems
          .map(
            (entry) => entry.itemId == item.itemId
                ? entry.copyWith(isDone: done)
                : entry,
          )
          .toList();
      optimistic.sort(CustomSchedule.compare);
      setState(() {
        _latestItems = optimistic;
      });
    }
    setState(() {
      _isBusy = true;
    });
    try {
      final updated = await CustomSchedulesService().updateItem(
        itemId: item.itemId,
        isDone: done,
      );
      if (mounted && _latestItems != null) {
        final merged = _latestItems!
            .map((entry) => entry.itemId == updated.itemId ? updated : entry)
            .toList();
        merged.sort(CustomSchedule.compare);
        setState(() {
          _latestItems = merged;
        });
      }
      if (!currentContext.mounted) return;
      showAppBanner(done ? 'Marked as done.' : 'Marked as pending.');
      RefreshBus.instance.notify(reason: 'schedule');
      await _refresh(forceRefresh: false, notify: false);
    } catch (_) {
      if (mounted && previousItems != null) {
        setState(() {
          _latestItems = previousItems;
        });
      }
      showAppBanner(
        'Could not update ${personalSchedulesFormatKind(item.kind).toLowerCase()}.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _deleteItem(CustomSchedule item) async {
    final currentContext = context;
    final kindLabel = personalSchedulesFormatKind(item.kind).toLowerCase();

    final deleted = await showAppConfirmationWithActionDialog(
      currentContext,
      icon: Icons.delete_outline_rounded,
      title: 'Delete $kindLabel?',
      message:
          'This removes the ${kindLabel.toLowerCase()} from your schedule.',
      confirmLabel: 'Delete',
      confirmColor: AppPalette.danger,
      onConfirm: () async {
        await CustomSchedulesService().deleteItem(item.itemId);
        await IosAlarm.cancel('custom_${item.itemId}');
      },
    );

    if (!deleted || !currentContext.mounted) return;

    try {
      showAppBanner('${personalSchedulesFormatKind(item.kind)} deleted.');
      RefreshBus.instance.notify(reason: 'schedule');
      await _refresh(forceRefresh: true, notify: false);
    } catch (_) {
      showAppBanner('Could not refresh your schedules.');
    }
  }

  Future<void> _setMyAlarm({
    required BuildContext context,
    required String alarmKey,
    required String courseCode,
    required String title,
    required DateTime reminderAt,
  }) async {
    if (kIsWeb) {
      if (!context.mounted) return;
      showAppBanner('Alarm setup is not available on web.');
      return;
    }
    if (reminderAt.isBefore(DateTime.now())) return;

    final labelCode = courseCode.trim().isNotEmpty
        ? courseCode.trim().toUpperCase()
        : 'My';
    final trimmedTitle = title.trim();
    final message = trimmedTitle.isEmpty
        ? labelCode
        : '$labelCode $trimmedTitle';

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final set = await IosAlarm.set(alarmKey, title: message, at: reminderAt);
      showAppBanner(set ? 'Alarm set.' : 'Could not set the alarm.');
      return;
    }

    try {
      final opened = await AndroidAlarm.set(
        hour: reminderAt.hour,
        minute: reminderAt.minute,
        message: message,
      );
      if (opened != true) {
        throw Exception('Could not open the alarm.');
      }
      showAppBanner('Alarm opened in the Clock app.');
    } catch (_) {
      showAppBanner('Could not open the alarm.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: 'Custom',
      underHeader: true,
      subtitle: 'Schedules',
      icon: Icons.event_note_outlined,
      actions: [
        IconButton(
          tooltip: 'Add Schedule',
          onPressed: _openEditor,
          icon: const AppIcon(Icons.add_rounded),
        ),
      ],
      body: FutureBuilder<List<CustomSchedule>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError && _latestItems == null) {
            return buildRefreshErrorState(
              onRefresh: () => _refresh(forceRefresh: true),
              topSpacing: 180,
              error: snapshot.error,
            );
          }

          final items =
              _latestItems ?? snapshot.data ?? const <CustomSchedule>[];
          final dayGroups = _dayGroupsFor(items);

          if (items.isEmpty) {
            return AppRefreshList(
              onRefresh: () => _refresh(forceRefresh: true),
              children: [
                const Gap(120),
                _MyContentWrap(
                  child: AppEmptyState(
                    icon: Icons.edit_calendar_outlined,
                    title: 'No Custom Schedules Yet',
                    message: 'Add your own classes and events.',
                    action: AppActionButton(
                      onPressed: _openEditor,
                      icon: Icons.add_rounded,
                      label: 'Add Schedule',
                    ),
                  ),
                ),
              ],
            );
          }

          return AppRefreshScroll(
            onRefresh: () => _refresh(forceRefresh: true),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
            child: _MyContentWrap(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (
                    var groupIndex = 0;
                    groupIndex < dayGroups.length;
                    groupIndex++
                  ) ...[
                    if (groupIndex > 0) const Gap(12),
                    _DayDateHeader(date: dayGroups[groupIndex].date),
                    const Gap(8),
                    ...dayGroups[groupIndex].items.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AppSwipeDelete(
                          key: ValueKey('custom-${item.itemId}'),
                          onDelete: () => _deleteItem(item),
                          child: AppHoldMenu(
                            items: (_) => [
                              AppMenuItem(
                                label: 'Edit',
                                icon: Icons.edit_outlined,
                                onSelected: () => _openEditor(item: item),
                              ),
                              AppMenuItem(
                                label: item.isDone
                                    ? 'Mark as Pending'
                                    : 'Mark as Done',
                                icon: Icons.done_all_rounded,
                                onSelected: () =>
                                    _setDoneStatus(item, !item.isDone),
                              ),
                              AppMenuItem(
                                label: 'Delete',
                                icon: Icons.delete_outline_rounded,
                                destructive: true,
                                onSelected: () => _deleteItem(item),
                              ),
                            ],
                            child: _UpcomingScheduleItemCard(
                              item: item,
                              sectionBadgeLabel:
                                  _personalSchedulesSectionBadgeLabel(
                                    item,
                                    _latestCourseOptions,
                                  ),
                              onTap: () => _openEditor(item: item),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<_MyDayGroup> _dayGroupsFor(List<CustomSchedule> items) {
    final cached = _dayGroupsCache;
    if (cached != null && identical(_dayGroupsForItems, items)) {
      return cached;
    }
    final groups = _groupItemsByDay(items);
    _dayGroupsForItems = items;
    _dayGroupsCache = groups;
    return groups;
  }

  List<_MyDayGroup> _groupItemsByDay(List<CustomSchedule> items) {
    final grouped = <DateTime, List<CustomSchedule>>{};
    for (final item in items) {
      final localDueAt = item.startTime.toLocal();
      final date = DateTime(localDueAt.year, localDueAt.month, localDueAt.day);
      grouped.putIfAbsent(date, () => <CustomSchedule>[]).add(item);
    }

    final groups =
        grouped.entries
            .map(
              (entry) => _MyDayGroup(
                date: entry.key,
                items: List<CustomSchedule>.from(entry.value)
                  ..sort(CustomSchedule.compare),
              ),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));

    return groups;
  }
}

class _MyContentWrap extends StatelessWidget {
  const _MyContentWrap({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: child,
      ),
    );
  }
}

class _MyDayGroup {
  const _MyDayGroup({required this.date, required this.items});

  final DateTime date;
  final List<CustomSchedule> items;
}

class _DayDateHeader extends StatelessWidget {
  const _DayDateHeader({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final weekdayLabel = formatWeekdayTitle(DateFormat('EEEE').format(date));
    return AppSectionHeader(
      title: weekdayLabel,
      trailing: formatLongDate(date),
    );
  }
}

class _UpcomingScheduleItemCard extends StatelessWidget {
  const _UpcomingScheduleItemCard({
    required this.item,
    required this.sectionBadgeLabel,
    required this.onTap,
  });

  final CustomSchedule item;
  final String sectionBadgeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = _personalSchedulesCardTitle(item.title);
    final startTime = item.startTime.toLocal();
    final endTime = item.endTime?.toLocal();
    final isComplete = item.isDone || !startTime.isAfter(DateTime.now());
    final titleStyle = TextStyle(
      fontWeight: FontWeight.w600,
      decoration: isComplete ? TextDecoration.lineThrough : null,
      color: isComplete
          ? AppPalette.textSecondary(context)
          : AppPalette.textPrimary(context),
    );
    final timeColor = isComplete
        ? AppPalette.textSecondary(context)
        : AppPalette.textPrimary(context);

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      splashFactory: NoSplash.splashFactory,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      onTap: onTap,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Align(
                  alignment: Alignment.center,
                  child: SectionBadge(
                    label: sectionBadgeLabel,
                    color: AppPalette.primary,
                  ),
                ),
                const Gap(12),
                Expanded(
                  flex: 7,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [TextSpan(text: title, style: titleStyle)],
                        ),
                      ),
                      const Gap(4),
                      Text(
                        '${DateFormat('d MMM').format(startTime)} • '
                        '${endTime == null ? DateFormat('h:mm a').format(startTime) : '${DateFormat('h:mm a').format(startTime)} - ${DateFormat('h:mm a').format(endTime)}'}',
                        style: TextStyle(
                          color: timeColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const Gap(12),
              ],
            ),
            if (item.notes.trim().isNotEmpty) ...[
              const Gap(12),
              Divider(
                height: 1,
                thickness: 1,
                color: AppPalette.textSecondary(
                  context,
                ).withValues(alpha: 0.14),
              ),
              const Gap(8),
              Text(
                item.notes.trim(),
                softWrap: true,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: AppPalette.textSecondary(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _personalSchedulesCardTitle(String rawTitle) {
  return personalSchedulesCardTitle(rawTitle);
}

String _normalizeMyTitleForSave(String rawTitle) {
  return personalSchedulesNormalizeTitleForSave(rawTitle);
}

String _personalSchedulesSectionBadgeLabel(
  CustomSchedule item,
  List<CustomSchedulesCourseOption> courseOptions,
) {
  return personalSchedulesSectionBadgeLabel(item, courseOptions);
}
