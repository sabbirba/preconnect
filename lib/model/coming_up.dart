import 'package:intl/intl.dart';
import 'package:preconnect/model/course_marks.dart';

typedef DueMark = ({String course, String name, DateTime date, int days});

List<DueMark> comingUp(Map<String, CourseMarks> courses, DateTime now) {
  final today = DateTime.utc(now.year, now.month, now.day);
  final items = <DueMark>[
    for (final MapEntry(key: course, value: marks) in courses.entries)
      for (final part in marks.parts)
        for (final (index, score) in part.scores.indexed)
          if (score.got == null)
            if (parseDue(score.due) case final date?)
              (
                course: course,
                name: part.scores.length > 1
                    ? '${part.name} ${index + 1}'
                    : part.name,
                date: date,
                days: date.difference(today).inDays,
              ),
  ];
  return items..sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    final byCourse = a.course.compareTo(b.course);
    return byCourse != 0 ? byCourse : a.name.compareTo(b.name);
  });
}

String shortDue(DateTime date) => DateFormat('d MMM').format(date);

String dueLine(DueMark item) => switch (item.days) {
  < 0 => 'Was due ${shortDue(item.date)}',
  0 => 'Today',
  1 => 'Tomorrow',
  <= 7 => 'In ${item.days} days',
  _ => shortDue(item.date),
};
