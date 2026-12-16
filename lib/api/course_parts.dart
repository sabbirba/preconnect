import 'package:preconnect/api/github_json.dart';
import 'package:preconnect/model/course_marks.dart';

abstract final class CourseParts {
  static final GithubJson<Map<String, Map<String, double>>> source = GithubJson(
    'course_marks.json',
    decode,
  );

  static Future<void> load() async {
    await source.loadBundled();
    await source.refresh();
  }

  static Map<String, double>? of(String code) =>
      source.latest?[code] ?? source.bundled?[code];

  static Map<String, Map<String, double>>? decode(dynamic json) {
    if (json is! Map) return null;
    final courses = {
      for (final MapEntry(:key, :value) in json.entries)
        if (value is Map && value.values.every((worth) => worth is num))
          '$key'.trim().toUpperCase(): {
            for (final MapEntry(:key, :value) in value.entries)
              '$key'.trim(): (value as num).toDouble(),
          },
    }..removeWhere((_, parts) => !CourseMarks.fromParts(parts).addsUp);
    return courses.isEmpty ? null : courses;
  }
}
