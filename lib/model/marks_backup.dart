import 'dart:convert';

import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/tools/string_utils.dart';

const int kMarksBackupLimit = 1024 * 1024;
const int kMarksBackupVersion = 1;

const String _app = 'preconnect';
const String _kind = 'cgpa-calculator';
const String _invalid = 'This is not a PreConnect marks backup.';
const String _damaged = 'This backup is damaged and cannot be restored.';

bool marksApply(int current, int saved) =>
    current <= 0 || saved <= 0 || current == saved;

class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MarksBackup {
  const MarksBackup._(this.data);

  factory MarksBackup.fromData(Object? data) => MarksBackup._(_readData(data));

  factory MarksBackup.decode(List<int> bytes) {
    checkSize(bytes.length);
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const BackupException(_invalid);
    }
    if (json is! Map || json['app'] != _app || json['kind'] != _kind) {
      throw const BackupException(_invalid);
    }
    final version = json['version'];
    if (version is! int || version < 1) throw const BackupException(_damaged);
    if (version > kMarksBackupVersion) {
      throw const BackupException('Update PreConnect to use this backup.');
    }
    final savedAt = json['savedAt'];
    if (savedAt is! String || DateTime.tryParse(savedAt) == null) {
      throw const BackupException(_damaged);
    }
    final backup = MarksBackup.fromData(json['data']);
    if (backup.isEmpty) throw const BackupException('This backup is empty.');
    return backup;
  }

  static void checkSize(int length) {
    if (length > kMarksBackupLimit) {
      throw const BackupException('This file is too large to be a backup.');
    }
  }

  static String fileName(DateTime date) {
    String two(int value) => '$value'.padLeft(2, '0');
    return 'preconnect_marks_${date.year}-${two(date.month)}-${two(date.day)}.json';
  }

  final Map<String, dynamic> data;

  Map<String, dynamic> _map(String key) =>
      data[key] as Map<String, dynamic>? ?? const {};

  List<dynamic> _list(String key) => data[key] as List<dynamic>? ?? const [];

  int get currentTerm => data['currentTerm'] as int? ?? 0;

  bool get isEmpty =>
      _map('currentGrades').isEmpty &&
      _map('courseMarks').isEmpty &&
      _map('retakeGrades').isEmpty &&
      _list('plannedCourses').isEmpty &&
      _list('plannedTerms').isEmpty &&
      data['targetCgpa'] == null;

  String encode(DateTime savedAt) {
    final content = jsonEncode({
      'app': _app,
      'kind': _kind,
      'version': kMarksBackupVersion,
      'savedAt': savedAt.toUtc().toIso8601String(),
      'data': data,
    });
    checkSize(utf8.encode(content).length);
    return content;
  }

  String describe({
    required int session,
    required Set<String> current,
    required Map<String, String> completed,
    required int firstTerm,
  }) {
    final marked = <String>{};
    var olderMarks = 0;
    var otherMarks = 0;
    for (final MapEntry(:key, :value) in _map('courseMarks').entries) {
      if (!marksApply(session, (value as Map)['session'] as int? ?? 0)) {
        olderMarks++;
      } else if (current.contains(key)) {
        marked.add(key);
      } else {
        otherMarks++;
      }
    }
    final grades = _map('currentGrades').keys;
    final shownGrades = grades
        .where((code) => current.contains(code) && !marked.contains(code))
        .length;
    final otherGrades = grades
        .where(
          (code) =>
              !current.contains(code) && !_map('courseMarks').containsKey(code),
        )
        .length;
    final planned = _list('plannedCourses');
    final shownPlanned = planned.where((item) {
      final term = (item as Map)['term'] as int? ?? 0;
      return term <= 0 || term >= firstTerm;
    }).length;
    final emptyTerms = _list(
      'plannedTerms',
    ).where((term) => (term as int) >= firstTerm).length;
    var shownRetakes = 0;
    var otherRetakes = 0;
    for (final MapEntry(:key, :value) in _map('retakeGrades').entries) {
      final grade = completed[key];
      if (grade == null) {
        otherRetakes++;
      } else if (grade != value) {
        shownRetakes++;
      }
    }

    final holds = [
      if (marked.isNotEmpty) 'marks for ${countLabel(marked.length, 'course')}',
      if (shownGrades > 0)
        'expected grades for ${countLabel(shownGrades, 'course')}',
      if (shownPlanned > 0)
        countLabel(shownPlanned, 'planned course')
      else if (emptyTerms > 0)
        countLabel(emptyTerms, 'planned semester'),
      if (shownRetakes > 0) countLabel(shownRetakes, 'retake pick'),
      if (data['targetCgpa'] != null) 'a target CGPA',
    ];
    final missing = [
      if (olderMarks > 0)
        'Marks for ${countLabel(olderMarks, 'course')} from another semester will not show.',
      if (otherMarks > 0)
        'Marks for ${countLabel(otherMarks, 'course')} you are not taking now will not show.',
      if (otherGrades > 0)
        'Expected grades for ${countLabel(otherGrades, 'course')} you are not taking now will not show.',
      if (planned.length > shownPlanned)
        '${countLabel(planned.length - shownPlanned, 'planned course')} from a past or current semester will not show.',
      if (otherRetakes > 0)
        '${countLabel(otherRetakes, 'retake pick')} for courses you have not completed will not show.',
    ];
    final summary = switch (holds) {
      [] => 'Nothing in this backup will show now.',
      [final only] => 'This backup holds $only.',
      [...final first, final last] =>
        'This backup holds ${first.join(', ')} and $last.',
    };
    return [
      summary,
      ...missing,
      'It replaces everything in the calculator now.',
    ].join('\n\n');
  }
}

