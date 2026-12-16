import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/whats_new.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _changelog = '''
# Changelog

## [Unreleased]

## [2.1.10] — 2026-12-16

- CGPA: new chart.
- iPhone: ask Siri.
- Android alarms: ring on time.
- Pages open faster.
- CGPA: best courses to retake.
- Many fixes.

## [2.1.9] — 2026-12-12

- Bus: live map.
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var changelog = _changelog;

  setUp(() async {
    changelog = _changelog;
    SharedPreferences.setMockInitialValues({});
    await AppStorage.instance.clear();
    rootBundle.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (message) async {
          final key = String.fromCharCodes(message!.buffer.asUint8List());
          return key == 'CHANGELOG.md'
              ? ByteData.sublistView(Uint8List.fromList(changelog.codeUnits))
              : null;
        });
  });

  test('each device only sees its own lines', () {
    List<String> entriesOn(TargetPlatform platform) {
      debugDefaultTargetPlatformOverride = platform;
      final entries = parseReleaseNotes(_changelog).first.entries;
      debugDefaultTargetPlatformOverride = null;
      return entries;
    }

    expect(entriesOn(TargetPlatform.iOS), contains('iPhone: ask Siri.'));
    expect(entriesOn(TargetPlatform.iOS), hasLength(5));
    expect(
      entriesOn(TargetPlatform.android),
      contains('Android alarms: ring on time.'),
    );
    expect(entriesOn(TargetPlatform.macOS), hasLength(4));
  });

  test('only lines added since the last visit are new', () {
    final releases = parseReleaseNotes(_changelog);
    String seen(String version, List<String> entries) =>
        '{"version":"$version","entries":[${entries.map((e) => '"$e"').join(',')}]}';

    expect(unseenReleaseNotes(releases, null).single.version, '2.1.10');
    expect(unseenReleaseNotes(releases, seen('2.1.9', ['Bus: live map.'])), [
      releases.first,
    ]);
    expect(
      unseenReleaseNotes(
        releases,
        seen('2.1.10', releases.first.entries.sublist(1)),
      ).single.entries,
      ['CGPA: new chart.'],
    );
    expect(
      unseenReleaseNotes(releases, seen('2.1.10', releases.first.entries)),
      isEmpty,
    );
    expect(unseenReleaseNotes(releases, seen('2.1.8', [])), releases);
  });

  test('lines about one area are grouped and the rest come last', () {
    expect(groupReleaseEntries(parseReleaseNotes(_changelog).first.entries), {
      'CGPA': ['New chart.', 'Best courses to retake.'],
      'Android alarms': ['Ring on time.'],
      'More Improvements': ['Pages open faster.', 'Many fixes.'],
    });
  });

  test('the real changelog can be read', () {
    final releases = parseReleaseNotes(File('CHANGELOG.md').readAsStringSync());
    expect(releases.length, greaterThan(5));
    expect(
      releases
          .take(5)
          .every((release) => DateTime.tryParse(release.date) != null),
      isTrue,
    );
  });

  Future<bool> open(WidgetTester tester, {required bool signedIn}) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (inner) {
              context = inner;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    WhatsNew.signedInAtLaunch = signedIn;
    rootBundle.clear();
    bool? shown;
    await tester.runAsync(() async {
      final done = WhatsNew.showAfterUpdate(
        context,
      ).then((value) => shown = value);
      await Future.any([done, Future<void>.delayed(Durations.long2)]);
    });
    await tester.pumpAndSettle();
    if (find.text('What\'s New').evaluate().isEmpty) return false;
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(Durations.short1));
    expect(shown, isTrue);
    return true;
  }

  testWidgets('opens once after an update and again only for new lines', (
    tester,
  ) async {
    expect(await open(tester, signedIn: true), isTrue);
    expect(await open(tester, signedIn: true), isFalse);
    changelog = _changelog.replaceFirst('- Many', '- Chat: camera.\n- Many');
    expect(await open(tester, signedIn: true), isTrue);
    changelog = changelog.replaceFirst('Many fixes.', 'Many fixes and more.');
    expect(await open(tester, signedIn: true), isFalse);
  });

  testWidgets('a new user does not see it', (tester) async {
    expect(await open(tester, signedIn: false), isFalse);
    expect(await open(tester, signedIn: true), isFalse);
  });
}
