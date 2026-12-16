import 'dart:math' as math;

const List<(String, double)> kGradeCutoffs = <(String, double)>[
  ('A+', 97),
  ('A', 90),
  ('A-', 85),
  ('B+', 80),
  ('B', 75),
  ('B-', 70),
  ('C+', 65),
  ('C', 60),
  ('C-', 57),
  ('D+', 55),
  ('D', 52),
  ('D-', 50),
  ('F', 0),
];

const String kBonusPart = 'Bonus';

const Map<String, double> kUsualWorth = <String, double>{
  'Attendance': 5,
  'Quiz': 15,
  'Assignment': 10,
  'Mid': 30,
  'Final': 40,
  'Lab': 20,
  'Project': 10,
  'Participation': 5,
  kBonusPart: 5,
};
const double _tolerance = 1e-6;

String gradeForMarks(double marks) {
  for (final (grade, cutoff) in kGradeCutoffs) {
    if (marks + _tolerance >= cutoff) return grade;
  }
  return 'F';
}

String formatMarks(double value) {
  final rounded = (value * 100).round() / 100;
  return rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toString();
}

class MarkScore {
  const MarkScore({this.got, required this.outOf});

  factory MarkScore.fromJson(Map<dynamic, dynamic> json) => MarkScore(
    got: (json['got'] as num?)?.toDouble(),
    outOf: (json['outOf'] as num?)?.toDouble() ?? 0,
  );

  final double? got;
  final double outOf;

  bool get isPending => got == null || outOf <= 0;
  bool get isOver => got != null && got! > outOf;

  double ratio(double pending) =>
      isPending ? pending : (got! / outOf).clamp(0.0, 1.0);

  Map<String, dynamic> toJson() => {'got': ?got, 'outOf': outOf};
}

class MarkPart {
  const MarkPart({
    required this.name,
    required this.weight,
    required this.scores,
    this.best,
  });

  factory MarkPart.usual(String name, double weight) {
    final isQuiz = name.toLowerCase().contains('quiz');
    return MarkPart(
      name: name,
      weight: weight,
      best: isQuiz ? 3 : null,
      scores: List.filled(isQuiz ? 4 : 1, MarkScore(outOf: weight)),
    );
  }

  factory MarkPart.fromJson(Map<dynamic, dynamic> json) => MarkPart(
    name: '${json['name'] ?? ''}',
    weight: (json['weight'] as num?)?.toDouble() ?? 0,
    best: (json['best'] as num?)?.toInt(),
    scores: [
      for (final score in json['scores'] as List? ?? const [])
        if (score is Map) MarkScore.fromJson(score),
    ],
  );

  final String name;
  final double weight;
  final List<MarkScore> scores;
  final int? best;

  bool get isBonus => name == kBonusPart;

  int get counted =>
      scores.isEmpty ? 0 : (best ?? scores.length).clamp(1, scores.length);

  int get graded => scores.where((score) => !score.isPending).length;

  double earned([double pending = 0]) {
    if (scores.isEmpty) return 0;
    final ratios = [for (final score in scores) score.ratio(pending)]
      ..sort((a, b) => b.compareTo(a));
    return ratios.take(counted).fold(0.0, (sum, ratio) => sum + ratio) *
        weight /
        counted;
  }

  double get gradedWeight =>
      counted == 0 ? 0 : math.min(graded, counted) * weight / counted;

  MarkPart _with({
    String? name,
    double? weight,
    List<MarkScore>? scores,
    required int? best,
  }) {
    final next = scores ?? this.scores;
    return MarkPart(
      name: name ?? this.name,
      weight: weight ?? this.weight,
      scores: next,
      best: best != null && best < next.length ? best : null,
    );
  }

  MarkPart withScore(int index, MarkScore score) =>
      _with(scores: [...scores]..[index] = score, best: best);

  MarkPart addScore() => _with(
    scores: [
      ...scores,
      MarkScore(outOf: scores.isEmpty ? weight : scores.last.outOf),
    ],
    best: best,
  );

