import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/tools/semester.dart';

const int kPastSemesters = 40;
const int kPastCourses = 20;

typedef PastMarks = Map<String, Map<String, dynamic>>;

bool marksApply(int current, int saved) =>
    current <= 0 || saved <= 0 || current == saved;

PastMarks readPast(Object? stored) => {
  if (stored is Map)
    for (final MapEntry(:key, :value) in stored.entries)
      if (value is Map)
        '$key': {
          for (final MapEntry(:key, :value) in value.entries)
            if (value is Map && value['parts'] is List) '$key': value,
        },
}..removeWhere((_, courses) => courses.isEmpty);

PastMarks mergePast(PastMarks kept, PastMarks newer) {
  final sessions = {...kept.keys, ...newer.keys}.toList()
    ..sort((a, b) => (int.tryParse(b) ?? 0).compareTo(int.tryParse(a) ?? 0));
  return {
    for (final session in sessions.take(kPastSemesters).toList().reversed)
      session: Map.fromEntries(
        <String, dynamic>{
          ...?newer[session],
          for (final MapEntry(:key, :value)
              in (kept[session] ?? const <String, dynamic>{}).entries)
            if (!(newer[session]?.containsKey(key) ?? false)) key: value,
        }.entries.take(kPastCourses),
      ),
  };
}

Map<String, dynamic> pastEntry(
  Map<dynamic, dynamic> saved, {
  required int session,
  required String title,
  required String credit,
  String? pickedGrade,
}) {
  final picked = saved['picked'] == true;
  final grade = picked
      ? pickedGrade
      : CourseMarks.fromJson(saved['parts'] as List).grade;
  return {
    'title': ?_first(saved['title'], title),
    'credit': ?_first(saved['credit'], credit),
    if (semesterKeyFor(session) != null)
      'semester': formatSemesterFromSessionIdInt(session),
    'grade': ?grade,
    'picked': picked,
    'own': saved['own'] != false,
    'parts': saved['parts'],
  };
}

String? _first(Object? saved, String known) => saved is String && saved != ''
    ? saved
    : known.isEmpty
    ? null
    : known;
