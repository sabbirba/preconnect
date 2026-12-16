import 'package:preconnect/api/github_json.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/cdn_cache.dart';

typedef TextCard = ({String title, String body});
typedef HelpSteps = List<(String, String)>;

class AppContentData {
  const AppContentData({
    this.about,
    this.privacy,
    this.renamedCourses,
    this.lostFoundCategories,
    this.markParts,
    this.help = const {},
  });

  final TextCard? about;
  final TextCard? privacy;
  final Map<String, String>? renamedCourses;
  final List<String>? lostFoundCategories;
  final List<String>? markParts;
  final Map<String, HelpSteps> help;

  static AppContentData? decode(dynamic json) {
    if (json is! Map) return null;
    final renamed = _texts(json['renamedCourses']);
    return AppContentData(
      about: _card(json['about']),
      privacy: _card(json['privacy']),
      renamedCourses: renamed == null
          ? null
          : {
              for (final MapEntry(:key, :value) in renamed.entries)
                key.toUpperCase(): value.toUpperCase(),
            },
      lostFoundCategories: _names(json['lostFoundCategories']),
      markParts: _names(json['markParts']),
      help: {
        if (json['help'] case final Map<dynamic, dynamic> lists)
          for (final MapEntry(:key, :value) in lists.entries)
            if (_texts(value) case final steps? when steps.isNotEmpty)
              '$key': [
                for (final MapEntry(:key, :value) in steps.entries)
                  (key, value),
              ],
      },
    );
  }

  static TextCard? _card(Object? value) => switch (value) {
    {'title': final String title, 'body': final String body}
        when title.trim().isNotEmpty && body.trim().isNotEmpty =>
      (title: title.trim(), body: body.trim()),
    _ => null,
  };

  static Map<String, String>? _texts(Object? value) =>
      value is! Map ||
          value.entries.any(
            (entry) =>
                '${entry.key}'.trim().isEmpty ||
                entry.value is! String ||
                (entry.value as String).trim().isEmpty,
          )
      ? null
      : {
          for (final MapEntry(:key, :value) in value.entries)
            '$key'.trim(): (value as String).trim(),
        };

  static List<String>? _names(Object? value) {
    if (value is! List) return null;
    final names = {
      for (final name in value)
        if (name is String && name.trim().isNotEmpty) name.trim(),
    };
    return names.isEmpty ? null : names.toList();
  }
}

abstract final class AppContent {
  static final GithubJson<AppContentData> source = GithubJson(
    'app_content.json',
    AppContentData.decode,
  );

  static Future<void> loadBundled() async {
    try {
      await source.loadBundled();
    } catch (error) {
      await AppLog.write('AppContent Error: $error');
    }
    _apply();
    CdnJsonCache.revision.addListener(_apply);
  }

  static Future<void> refresh() => source.refresh();

  static void _apply() =>
      renamedCourseCodes = _pick((data) => data.renamedCourses) ?? const {};

  static T? _pick<T>(T? Function(AppContentData data) select) {
    final latest = source.latest;
    final bundled = source.bundled;
    return (latest == null ? null : select(latest)) ??
        (bundled == null ? null : select(bundled));
  }

  static TextCard get about =>
      _pick((data) => data.about) ?? (title: '', body: '');

  static TextCard get privacy =>
      _pick((data) => data.privacy) ?? (title: '', body: '');

  static List<String> get lostFoundCategories =>
      _pick((data) => data.lostFoundCategories) ?? const [];

  static List<String> get markParts =>
      _pick((data) => data.markParts) ?? const [];

  static HelpSteps help(String topic) =>
      _pick((data) => data.help[topic]) ?? const [];
}