  MarkPart removeScore(int index) =>
      _with(scores: [...scores]..removeAt(index), best: best);

  MarkPart withBest(int count) => _with(best: count);

  MarkPart withName(String name) => _with(name: name, best: best);

  MarkPart withWeight(double weight) => _with(
    weight: weight,
    scores: [
      for (final score in scores)
        score.isPending && score.outOf == this.weight
            ? MarkScore(outOf: weight)
            : score,
    ],
    best: best,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'weight': weight,
    'best': ?best,
    'scores': [for (final score in scores) score.toJson()],
  };
}

class CourseMarks {
  const CourseMarks(this.parts);

  factory CourseMarks.fromJson(List<dynamic> json) => CourseMarks([
    for (final part in json)
      if (part is Map) MarkPart.fromJson(part),
  ]);

  factory CourseMarks.fromParts(Map<String, double> parts) => CourseMarks([
    for (final MapEntry(:key, :value) in parts.entries)
      if (key.isNotEmpty && value > 0) MarkPart.usual(key, value),
  ]);

  final List<MarkPart> parts;

  Iterable<MarkPart> get _core => parts.where((part) => !part.isBonus);

  double get _bonus => parts
      .where((part) => part.isBonus)
      .fold(0, (sum, part) => sum + part.earned());

  double _earned([double pending = 0]) =>
      _core.fold(0, (sum, part) => sum + part.earned(pending));

  double get weight => _core.fold(0, (sum, part) => sum + part.weight);

  double get left => 100 - weight;

  bool get addsUp => left.abs() < _tolerance;

  Map<String, double> get split => {
    for (final part in _core) part.name: part.weight,
  };

  double total([double pending = 0]) =>
      math.min(math.max(100, weight), _earned(pending) + _bonus);

  double get gradedWeight =>
      _core.fold(0, (sum, part) => sum + part.gradedWeight);

  bool get hasMarks => gradedWeight > 0;

  List<(MarkPart, MarkScore)> get pending => [
    for (final part in _core)
      for (final score in part.scores)
        if (score.isPending && part.weight > 0) (part, score),
  ];

  double? get pace {
    final graded = gradedWeight;
    return graded <= 0
        ? null
        : math.min(100, _earned() / graded * 100 + _bonus);
  }

  String? get grade {
    final pace = this.pace;
    if (!addsUp || pace == null) return null;
    return gradeForMarks(pending.isEmpty ? total() : pace);
  }

  double? need(double cutoff) {
    if (total() + _tolerance >= cutoff || total(1) + _tolerance < cutoff) {
      return null;
    }
    var low = 0.0;
    var high = 1.0;
    for (var i = 0; i < 40; i++) {
      final middle = (low + high) / 2;
      if (total(middle) + _tolerance >= cutoff) {
        high = middle;
      } else {
        low = middle;
      }
    }
    return high;
  }

  CourseMarks replace(int index, MarkPart part) =>
      CourseMarks([...parts]..[index] = part);

  CourseMarks add(String name) {
    final usual = name == 'Final' && left <= 50
        ? left
        : kUsualWorth[name] ?? 10;
    return CourseMarks([
      ...parts,
      MarkPart.usual(name, name == kBonusPart ? usual : math.min(usual, left)),
    ]);
  }

  CourseMarks withSplit(Map<String, double> split) {
    final current = {for (final part in parts) part.name: part};
    return CourseMarks([
      for (final MapEntry(:key, :value) in split.entries)
        current[key]?.withWeight(value) ?? MarkPart.usual(key, value),
      for (final part in parts)
        if (part.isBonus) part,
    ]);
  }

  bool losesMarksIn(Map<String, double> split) =>
      _core.any((part) => part.graded > 0 && !split.containsKey(part.name));

  CourseMarks removePart(int index) => CourseMarks([...parts]..removeAt(index));

  List<Map<String, dynamic>> toJson() => [
    for (final part in parts) part.toJson(),
  ];
}
