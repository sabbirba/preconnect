import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/course_parts.dart';
import 'package:preconnect/model/course_marks.dart';

MarkPart _single(String name, double weight, [double? got]) => MarkPart(
  name: name,
  weight: weight,
  scores: [MarkScore(got: got, outOf: weight)],
);

void main() {
  final theory = CourseMarks.fromParts({
    'Attendance': 5,
    'Quiz': 20,
    'Assignment': 10,
    'Mid': 25,
    'Final': 40,
  });
  final sample = CourseMarks([
    _single('Participation', 5, 5),
    _single('Assignment', 10, 8),
    _single('Quiz', 15, 12),
    _single('Mid', 30, 21),
    _single('Final', 40),
  ]);

  test('grades change exactly at each cutoff', () {
    expect(gradeForMarks(100), 'A+');
    expect(gradeForMarks(97), 'A+');
    expect(gradeForMarks(96.99), 'A');
    expect(gradeForMarks(90), 'A');
    expect(gradeForMarks(89.5), 'A');
    expect(gradeForMarks(89.49), 'A-');
    expect(gradeForMarks(57), 'C-');
    expect(gradeForMarks(56.5), 'C-');
    expect(gradeForMarks(56.49), 'D+');
    expect(gradeForMarks(51.5), 'D');
    expect(gradeForMarks(51.49), 'D-');
    expect(gradeForMarks(50), 'D-');
    expect(gradeForMarks(49.5), 'D-');
    expect(gradeForMarks(49.49), 'F');
    expect(gradeForMarks(0), 'F');
  });

  test('needed marks reach the rounded cut-off, except for A+', () {
    final marks = CourseMarks.fromParts({'Mid': 50, 'Final': 50}).replace(
      0,
      const MarkPart(
        name: 'Mid',
        weight: 50,
        scores: [MarkScore(got: 45, outOf: 50)],
      ),
    );
    expect(marks.need(90)! * 50, closeTo(44.5, 0.001));
    expect(marks.need(97), isNull);
    expect(marks.need(85)! * 50, closeTo(39.5, 0.001));
    final strong = marks.replace(
      0,
      const MarkPart(
        name: 'Mid',
        weight: 50,
        scores: [MarkScore(got: 50, outOf: 50)],
      ),
    );
    expect(strong.need(97)! * 50, closeTo(47, 0.001));
    expect(strong.need(50), isNull);
    final nearly = CourseMarks([
      const MarkPart(
        name: 'Mid',
        weight: 100,
        scores: [MarkScore(got: 89.5, outOf: 100)],
      ),
    ]);
    expect(nearly.grade, 'A');
    expect(nearly.need(90), isNull);
  });

  test('partial marks give the pace, the best case and what is needed', () {
    expect(sample.total(), closeTo(46, 1e-9));
    expect(sample.gradedWeight, 60);
    expect(sample.total(1), closeTo(86, 1e-9));
    expect(sample.pace, closeTo(76.667, 0.001));
    expect(sample.grade, 'B');
    expect(sample.need(90), isNull);
    expect(sample.need(85)! * 40, closeTo(38.5, 0.001));
    expect(sample.need(75)! * 40, closeTo(28.5, 0.001));
    expect(sample.need(40), isNull);
  });

  test('a finished course uses the real total', () {
    final done = sample.replace(4, _single('Final', 40, 34));
    expect(done.pending, isEmpty);
    expect(done.total(), closeTo(80, 1e-9));
    expect(done.grade, 'B+');
  });

  test('best of keeps the highest scores', () {
    const quiz = MarkPart(
      name: 'Quiz',
      weight: 15,
      best: 3,
      scores: [
        MarkScore(got: 10, outOf: 10),
        MarkScore(got: 2, outOf: 10),
        MarkScore(got: 16, outOf: 20),
        MarkScore(got: 9, outOf: 10),
      ],
    );
    expect(quiz.earned(), closeTo((1 + 0.9 + 0.8) * 5, 1e-9));
    expect(quiz.gradedWeight, 15);
    const early = MarkPart(
      name: 'Quiz',
      weight: 15,
      best: 3,
      scores: [
        MarkScore(got: 5, outOf: 10),
        MarkScore(outOf: 10),
        MarkScore(outOf: 10),
        MarkScore(outOf: 10),
      ],
    );
    expect(early.earned(), closeTo(2.5, 1e-9));
    expect(early.gradedWeight, closeTo(5, 1e-9));
    expect(early.earned(1), closeTo(15, 1e-9));
  });

  test('a later quiz can still replace a low one', () {
    final marks = CourseMarks([
      const MarkPart(
        name: 'Quiz',
        weight: 100,
        best: 1,
        scores: [MarkScore(got: 5, outOf: 10), MarkScore(outOf: 10)],
      ),
    ]);
    expect(marks.total(), closeTo(50, 1e-9));
    expect(marks.total(1), closeTo(100, 1e-9));
    expect(marks.need(80.5), closeTo(0.8, 0.001));
  });

  test('no grade without marks or when parts do not add up to 100', () {
    expect(theory.addsUp, isTrue);
    expect(theory.grade, isNull);
    expect(theory.pace, isNull);
    final short = CourseMarks([_single('Mid', 30, 30)]);
    expect(short.addsUp, isFalse);
    expect(short.grade, isNull);
    expect(const CourseMarks([]).grade, isNull);
  });

  test('zero is a mark, over-full marks are capped and bad input is safe', () {
    expect(CourseMarks([_single('Final', 100, 0)]).grade, 'F');
    const over = MarkScore(got: 12, outOf: 10);
    expect(over.isOver, isTrue);
    expect(over.ratio(0), 1);
    expect(const MarkScore(got: 5, outOf: 0).isPending, isTrue);
    const tooMany = MarkPart(
      name: 'Quiz',
      weight: 10,
      best: 9,
      scores: [MarkScore(got: 10, outOf: 10)],
    );
    expect(tooMany.earned(), 10);
  });

  test('marks survive being saved and read back', () {
    final restored = CourseMarks.fromJson(
      jsonDecode(jsonEncode(sample.toJson())) as List<dynamic>,
    );
    expect(restored.total(), closeTo(46, 1e-9));
    expect(restored.grade, 'B');
    expect(restored.pending.single.$1.name, 'Final');
  });

  test('marks print without extra zeros', () {
    expect(formatMarks(46), '46');
    expect(formatMarks(7.5), '7.5');
    expect(formatMarks(76.6666), '76.67');
  });

  test('adding, deleting and reweighing keep the marks already given', () {
    expect(MarkPart.usual('Mid', 30).withWeight(25).scores.single.outOf, 25);
    final graded = _single('Mid', 30, 21).withWeight(25);
    expect(graded.scores.single.outOf, 30);
    expect(graded.earned(), closeTo(17.5, 1e-9));
    final quiz = theory.parts[1];
    expect(quiz.best, 3);
    final more = quiz
        .withScore(0, const MarkScore(got: 9, outOf: 15))
        .addScore();
    expect(more.scores.length, 5);
    expect(more.scores.first.got, 9);
    expect(more.best, 3);
    final fewer = more.removeScore(4).removeScore(3);
    expect(fewer.scores.length, 3);
    expect(fewer.best, isNull);
    expect(quiz.withBest(4).best, isNull);
    expect(quiz.withName('Viva').best, 3);
  });

  test('every course on GitHub is valid and adds up to 100', () {
    final json =
        jsonDecode(File('course_marks.json').readAsStringSync())
            as Map<String, dynamic>;
    for (final MapEntry(key: code, value: parts) in json.entries) {
      expect(code, matches(RegExp(r'^[A-Z]{3}\d{3}$')));
      var total = 0.0;
      for (final MapEntry(key: name, value: worth) in (parts as Map).entries) {
        expect(name, allOf(isNotEmpty, hasLength(lessThanOrEqualTo(24))));
        expect(name, isNot(kBonusPart), reason: code);
        expect(worth, greaterThan(0), reason: code);
        total += worth as num;
      }
      expect(total, closeTo(100, 1e-9), reason: '$code must add up to 100');
    }
    expect(CourseParts.decode(json), hasLength(json.length));
  });

  test('a broken course is skipped and the rest still work', () {
    final courses = CourseParts.decode({
      ' cse320 ': {'Mid': 40, 'Final': 60},
      'CSE110': {'Mid': 40, 'Final': 50},
      'CSE111': {'Mid': '40', 'Final': 60},
      'CSE220': {'Mid': -10, 'Final': 110},
      'CSE221': 100,
    });
    expect(courses, {
      'CSE320': {'Mid': 40.0, 'Final': 60.0},
    });
    expect(CourseParts.decode([]), isNull);
    expect(CourseParts.decode({'CSE110': {}}), isNull);
  });

  test('quizzes start as best 3 of 4 and everything else as one score', () {
    for (final name in ['Quiz', 'Quizzes', 'Lab Quiz']) {
      final quiz = MarkPart.usual(name, 15);
      expect((quiz.scores.length, quiz.best), (4, 3));
      expect(quiz.withWeight(20).scores.last.outOf, 20);
    }
    expect(MarkPart.usual('Assignment', 10).scores, hasLength(1));
  });

  test('a saved split follows GitHub and keeps every mark it can', () {
    final next = {
      'Participation': 5.0,
      'Quiz': 25.0,
      'Mid': 30.0,
      'Viva': 40.0,
    };
    final moved = sample.add(kBonusPart, 5).withSplit(next);
    expect(moved.split, next);
    expect(moved.parts.map((part) => part.graded), [1, 1, 1, 0]);
    expect(moved.parts[1].earned(), closeTo(20, 1e-9));
    expect((sample.graded, moved.graded), (4, 3));
    expect(sample.withSplit({...next, 'Assignment': 10}).graded, 4);
  });

  test('bonus adds on top, never counts as pending and stops at 100', () {
    final marks = sample.add(kBonusPart, 5);
    expect(marks.pending.single.$1.name, 'Final');
    expect(marks.gradedWeight, 60);
    expect(marks.need(90), isNull);
    final graded = marks.replace(5, _single(kBonusPart, 5, 4));
    expect(graded.addsUp, isTrue);
    expect(graded.total(), closeTo(50, 1e-9));
    expect(graded.total(1), closeTo(90, 1e-9));
    expect(graded.pace, closeTo(80.667, 0.001));
    expect(graded.need(85)! * 40, closeTo(34.5, 0.001));
    final full = CourseMarks([
      _single('Final', 100, 98),
      _single(kBonusPart, 5, 5),
    ]);
    expect(full.total(), 100);
    final only = CourseMarks([
      _single('Final', 100),
      _single(kBonusPart, 5, 5),
    ]);
    expect((only.hasMarks, only.grade), (false, null));
  });
}
