import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/calendar.dart';
import 'package:preconnect/model/calendar_info.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/holiday.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:preconnect/tools/string_utils.dart';

CalendarEntry? currentOrUpcomingCalendarEntry(
  Iterable<CalendarEntry> items,
  DateTime now,
) {
  CalendarEntry? target;
  DateTime? targetTime;
  for (final item in items) {
    if (item.isCancelled) continue;
    final date = AppTime.parseDate(item.primaryDate);
    if (date == null) continue;
    final day = DateTime(date.year, date.month, date.day);
    final today = DateTime(now.year, now.month, now.day);
    if (day.isBefore(today)) continue;

    DateTime effectiveTime;
    final start = AppTime.parseDateTime(item.primaryDate, item.startTime);
    final end = AppTime.parseDateTime(item.primaryDate, item.endTime);
    if (day == today) {
      if (end != null && end.isBefore(now)) continue;
      if (start == null) {
        effectiveTime = now;
      } else {
        effectiveTime = start.isAfter(now) ? start : now;
      }
    } else {
      effectiveTime = start ?? day;
    }
    if (targetTime == null || effectiveTime.isBefore(targetTime)) {
      target = item;
      targetTime = effectiveTime;
    }
  }
  return target;
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> with RefreshBusState {
  late Future<CalendarFeed?> _future;
  CalendarFeed? _lastFeed;
  bool _isRefreshing = false;
  final ScrollController _scrollController = ScrollController();
  static const Key _centerKey = ValueKey('calendar-center');

  @override
  void initState() {
    super.initState();
    final syncFeed = CalendarService().getCachedCalendarSync();
    if (syncFeed != null) {
      _lastFeed = syncFeed;
      _future = Future<CalendarFeed?>.value(syncFeed);
    } else {
      _future = CalendarService().getCalendar();
    }
    unawaited(_loadCachedFeed());
    bindRefreshBus(_onRefreshSignal);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    unbindRefreshBus(_onRefreshSignal);
    super.dispose();
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    if (isRefreshingFrom('calendar')) return;
    if (isRefreshingFromAny(RefreshBus.outsideSchedules)) return;
    _refresh(notify: false);
  }

  Future<void> _loadCachedFeed() async {
    final cached = await CalendarService().getCachedCalendar();
    if (!mounted || cached == null || _lastFeed != null) return;
    setState(() {
      _lastFeed = cached;
    });
  }

  Future<void> _refresh({bool notify = true}) async {
    if (_isRefreshing) return;
    setState(() {
      _isRefreshing = true;
    });
    final next = CalendarService().fetchCalendar(fallback: _lastFeed);
    setState(() {
      _future = next;
    });
    final refreshed = await next;
    if (!mounted) return;
    setState(() {
      _lastFeed = refreshed;
      _isRefreshing = false;
    });
    if (notify) {
      RefreshBus.instance.notify(reason: 'calendar');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: 'Events',
      underHeader: true,
      subtitle: 'Academic Calendar',
      icon: Icons.calendar_today_outlined,
      actions: [
        AppRefreshButton(onPressed: () => _refresh(), isLoading: _isRefreshing),
      ],
      body: FutureBuilder<CalendarFeed?>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError && _lastFeed == null) {
            return buildRefreshErrorState(
              onRefresh: _refresh,
              topSpacing: 180,
              error: snapshot.error,
            );
          }

          final feed = _lastFeed ?? snapshot.data;
          if (snapshot.connectionState == ConnectionState.waiting &&
              feed == null) {
            return buildRefreshLoadingState(
              onRefresh: _refresh,
              topSpacing: 180,
            );
          }
          final items = feed?.items ?? const <CalendarEntry>[];
          if (items.isEmpty) {
            return buildRefreshEmptyState(
              onRefresh: _refresh,
              topSpacing: 180,
              message: 'No calendar data available.',
            );
          }

          final grouped = _groupByDate(items);
          final sortedDates = grouped.keys.toList()..sort();
          final targetItem = currentOrUpcomingCalendarEntry(
            items,
            DateTime.now(),
          );
          final targetDateValue = targetItem == null
              ? null
              : AppTime.parseDate(targetItem.primaryDate);
          final targetDate = targetDateValue == null
              ? null
              : DateTime(
                  targetDateValue.year,
                  targetDateValue.month,
                  targetDateValue.day,
                );
          final targetIndex = targetDate == null
              ? null
              : sortedDates.indexOf(targetDate);
          final centerIndex = targetIndex == null || targetIndex < 0
              ? sortedDates.length - 1
              : targetIndex;
          Widget section(DateTime date) {
            final dateItems = grouped[date]!;
            return Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSectionHeader(
                    title: formatRelativeDayLabel(date, includeTomorrow: true),
                    trailing: formatLongDate(date),
                  ),
                  const Gap(12),
                  for (final item in dateItems)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _CalendarCard(
                        item: item,
                        isHighlighted:
                            targetDate == date && identical(item, targetItem),
                      ),
                    ),
                ],
              ),
            );
          }

          final bottomPadding = appScrollPadding(
            context,
            const EdgeInsets.only(bottom: 28),
          ).bottom;
          final topInset = AppTopInset.of(context);
          final list = LayoutBuilder(
            builder: (context, constraints) => CustomScrollView(
              controller: _scrollController,
              center: _centerKey,
              anchor: topInset / constraints.maxHeight,
              physics: appCupertino
                  ? const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    )
                  : const AlwaysScrollableScrollPhysics(),
              scrollCacheExtent: const ScrollCacheExtent.pixels(
                kListCacheExtent,
              ),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  sliver: SliverList.builder(
                    itemCount: centerIndex,
                    itemBuilder: (context, index) =>
                        section(sortedDates[centerIndex - 1 - index]),
                  ),
                ),
                SliverPadding(
                  key: _centerKey,
                  padding: EdgeInsets.fromLTRB(14, 8, 14, bottomPadding),
                  sliver: SliverList.builder(
                    itemCount: sortedDates.length - centerIndex,
                    itemBuilder: (context, index) =>
                        section(sortedDates[centerIndex + index]),
                  ),
                ),
              ],
            ),
          );
          return appCupertino
              ? list
              : RefreshIndicator(
                  onRefresh: _refresh,
                  edgeOffset: topInset,
                  child: list,
                );
        },
      ),
    );
  }

  Map<DateTime, List<CalendarEntry>> _groupByDate(List<CalendarEntry> items) {
    final grouped = <DateTime, List<CalendarEntry>>{};
    for (final item in items) {
      final raw = item.primaryDate.trim();
      final parsed = DateTime.tryParse(raw);
      if (parsed == null) continue;
      final key = DateTime(parsed.year, parsed.month, parsed.day);
      grouped.putIfAbsent(key, () => <CalendarEntry>[]).add(item);
    }
    for (final entries in grouped.values) {
      entries.sort((a, b) {
        final aStart = AppTime.toMinutes(a.startTime) ?? -1;
        final bStart = AppTime.toMinutes(b.startTime) ?? -1;
        if (aStart != bStart) return aStart.compareTo(bStart);
        return a.label.compareTo(b.label);
      });
    }
    return grouped;
  }
}

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({required this.item, this.isHighlighted = false});

  final CalendarEntry item;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    final badge = _badgeLabel(item);
    final badgeColor = _badgeColor(item.typeKey);
    final timeLabel = _timeLabel(item);
    final roomLabel = item.roomNumber.isNotEmpty
        ? item.roomNumber
        : item.roomName;
    final trailing = roomLabel.isNotEmpty ? roomLabel : item.place;
    final trailingSub = item.building.isNotEmpty
        ? item.building
        : item.sessionLabel;

    return AppCard(
      isHighlighted: isHighlighted,
      highlightColor: AppPalette.primary,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionBadge(
            label: badge,
            color: badgeColor,
            formatLabel: false,
            fontSize: badge.length > 2 ? 12 : 14,
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildTitle(context, item),
                const Gap(4),
                Text(
                  timeLabel,
                  style: TextStyle(
                    color: AppPalette.textPrimary(context),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (item.department.isNotEmpty ||
                    item.faculty.isNotEmpty ||
                    item.actor.isNotEmpty) ...[
                  const Gap(2),
                  RichText(
                    text: TextSpan(
                      style: TextStyle(color: textSecondary, fontSize: 11),
                      children: [
                        if (item.faculty.isNotEmpty)
                          TextSpan(
                            text: item.faculty,
                            style: TextStyle(
                              color: AppPalette.textPrimary(context),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        if (item.department.isNotEmpty)
                          TextSpan(
                            text:
                                '${item.faculty.isNotEmpty ? ' • ' : ''}${displayTitle(item.department)}',
                          ),
                        if (item.actor.isNotEmpty)
                          TextSpan(
                            text:
                                '${item.faculty.isNotEmpty || item.department.isNotEmpty ? ' • ' : ''}${item.actor}',
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Gap(12),
          if (trailing.trim().isNotEmpty)
            SizedBox(
              width: 96,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    trailing,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: AppPalette.textPrimary(context),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (trailingSub.trim().isNotEmpty) ...[
                    const Gap(2),
                    Text(
                      trailingSub,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _badgeLabel(CalendarEntry item) {
    final key = item.typeKey.toUpperCase();
    final courseToken = _courseToken(item);
    if (key.contains('CLASS') && courseToken != null) {
      final match = RegExp(r'-(\d+)$').firstMatch(courseToken);
      if (match != null) return match.group(1) ?? 'CLS';
    }
    if (key.contains('MID')) return 'MID';
    if (key.contains('FINAL')) return 'FIN';
    if (key.contains('CLASS')) return 'CLS';
    if (key.contains('HOLIDAY')) return 'OFF';
    if (key.contains('ACADEMIC')) {
      if (HolidayStatus.isAcademicOffDay(item.label)) return 'OFF';
      return 'AC';
    }
    if (key.contains('EXAM')) return 'EXM';
    return key.isEmpty ? 'EVT' : key.substring(0, key.length.clamp(0, 3));
  }

  String _displayLabel(CalendarEntry item) {
    final raw = item.label.trim();
    if (raw.isEmpty) return 'Untitled Event';
    final extractedCode = _courseToken(item) ?? '';
    final typeKey = item.typeKey.toUpperCase();
    if (typeKey.contains('CLASS_SCHEDULE') && extractedCode.isNotEmpty) {
      return extractedCode.replaceFirst(RegExp(r'-(\d+)$'), '');
    }
    final label = raw.replaceAll(RegExp(r'\s*\([^)]*\)\s*'), '').trim();
    return label.isEmpty ? 'Untitled Event' : label;
  }

  String? _courseToken(CalendarEntry item) {
    final raw = item.label.trim();
    if (raw.isEmpty) return null;
    final codeMatch = RegExp(r'\(([^)]+)\)').firstMatch(raw);
    final token = codeMatch?.group(1)?.trim() ?? '';
    return token.isEmpty ? null : token;
  }

  Widget _buildTitle(BuildContext context, CalendarEntry item) {
    final title = _displayLabel(item);
    final courseToken = _courseToken(item);
    final key = item.typeKey.toUpperCase();
    final textSecondary = AppPalette.textSecondary(context);
    if (key.contains('CLASS_SCHEDULE') &&
        courseToken != null &&
        !title.endsWith('L')) {
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: title,
              style: TextStyle(
                color: AppPalette.textPrimary(context),
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            TextSpan(
              text: ' Theory',
              style: TextStyle(
                color: textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }
    return Text(
      title,
      style: TextStyle(
        color: AppPalette.textPrimary(context),
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Color _badgeColor(String key) {
    final upper = key.toUpperCase();
    if (upper.contains('HOLIDAY')) return AppPalette.danger;
    if (upper.contains('ACADEMIC')) return AppPalette.primary;
    if (upper.contains('MID') ||
        upper.contains('FINAL') ||
        upper.contains('EXAM')) {
      return AppPalette.accent;
    }
    if (upper.contains('CLASS')) return AppPalette.primary;
    return AppPalette.info;
  }

  String _timeLabel(CalendarEntry item) {
    if (item.startTime.isNotEmpty && item.endTime.isNotEmpty) {
      return '${formatTime(item.startTime)} - ${formatTime(item.endTime)}';
    }
    if (item.startDate.isNotEmpty &&
        item.endDate.isNotEmpty &&
        item.startDate == item.endDate) {
      return 'All Day';
    }
    if (item.startDate.isNotEmpty &&
        item.endDate.isNotEmpty &&
        item.startDate != item.endDate) {
      final start = DateTime.tryParse(item.startDate);
      final end = DateTime.tryParse(item.endDate);
      if (start != null && end != null) {
        return '${AppTime.formatDayMonth(start)} - ${AppTime.formatDayMonth(end)}';
      }
    }
    return item.typeKey.replaceAll('_', ' ').trim();
  }
}
