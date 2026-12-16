import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/model/course_splits.dart';

MarkPart _single(String name, double weight, [double? got]) => MarkPart(
  name: name,
  weight: weight,
  scores: [MarkScore(got: got, outOf: weight)],
);

void main() {
  final theory = startingMarks('HUM101', hasLab: false);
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
    expect(gradeForMarks(96.9), 'A');
    expect(gradeForMarks(90), 'A');
    expect(gradeForMarks(89.99), 'A-');
    expect(gradeForMarks(57), 'C-');
    expect(gradeForMarks(56.5), 'D+');
    expect(gradeForMarks(51.9), 'D-');
    expect(gradeForMarks(50), 'D-');
    expect(gradeForMarks(49.9), 'F');
    expect(gradeForMarks(0), 'F');
  });

  test('partial marks give the pace, the best case and what is needed', () {
    expect(sample.total(), closeTo(46, 1e-9));
    expect(sample.gradedWeight, 60);
    expect(sample.total(1), closeTo(86, 1e-9));
    expect(sample.pace, closeTo(76.667, 0.001));
    expect(sample.grade, 'B');
    expect(sample.need(90), isNull);
    expect(sample.need(85)! * 40, closeTo(39, 0.001));
    expect(sample.need(75)! * 40, closeTo(29, 0.001));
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
    expect(marks.need(80), closeTo(0.8, 0.001));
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
    expect(MarkPart.even('Mid', 30).withWeight(25).scores.single.outOf, 25);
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

  test('every starting split reads fully and adds up to 100', () {
    for (final MapEntry(key: code, value: split) in kCourseSplits.entries) {
      final marks = startingMarks(code, hasLab: false);
      expect(marks.weight, closeTo(100, 1e-9), reason: code);
      expect(marks.parts.length, split.split(', ').length, reason: code);
      expect(
        marks.parts.map((part) => part.name).toSet().length,
        marks.parts.length,
        reason: code,
      );
    }
    for (final hasLab in [false, true]) {
      final marks = startingMarks('XYZ999', hasLab: hasLab);
      expect(marks.weight, 100);
      expect(marks.parts.any((part) => part.name == 'Lab'), hasLab);
    }
    final quiz = startingMarks('CSE230', hasLab: false).parts[1];
    expect((quiz.scores.length, quiz.best), (5, 3));
    final mid = startingMarks('CSE230', hasLab: false).parts[3];
    expect((mid.weight, mid.scores.single.outOf), (30, 50));
  });

  test('a new part takes what is left of 100', () {
    final added = CourseMarks([_single('Mid', 30)]).add('Final');
    expect(added.parts.last.weight, 70);
    expect(added.removePart(0).parts.single.name, 'Final');
    expect(theory.add('Project').parts.last.weight, 0);
    expect(theory.add(kBonusPart).addsUp, isTrue);
  });

  test('bonus adds on top, never counts as pending and stops at 100', () {
    final marks = sample.add(kBonusPart);
    expect(marks.pending.single.$1.name, 'Final');
    expect(marks.gradedWeight, 60);
    expect(marks.need(90), isNull);
    final graded = marks.replace(5, _single(kBonusPart, 5, 4));
    expect(graded.addsUp, isTrue);
    expect(graded.total(), closeTo(50, 1e-9));
    expect(graded.total(1), closeTo(90, 1e-9));
    expect(graded.pace, closeTo(80.667, 0.001));
    expect(graded.need(85)! * 40, closeTo(35, 0.001));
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
