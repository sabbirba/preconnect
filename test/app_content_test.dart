import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/cdn_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final file = File('app_content.json').readAsStringSync();
  final json = jsonDecode(file) as Map<String, dynamic>;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppStorage.initialize(
      cacheDirectory: await Directory.systemTemp.createTemp('content_'),
    );
  });

  test('the file on GitHub is complete and every help topic is used', () {
    final data = AppContentData.decode(json)!;
    expect(data.about, isNotNull);
    expect(data.privacy, isNotNull);
    expect(data.renamedCourses, {'EMB101': 'DEV101'});
    expect(data.lostFoundCategories, json['lostFoundCategories']);
    expect(data.markParts, json['markParts']);
    expect(data.markParts!.every((name) => name.length <= 24), isTrue);
    expect(data.help.keys, (json['help'] as Map).keys);

    final code = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .map((file) => file.readAsStringSync())
        .join();
    final used = {
      for (final pattern in [
        RegExp(r"help: '([^']+)'"),
        RegExp(r"AppContent\.help\(\s*'([^']+)'"),
        RegExp(r"showAppHelp\(\s*context,\s*'[^']+',\s*'([^']+)'"),
      ])
        for (final match in pattern.allMatches(code)) match[1]!,
      'Widget Android',
      'Widget iPhone',
    };
    expect(used, data.help.keys.toSet());
  });

  test('a broken section is skipped and the rest still works', () {
    final data = AppContentData.decode({
      'about': {'title': 'Hi'},
      'renamedCourses': {'abc101': 'xyz101'},
      'lostFoundCategories': ['Keys', ' ', 5, 'Keys'],
      'markParts': 'Quiz',
      'help': {
        'Good': {'Step': 'Text'},
        'Bad': {'Step': 1},
        'Empty': <String, String>{},
      },
    })!;
    expect(data.about, isNull);
    expect(data.renamedCourses, {'ABC101': 'XYZ101'});
    expect(data.lostFoundCategories, ['Keys']);
    expect(data.markParts, isNull);
    expect(data.help, {
      'Good': [('Step', 'Text')],
    });
    expect(AppContentData.decode([]), isNull);
  });

  test(
    'tags skip unchanged downloads and edits replace the built-in text',
    () async {
      await AppContent.loadBundled();
      final builtIn = AppContent.about.title;
      expect(builtIn, isNotEmpty);
      expect(AppContent.help('Marks'), isNotEmpty);

      final sent = <String?>[];
      var body = jsonEncode({
        'about': {'title': 'New', 'body': 'Text'},
        'renamedCourses': {'OLD101': 'NEW101'},
      });
      var tag = 'W/"one"';
      var status = 200;
      final client = MockClient((request) async {
        final known = request.headers['If-None-Match'];
        sent.add(known);
        if (status != 200) return http.Response('', status);
        return known == tag
            ? http.Response('', 304)
            : http.Response(body, 200, headers: {'etag': tag});
      });
      Future<void> check() => CdnJsonCache.load(
        url: 'https://example.com/app_content.json',
        cacheKey: AppContent.source.cacheKey,
        decode: AppContentData.decode,
        forceRefresh: true,
        client: client,
      );

      await check();
      expect(AppContent.about.title, 'New');
      expect(courseCodeKey('old101'), 'NEW101');
      expect(courseCodeKey('EMB101'), 'EMB101');
      expect(AppContent.help('Marks'), isNotEmpty);
      expect(AppContent.markParts, contains('Quiz'));

      await check();
      expect(AppContent.about.title, 'New');

      body = jsonEncode({
        'about': {'title': 'Newer', 'body': 'Text'},
      });
      tag = 'W/"two"';
      await check();
      expect(AppContent.about.title, 'Newer');
      expect(courseCodeKey('EMB101'), 'DEV101');

      status = 500;
      await check();
      expect(AppContent.about.title, 'Newer');
      status = 200;
      body = '{broken';
      tag = 'W/"three"';
      await check();
      expect(AppContent.about.title, 'Newer');
      expect(sent, [null, 'W/"one"', 'W/"one"', 'W/"two"', 'W/"two"']);
    },
  );

  test('an unforced check waits until the saved copy is old', () async {
    var calls = 0;
    Future<Map<String, dynamic>?> load() => CdnJsonCache.load(
      url: 'https://example.com/a.json',
      cacheKey: 'age_test',
      decode: (json) => json as Map<String, dynamic>,
      maxAge: const Duration(minutes: 5),
      client: MockClient((_) async {
        calls++;
        return http.Response('{"a":$calls}', 200);
      }),
    );
    expect(await load(), {'a': 1});
    expect(await load(), {'a': 1});
    expect(calls, 1);
  });
}
