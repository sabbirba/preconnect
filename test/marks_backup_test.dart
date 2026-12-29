import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/model/marks_backup.dart';

Map<String, dynamic> _data() =>
    jsonDecode(jsonEncode(_stored)) as Map<String, dynamic>;

const _stored = {
  'currentGrades': {'CSE320': 'B+', 'SOC101': 'C'},
  'courseMarks': {
    'CSE320': {
      'session': 7,
      'picked': true,
      'own': false,
      'parts': [
        {
          'name': 'Quiz',
          'weight': 15.0,
          'best': 3,
          'scores': [
            {'got': 12.5, 'outOf': 15.0},
            {'outOf': 15.0},
            {'got': 0, 'outOf': 0},
            {'got': 17, 'outOf': 15},
          ],
        },
        {
          'name': 'Bonus',
          'weight': 5.0,
          'scores': [
            {'got': 2.0, 'outOf': 5.0},
          ],
        },
      ],
    },
  },
  'currentTerm': 4,
  'plannedTerms': [5, 6],
  'plannedCourses': [
    {'term': 5, 'code': 'CSE330', 'title': 'Numbers', 'credit': '3'},
    {
      'term': 6,
      'code': 'PLANNED 2',
      'title': '',
      'credit': '1.5',
      'grade': 'A',
    },
  ],
  'retakeGrades': {'MAT110': 'A-'},
  'targetCgpa': 3.5,
};

Map<String, dynamic> _file([Object? data]) => {
  'app': 'preconnect',
  'kind': 'cgpa-calculator',
  'version': 1,
  'savedAt': '2026-01-02T03:04:05.000Z',
  'data': data ?? _data(),
};

List<int> _bytes(Object? json) => utf8.encode(jsonEncode(json));

Matcher _rejects([String? message]) => throwsA(
  isA<BackupException>().having(
    (error) => error.message,
    'message',
    message ?? isNotEmpty,
  ),
);

const _invalid = 'This is not a PreConnect marks backup.';
const _damaged = 'This backup is damaged and cannot be restored.';

