import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/tools/cdn_cache.dart';

abstract final class CourseParts {
  static const String _url =
      'https://raw.githubusercontent.com/sabbirba/preconnect/main/course_marks.json';
  static const String cacheKey = 'course_marks_v1';
  static Map<String, Map<String, double>> _bundled = const {};

  static Future<void> load() async {
    if (_bundled.isEmpty) {
      _bundled =
          decode(
            jsonDecode(await rootBundle.loadString('course_marks.json')),
          ) ??
          const {};
    }
    await _fetch(false);
  }

  static Future<void> refresh() => _fetch(true);

  static Future<void> _fetch(bool forceRefresh) => CdnJsonCache.load(
    url: _url,
    cacheKey: cacheKey,
    decode: decode,
    forceRefresh: forceRefresh,
  );

  static Map<String, double>? of(String code) =>
      CdnJsonCache.peek<Map<String, Map<String, double>>>(cacheKey)?[code] ??
      _bundled[code];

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
