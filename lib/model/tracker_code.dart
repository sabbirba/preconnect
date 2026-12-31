import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:preconnect/model/course_marks.dart';

const String kTrackerCodePrefix = 'GT1.';

const int _bestLimit = 10;

const List<String> _spareGroups = [
  'other',
  'presentation',
  'project',
  'assignment',
  'lab',
  'quiz',
  'attendance',
  'midterm',
  'final',
];

final List<(String, RegExp)> _groupWords = [
  ('lab', RegExp(r'\b(labs?|laboratory)\b')),
  ('presentation', RegExp(r'\b(presentations?|viva)\b')),
  ('project', RegExp(r'\bprojects?\b')),
  ('quiz', RegExp(r'\b(quiz|quizzes|quizes|ct|class tests?)\b')),
  ('assignment', RegExp(r'\b(assignments?|assign|assgn|asgn|homeworks?|hw)\b')),
  ('midterm', RegExp(r'\b(mid|mids|midterms?)\b')),
  ('final', RegExp(r'\bfinals?\b')),
  ('attendance', RegExp(r'\b(attendance|participation)\b')),
];

final RegExp _letters = RegExp('[a-z]+');

class TrackerEntry {
  const TrackerEntry({
    required this.code,
    required this.title,
    required this.credits,
    this.points,
    this.quick = false,
    this.marks,
  });

  final String code;
  final String title;
  final String credits;
  final double? points;
  final bool quick;
  final CourseMarks? marks;
}

String inferGroup(String name) {
  final words = _letters
      .allMatches(name.toLowerCase())
      .map((match) => match[0])
      .join(' ');
  for (final (group, pattern) in _groupWords) {
    if (pattern.hasMatch(words)) return group;
  }
  return 'other';
}

String trackerJson(String semester, List<TrackerEntry> entries) {
  var version = 2;
  final courses = <Map<String, dynamic>>[];
  for (final entry in entries) {
    final (components, bestOf, fits) = _components(entry.marks);
    final quick = entry.quick || !fits;
    if (bestOf.isNotEmpty ||
        components.any((item) => item.containsKey('group'))) {
      version = 4;
    }
    final bonus =
        entry.marks?.parts
            .where((part) => part.isBonus)
            .fold(0.0, (sum, part) => sum + part.earned()) ??
        0;
    final points = entry.points;
    courses.add({
      'name': '${entry.code} ${entry.title}'.trim(),
      'credits': entry.credits,
      'components': components,
      'manualCGPA': quick && points != null ? _plain(points) : '',
      'bonusMarks': _plain(bonus),
      'mode': quick ? 'quick' : 'detailed',
      if (bestOf.isNotEmpty) 'bestOf': bestOf,
    });
  }
  return jsonEncode({
    'version': version,
    'semesters': [
      {'name': semester, 'courses': courses},
    ],
  });
}

String trackerCode(String semester, List<TrackerEntry> entries) {
  final packed = GZipEncoder().encodeBytes(
    utf8.encode(trackerJson(semester, entries)),
  );
  return '$kTrackerCodePrefix${base64Url.encode(packed).replaceAll('=', '')}';
}

String _plain(double value) =>
    value == value.roundToDouble() && value.abs() < 1e15
    ? value.toStringAsFixed(0)
    : value.toString();

(List<Map<String, dynamic>>, Map<String, dynamic>, bool) _components(
  CourseMarks? marks,
) {
  final parts = [
    for (final part in marks?.parts ?? const <MarkPart>[])
      if (!part.isBonus) part,
  ];
  bool isShort(double value) =>
      (value * 10000 - (value * 10000).roundToDouble()).abs() < 1e-7;
  final owners = <MarkPart, String>{};
  final claimed = <String>{};
  String? claim(MarkPart part) {
    final group = [
      inferGroup(part.name),
      ..._spareGroups,
    ].where((group) => !claimed.contains(group)).firstOrNull;
    if (group != null) {
      claimed.add(group);
      owners[part] = group;
    }
    return group;
  }

  var fits = true;
  for (final part in parts) {
    if (part.counted >= part.scores.length) continue;
    if (part.counted > _bestLimit || claim(part) == null) fits = false;
  }
  for (final part in parts) {
    final count = part.scores.length;
    if (owners.containsKey(part) ||
        count < 2 ||
        part.counted < count ||
        count > _bestLimit ||
        isShort(part.weight / count) ||
        claimed.contains(inferGroup(part.name))) {
      continue;
    }
    claim(part);
  }

  final components = <Map<String, dynamic>>[];
  final bestOf = <String, dynamic>{};
  for (final part in parts) {
    final owner = owners[part];
    final count = part.scores.length;
    if (owner != null) {
      bestOf[owner] = {'count': part.counted, 'weight': _plain(part.weight)};
    }
    for (var i = 0; i < (count == 0 ? 1 : count); i++) {
      final name = count > 1 ? '${part.name} ${i + 1}' : part.name;
      final score = count == 0 ? null : part.scores[i];
      final inferred = inferGroup(name);
      final group =
          owner ??
          [
            inferred,
            ..._spareGroups,
          ].where((group) => !claimed.contains(group)).firstOrNull;
      if (group == null) fits = false;
      final outOf = score?.outOf ?? part.weight;
      final got = score == null || score.isPending ? null : score.got;
      components.add({
        'name': name,
        'score': got == null ? '' : _plain(got > outOf ? outOf : got),
        'outOf': outOf > 0 ? _plain(outOf) : '',
        'weight': owner != null
            ? ''
            : _plain(part.weight / (count == 0 ? 1 : count)),
        if (group != null && group != inferred) 'group': group,
      });
    }
  }
  return (components, bestOf, fits);
}
