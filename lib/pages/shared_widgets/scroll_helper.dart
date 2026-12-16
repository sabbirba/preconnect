import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/ramadan.dart';
import 'package:preconnect/tools/time_utils.dart';

({int weekday, int start, int end})? weeklySlot({
  required String day,
  required String startTime,
  required String endTime,
  required bool isRamadan,
}) {
  final weekday = AppTime.weekdayFromName(day);
  final range = RamadanTiming.minutesRange(
    startTime,
    endTime,
    isRamadan: isRamadan,
  );
  if (weekday == null || range == null) return null;
  return (weekday: weekday, start: range.$1, end: range.$2);
}

DateTime? nextWeeklyOccurrence({
  required int weekday,
  required int startMinutes,
  required int endMinutes,
  required DateTime now,
}) {
  if (weekday < DateTime.monday ||
      weekday > DateTime.sunday ||
      startMinutes < 0 ||
      startMinutes >= 24 * 60 ||
      endMinutes <= startMinutes ||
      endMinutes > 24 * 60) {
    return null;
  }
  final nowMinutes = now.hour * 60 + now.minute;
  var daysUntil = (weekday - now.weekday) % DateTime.daysPerWeek;
  if (daysUntil == 0 && nowMinutes >= endMinutes) {
    daysUntil = DateTime.daysPerWeek;
  }
  if (daysUntil == 0 && nowMinutes > startMinutes) return now;
  final date = DateTime(
    now.year,
    now.month,
    now.day,
  ).add(Duration(days: daysUntil));
  return DateTime(
    date.year,
    date.month,
    date.day,
    startMinutes ~/ 60,
    startMinutes % 60,
  );
}

class HighlightScrollCoordinator {
  HighlightScrollCoordinator({
    required this.scrollController,
    this.alignment = 0.18,
    this.maxRetries = 2,
  });

  final ScrollController scrollController;
  final double alignment;
  final int maxRetries;

  final GlobalKey _highlightKey = GlobalKey();
  bool _hasHighlight = false;
  String? _lastTargetToken;

  GlobalKey? get highlightKey => _hasHighlight ? _highlightKey : null;
  bool _didScroll = false;
  bool _isRunning = false;

  void resetForTarget(String? targetToken) {
    if (targetToken != _lastTargetToken) {
      _lastTargetToken = targetToken;
      _didScroll = false;
    }
  }

  void clearHighlightKey() {
    _hasHighlight = false;
  }

  void markHighlighted(bool isHighlighted) {
    if (isHighlighted) _hasHighlight = true;
  }

  void resetScrollState() {
    _didScroll = false;
    _lastTargetToken = null;
  }

  Future<void> scrollToTarget({
    required String? targetToken,
    required VoidCallback onRetryBuild,
    int? targetIndex,
    int? itemCount,
  }) async {
    resetForTarget(targetToken);
    if (_didScroll || highlightKey == null || _isRunning) return;

    _isRunning = true;
    try {
      for (var attempt = 0; attempt <= maxRetries; attempt++) {
        await WidgetsBinding.instance.endOfFrame;

        final targetContext = highlightKey?.currentContext;
        if (targetContext != null && targetContext.mounted) {
          final height = scrollController.hasClients
              ? scrollController.position.viewportDimension
              : 0.0;
          final inset = AppTopInset.read(targetContext);
          Scrollable.ensureVisible(
            targetContext,
            alignment: height > inset
                ? (inset + alignment * (height - inset)) / height
                : alignment,
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
          );
          _didScroll = true;
          return;
        }

        if (attempt == maxRetries) {
          continue;
        }

        if (targetIndex != null &&
            itemCount != null &&
            itemCount > 1 &&
            scrollController.hasClients) {
          final maxScrollExtent = scrollController.position.maxScrollExtent;
          final ratio = (targetIndex / (itemCount - 1)).clamp(0.0, 1.0);
          await scrollController.animateTo(
            maxScrollExtent * ratio,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
        }

        onRetryBuild();
      }
    } finally {
      _isRunning = false;
    }
  }
}
