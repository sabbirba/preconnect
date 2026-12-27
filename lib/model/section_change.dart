import 'package:intl/intl.dart';
import 'package:preconnect/tools/time_utils.dart';

typedef SectionChangeText = ({String name, String from, String to});
typedef _Slot = ({String raw, int order, String day, String time});

class SectionChange {
  const SectionChange({required this.at, required this.changes});

  final DateTime at;
  final List<({String field, String from, String to})> changes;

  static const Map<String, (String name, String headline)> _fields = {
    'class': ('Class', 'Class time changed'),
    'lab': ('Lab', 'Lab time changed'),
    'mid': ('Mid', 'Exam changed'),
    'final': ('Final', 'Exam changed'),
    'room': ('Room', 'Room changed'),
    'labRoom': ('Lab room', 'Lab room changed'),
    'teacher': ('Faculty', 'Faculty changed'),
    'labTeacher': ('Lab faculty', 'Lab faculty changed'),
    'capacity': ('Seats', 'Total seats changed'),
  };

  static SectionChange? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['at']}');
    final list = raw['changes'];
    if (at == null || list is! List) return null;
    final changes = [
      for (final item in list)
        if (item case {
          'field': final String field,
          'from': final String from,
          'to': final String to,
        } when _fields.containsKey(field))
          (field: field, from: from, to: to),
    ];
    if (changes.isEmpty) return null;
    return SectionChange(at: at.toLocal(), changes: changes);
  }

  Map<String, dynamic> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'changes': [
      for (final change in changes)
        {'field': change.field, 'from': change.from, 'to': change.to},
    ],
  };

  String get headline => _fields[changes.first.field]!.$2;

  List<SectionChangeText> describe() => [
    for (final (:field, :from, :to) in changes)
      _describe(_fields[field]!.$1, switch (field) {
        'class' || 'lab' => _slotTexts(from, to),
        'mid' || 'final' => _examTexts(from, to),
        _ => (from, to),
      }),
  ];

  static SectionChangeText _describe(String name, (String, String) texts) => (
    name: name,
    from: texts.$1.isEmpty ? 'None' : texts.$1,
    to: texts.$2.isEmpty ? 'None' : texts.$2,
  );

  static String _range(String raw) {
    final parts = raw.split('-');
    return AppTime.range(parts.first, parts.length > 1 ? parts[1] : null);
  }

  static List<_Slot> _slots(String text) {
    final slots = <_Slot>[
      for (final raw in text.split('; '))
        if (raw.split(' ') case [final day, ...final rest] when day.isNotEmpty)
          (
            raw: raw,
            order: (AppTime.weekdayFromName(day) ?? 0) % 7,
            day: day[0] + day.substring(1).toLowerCase(),
            time: _range(rest.firstOrNull ?? ''),
          ),
    ];
    return slots..sort((a, b) => a.order.compareTo(b.order));
  }

  static (String, String) _slotTexts(String from, String to) {
    final before = _slots(from);
    final after = _slots(to);
    final old = [
      for (final slot in before)
        if (!after.any((other) => other.raw == slot.raw)) slot,
    ];
    final fresh = [
      for (final slot in after)
        if (!before.any((other) => other.raw == slot.raw)) slot,
    ];
    final onlyDays =
        old.isNotEmpty &&
        fresh.isNotEmpty &&
        {...old, ...fresh}.map((slot) => slot.time).toSet().length == 1;
    String days(List<_Slot> slots) => slots.map((slot) => slot.day).join(',');
    final onlyTimes = days(old) == days(fresh);
    String show(List<_Slot> slots) => slots
        .map(
          (slot) => onlyDays
              ? slot.day
              : onlyTimes && slots.length == 1
              ? slot.time
              : '${slot.day} ${slot.time}',
        )
        .join(', ');
    return (show(old), show(fresh));
  }

  static (String, String) _examTexts(String from, String to) {
    final before = from.split(' ');
    final after = to.split(' ');
    final sameDate = before.first == after.first;
    String show(List<String> parts) {
      if (parts.first.isEmpty) return '';
      if (sameDate) return _range(parts.length > 1 ? parts[1] : '');
      final date = AppTime.parseDate(parts.first);
      return date == null ? parts.first : DateFormat('MMM d').format(date);
    }

    return (show(before), show(after));
  }
}
