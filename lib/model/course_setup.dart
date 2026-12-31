import 'dart:convert';

import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/tools/string_utils.dart';

const int kCourseSetupVersion = 1;
const int kCourseSetupLimit = 64 * 1024;

const String _app = 'preconnect';
const String _kind = 'course-setup';
const String _invalid = 'This is not a course setup code.';
const String _damaged = 'This course setup is damaged.';

final RegExp _control = RegExp(r'[\x00-\x1f\x7f]');
final RegExp _codeGap = RegExp(r'[\s-]');

class CourseSetup {
  const CourseSetup(this.course, this.parts);

  factory CourseSetup.of(String course, CourseMarks marks) =>
      CourseSetup(course, [
        for (final part in marks.parts)
          if (!part.isBonus)
            MarkPart(
              name: part.name,
              weight: part.weight,
              best: part.best,
              scores: [
                for (final score in part.scores) MarkScore(outOf: score.outOf),
              ],
            ),
      ]);

  factory CourseSetup.decode(String code) {
    if (code.length > kCourseSetupLimit) _fail(_invalid);
    final Object? json;
    try {
      json = jsonDecode(code.trim());
    } on FormatException {
      _fail(_invalid);
    }
    if (json is! Map || json['app'] != _app || json['kind'] != _kind) {
      _fail(_invalid);
    }
    final version = json['version'];
    if (version is! int || version < 1) _fail();
    if (version > kCourseSetupVersion) {
      _fail('Update PreConnect to use this setup.');
    }
    final course = _text(json['course'], 20);
    final names = <String>{};
    final parts = <MarkPart>[];
    for (final value in _list(json['parts'], 40)) {
      final part = _readPart(value);
      if (part.isBonus || !names.add(part.name)) _fail();
      parts.add(part);
    }
    if (!CourseMarks(parts).addsUp) _fail();
    return CourseSetup(course, parts);
  }

  final String course;
  final List<MarkPart> parts;

  bool isFor(String code) => _courseKey(code) == _courseKey(course);

  String encode() => jsonEncode({
    'app': _app,
    'kind': _kind,
    'version': kCourseSetupVersion,
    'course': course,
    'parts': [for (final part in parts) part.toJson()],
  });

  CourseMarks applyTo(CourseMarks? current) {
    final old = _matched(current);
    return CourseMarks([
      for (final part in parts) _merge(part, old[part.name]),
      for (final part in current?.parts ?? const <MarkPart>[])
        if (part.isBonus && part.graded > 0) part,
    ]);
  }

  Map<String, int> removedFrom(CourseMarks? current) {
    final kept = _matched(current).values.toSet();
    return {
      for (final part in current?.parts ?? const <MarkPart>[])
        if (!part.isBonus && !kept.contains(part))
          if (part.scores.where((score) => score.got != null).length
              case final count when count > 0)
            part.name: count,
    };
  }

  String describe(String code, CourseMarks? current) {
    final removed = removedFrom(current);
    final marked = current?.parts.any((part) => part.graded > 0) ?? false;
    return [
      if (!isFor(code))
        'WARNING: this setup is for $course, not $code. Use it only if you are sure.',
      [
        for (final part in parts)
          [
            '${part.name}: ${formatMarks(part.weight)}',
            if (part.counted < part.scores.length)
              'best ${part.counted} of ${part.scores.length}'
            else if (part.scores.length > 1)
              countLabel(part.scores.length, 'score'),
          ].join(', '),
      ].join('\n'),
      if (removed.isNotEmpty)
        [
          'These marks will be REMOVED:',
          for (final MapEntry(:key, :value) in removed.entries)
            '$key: ${countLabel(value, 'mark')}',
        ].join('\n')
      else if (marked)
        'Your marks are kept.',
    ].join('\n\n');
  }

  Map<String, MarkPart> _matched(CourseMarks? current) {
    final left = [
      for (final part in current?.parts ?? const <MarkPart>[])
        if (!part.isBonus) part,
    ];
    final matched = <String, MarkPart>{};
    for (final same in <bool Function(String, String)>[
      (a, b) => a == b,
      (a, b) => a.trim().toLowerCase() == b.trim().toLowerCase(),
    ]) {
      for (final next in parts) {
        if (matched.containsKey(next.name)) continue;
        final found = left
            .where((part) => same(part.name, next.name))
            .firstOrNull;
        if (found == null) continue;
        left.remove(found);
        matched[next.name] = found;
      }
    }
    return matched;
  }
}

Never _fail([String message = _damaged]) => throw FormatException(message);

String _courseKey(String code) => code.replaceAll(_codeGap, '').toUpperCase();

List<dynamic> _list(Object? value, int limit) =>
    value is List && value.length <= limit ? value : _fail();

Map<dynamic, dynamic> _object(Object? value) => value is Map ? value : _fail();

String _text(Object? value, int limit) =>
    value is String &&
        value.trim().isNotEmpty &&
        value.length <= limit &&
        !_control.hasMatch(value)
    ? value
    : _fail();

double _number(Object? value, num max) =>
    value is num && value >= 0 && value <= max ? value.toDouble() : _fail();

MarkPart _readPart(Object? value) {
  final part = _object(value);
  final scores = [
    for (final score in _list(part['scores'], 50))
      MarkScore(outOf: _number(_object(score)['outOf'], 1000)),
  ];
  final best = part['best'];
  if (best != null && (best is! int || best < 1 || best > 50)) _fail();
  final weight = _number(part['weight'], 100);
  if (scores.isEmpty || weight <= 0) _fail();
  return MarkPart(
    name: _text(part['name'], 100),
    weight: weight,
    best: best as int?,
    scores: scores,
  );
}

MarkPart _merge(MarkPart next, MarkPart? old) {
  if (old == null) return next;
  return MarkPart(
    name: next.name,
    weight: next.weight,
    best: next.best,
    scores: [
      for (var i = 0; i < next.scores.length; i++)
        i < old.scores.length &&
                (old.scores[i].got != null ||
                    old.scores[i].outOf == next.scores[i].outOf)
            ? old.scores[i]
            : next.scores[i],
      for (var i = next.scores.length; i < old.scores.length; i++)
        if (old.scores[i].got != null) old.scores[i],
    ],
  );
}