Never _fail() => throw const BackupException(_damaged);

Map<dynamic, dynamic> _object(Object? value) => value is Map ? value : _fail();

List<dynamic> _array(Object? value, int limit) =>
    value is List && value.length <= limit ? value : _fail();

String _text(Object? value, int limit) =>
    value is String && value.length <= limit ? value : _fail();

bool _flag(Object? value) => value is bool ? value : _fail();

num _number(Object? value, num max) =>
    value is num && value.isFinite && value >= 0 && value <= max
    ? value
    : _fail();

int _whole(Object? value, int max) =>
    value is int && value >= 0 && value <= max ? value : _fail();

String _grade(Object? value) => value is String && kGradeOptions.contains(value)
    ? value
    : throw const BackupException('This backup has a grade that is not known.');

Map<String, dynamic> _keyed<T>(
  Object? value,
  int limit,
  T Function(Object? value) read,
) {
  final map = _object(value);
  if (map.length > limit) _fail();
  return {
    for (final MapEntry(:key, :value) in map.entries)
      _text(key, 200): read(value),
  };
}

Map<String, dynamic> _readData(Object? value) {
  final data = _object(value);
  return {
    if (data.containsKey('currentGrades'))
      'currentGrades': _keyed(data['currentGrades'], 100, _grade),
    if (data.containsKey('courseMarks'))
      'courseMarks': _keyed(data['courseMarks'], 100, _readCourse),
    if (data.containsKey('currentTerm'))
      'currentTerm': _whole(data['currentTerm'], 1000),
    if (data.containsKey('plannedTerms'))
      'plannedTerms': [
        for (final term in _array(data['plannedTerms'], 100))
          _whole(term, 1000),
      ],
    if (data.containsKey('plannedCourses'))
      'plannedCourses': [
        for (final course in _array(data['plannedCourses'], 500))
          _readPlanned(course),
      ],
    if (data.containsKey('retakeGrades'))
      'retakeGrades': _keyed(data['retakeGrades'], 300, _grade),
    if (data.containsKey('targetCgpa'))
      'targetCgpa': _number(data['targetCgpa'], 4),
  };
}

Map<String, dynamic> _readPlanned(Object? value) {
  final course = _object(value);
  String credit() {
    final text = _text(course['credit'], 20);
    final number = double.tryParse(text);
    if (text.isNotEmpty) _number(number, 100);
    return text;
  }

  return {
    if (course.containsKey('term')) 'term': _whole(course['term'], 1000),
    if (course.containsKey('code')) 'code': _text(course['code'], 200),
    if (course.containsKey('title')) 'title': _text(course['title'], 500),
    if (course.containsKey('credit')) 'credit': credit(),
    if (course.containsKey('grade')) 'grade': _grade(course['grade']),
  };
}

Map<String, dynamic> _readCourse(Object? value) {
  final course = _object(value);
  return {
    if (course.containsKey('session'))
      'session': _whole(course['session'], 0x7fffffff),
    if (course.containsKey('picked')) 'picked': _flag(course['picked']),
    if (course.containsKey('own')) 'own': _flag(course['own']),
    'parts': [for (final part in _array(course['parts'], 40)) _readPart(part)],
  };
}

Map<String, dynamic> _readPart(Object? value) {
  final part = _object(value);
  return {
    'name': _text(part['name'], 100),
    'weight': _number(part['weight'], 100),
    if (part.containsKey('best')) 'best': _whole(part['best'], 50),
    'scores': [
      for (final score in _array(part['scores'], 50)) _readScore(score),
    ],
  };
}

Map<String, dynamic> _readScore(Object? value) {
  final score = _object(value);
  return {
    if (score.containsKey('got')) 'got': _number(score['got'], 1000),
    'outOf': _number(score['outOf'], 1000),
  };
}
