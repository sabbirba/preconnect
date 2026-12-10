import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:preconnect/pages/shared_widgets/entry_card.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/time_utils.dart';

class ExamCard extends StatelessWidget {
  const ExamCard({
    super.key,
    required this.courseCode,
    required this.sectionName,
    this.startTime,
    this.endTime,
    this.roomNumber,
    this.faculties,
    this.consumedSeat = 0,
    this.isHighlighted = false,
    this.highlightKey,
    this.isFinal = false,
    this.isDone = false,
  });

  final String courseCode;
  final String? sectionName;
  final String? startTime;
  final String? endTime;
  final String? roomNumber;
  final String? faculties;
  final int consumedSeat;
  final bool isHighlighted;
  final Key? highlightKey;
  final bool isFinal;
  final bool isDone;

  static Color typeColor({required bool isFinal}) =>
      isFinal ? AppPalette.accent : AppPalette.info;

  static String formatExamDate(String? input) {
    if (input == null || input.trim().isEmpty) return 'Not published yet';
    final raw = input.trim();
    final dt = AppTime.parseDate(raw) ?? DateTime.tryParse(raw);
    if (dt == null) return raw;
    return DateFormat('EEEE, d MMMM, yyyy').format(dt);
  }

  static String formatExamTime(String? start, String? end) {
    final value = formatTimeRange(start, end).trim();
    if (value.isEmpty) return 'Not published yet';
    return value;
  }

  static String formatExamRoom(String? room) {
    final value = (room ?? '').trim();
    if (value.isEmpty) return 'TBA';
    return value;
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: highlightKey,
      isHighlighted: isHighlighted,
      highlightColor: typeColor(isFinal: isFinal),
      child: EntryRow(
        sectionName: sectionName,
        badgeColor: typeColor(isFinal: isFinal),
        title: courseCode,
        time: formatExamTime(startTime, endTime),
        room: formatExamRoom(roomNumber),
        faculty: faculties,
        consumed: consumedSeat > 0 ? '($consumedSeat)' : '',
        isDone: isDone,
      ),
    );
  }
}