void main() {
  test('a round trip keeps every stored value', () {
    final content = MarksBackup.fromData(_data()).encode(DateTime.utc(2026));
    final json = jsonDecode(content) as Map<String, dynamic>;
    expect(json.keys, ['app', 'kind', 'version', 'savedAt', 'data']);
    expect(json['savedAt'], '2026-01-01T00:00:00.000Z');
    final restored = MarksBackup.decode(utf8.encode(content));
    expect(jsonEncode(restored.data), jsonEncode(_data()));
    expect(restored.currentTerm, 4);
  });

  test('unknown keys are dropped at every level', () {
    final data = _data();
    data['studentId'] = 'x';
    final course = (data['courseMarks'] as Map)['CSE320'] as Map;
    course['token'] = 'x';
    final part = (course['parts'] as List).first as Map;
    part['extra'] = 1;
    ((part['scores'] as List).first as Map)['extra'] = 1;
    ((data['plannedCourses'] as List).first as Map)['extra'] = 1;
    final file = _file(data)..['cgpa'] = 4;
    expect(
      jsonEncode(MarksBackup.decode(_bytes(file)).data),
      jsonEncode(_data()),
    );
  });

  test('files that are not this backup are rejected', () {
    for (final bytes in [
      utf8.encode('hello'),
      utf8.encode(''),
      [0xff, 0xfe, 0x00],
      _bytes([1]),
      _bytes(_file()..['app'] = 'other'),
      _bytes(_file()..['kind'] = 'schedule'),
    ]) {
      expect(() => MarksBackup.decode(bytes), _rejects(_invalid));
    }
    for (final file in [
      _file()..['version'] = '1',
      _file()..['version'] = 0,
      _file()..remove('savedAt'),
      _file()..['savedAt'] = 'yesterday',
      _file('text'),
    ]) {
      expect(() => MarksBackup.decode(_bytes(file)), _rejects(_damaged));
    }
    expect(
      () => MarksBackup.decode(_bytes(_file()..['version'] = 2)),
      _rejects('Update PreConnect to use this backup.'),
    );
    expect(
      () => MarksBackup.decode(_bytes(_file(<String, dynamic>{}))),
      _rejects('This backup is empty.'),
    );
  });

  test('wrong types, bad numbers and unknown grades are rejected', () {
    Map<String, dynamic> course(Map<String, dynamic> data) =>
        (data['courseMarks'] as Map)['CSE320'] as Map<String, dynamic>;
    Map<String, dynamic> part(Map<String, dynamic> data) =>
        (course(data)['parts'] as List).first as Map<String, dynamic>;
    Map<String, dynamic> score(Map<String, dynamic> data) =>
        (part(data)['scores'] as List).first as Map<String, dynamic>;
    Map<String, dynamic> planned(Map<String, dynamic> data) =>
        (data['plannedCourses'] as List).first as Map<String, dynamic>;
    final edits = <void Function(Map<String, dynamic>)>[
      (data) => data['currentGrades'] = <dynamic>[],
      (data) => data['currentGrades'] = {'CSE320': 4},
      (data) => data['currentGrades'] = {'CSE320': 'Z'},
      (data) => data['retakeGrades'] = {'CSE320': 'a+'},
      (data) => data['courseMarks'] = {'CSE320': 1},
      (data) => course(data)['session'] = '7',
      (data) => course(data)['picked'] = 'yes',
      (data) => course(data)['own'] = null,
      (data) => course(data).remove('parts'),
      (data) => part(data)['name'] = 3,
      (data) => part(data)['name'] = 'x' * 101,
      (data) => part(data)['weight'] = -1,
      (data) => part(data)['weight'] = 101,
      (data) => part(data)['best'] = 1.5,
      (data) => part(data)['scores'] = {},
      (data) => score(data)['got'] = -0.5,
      (data) => score(data)['got'] = '12',
      (data) => score(data)['outOf'] = 1e9,
      (data) => score(data).remove('outOf'),
      (data) => data['currentTerm'] = -1,
      (data) => data['plannedTerms'] = [1.5],
      (data) => planned(data)['credit'] = 3,
      (data) => planned(data)['credit'] = 'NaN',
      (data) => planned(data)['credit'] = '-3',
      (data) => planned(data)['credit'] = 'Infinity',
      (data) => planned(data)['grade'] = 'E',
      (data) => data['targetCgpa'] = 4.5,
      (data) => data['targetCgpa'] = null,
    ];
    for (final (index, edit) in edits.indexed) {
      final data = _data();
      edit(data);
      expect(
        () => MarksBackup.decode(_bytes(_file(data))),
        _rejects(),
        reason: 'edit $index',
      );
    }
    final infinite = jsonEncode(
      _file(),
    ).replaceFirst('"targetCgpa":3.5', '"targetCgpa":1e400');
    expect(() => MarksBackup.decode(utf8.encode(infinite)), _rejects(_damaged));
    final missing = jsonEncode(
      _file(),
    ).replaceFirst('"targetCgpa":3.5', '"targetCgpa":NaN');
    expect(() => MarksBackup.decode(utf8.encode(missing)), _rejects(_invalid));
  });

  test('too large files and too many items are rejected', () {
    expect(
      () => MarksBackup.decode(List.filled(kMarksBackupLimit + 1, 32)),
      _rejects('This file is too large to be a backup.'),
    );
    final score = {'outOf': 10};
    final part = {
      'name': 'Quiz',
      'weight': 10,
      'scores': [score],
    };
    for (final data in [
      {
        'courseMarks': {
          for (var i = 0; i < 101; i++)
            'C$i': {
              'parts': [part],
            },
        },
      },
      {
        'courseMarks': {
          'C': {'parts': List.filled(41, part)},
        },
      },
      {
        'courseMarks': {
          'C': {
            'parts': [
              {...part, 'scores': List.filled(51, score)},
            ],
          },
        },
      },
      {'plannedCourses': List.filled(501, <String, dynamic>{})},
      {'plannedTerms': List.filled(101, 2)},
      {
        'retakeGrades': {for (var i = 0; i < 301; i++) 'C$i': 'A'},
      },
    ]) {
      expect(() => MarksBackup.fromData(data), _rejects(_damaged));
    }
  });

  test('the summary only promises what will show', () {
    final backup = MarksBackup.fromData(_data());
    expect(
      backup.describe(
        session: 7,
        current: {'CSE320', 'SOC101'},
        completed: {'MAT110': 'C'},
        firstTerm: 5,
      ),
      'This backup holds marks for 1 course, expected grades for 1 course, '
      '2 planned courses, 1 retake pick and a target CGPA.\n\n'
      'It replaces everything in the calculator now.',
    );
    expect(
      backup.describe(
        session: 8,
        current: {'CSE400'},
        completed: const {},
        firstTerm: 6,
      ),
      'This backup holds 1 planned course and a target CGPA.\n\n'
      'Marks for 1 course from another semester will not show.\n\n'
      'Expected grades for 1 course you are not taking now will not show.\n\n'
      '1 planned course from a past or current semester will not show.\n\n'
      '1 retake pick for courses you have not completed will not show.\n\n'
      'It replaces everything in the calculator now.',
    );
    expect(
      backup.describe(
        session: 7,
        current: {'SOC101'},
        completed: const {},
        firstTerm: 9,
      ),
      contains('Marks for 1 course you are not taking now will not show.'),
    );
  });

  test('the file is named after the day', () {
    expect(
      MarksBackup.fileName(DateTime(2026, 3, 7)),
      'preconnect_marks_2026-03-07.json',
    );
  });
}
