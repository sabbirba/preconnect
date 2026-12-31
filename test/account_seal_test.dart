import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/shared_widgets/code_share.dart';
import 'package:preconnect/tools/account_seal.dart';
import 'package:preconnect/tools/qr_reader.dart';

import 'fixtures/cipher.dart';

void _signIn(String? account) {
  String part(Object value) => base64Url.encode(utf8.encode(jsonEncode(value)));
  FlutterSecureStorage.setMockInitialValues({
    if (account != null)
      'id_token': '${part({})}.${part({'sub': account})}.${part('x')}',
  });
}

const _known =
    'H6hJaxc83c/XNHinv6K1d2osk3ZMlWrPhYMtglSjvesAAQIDBAUGBwgJCgsMDQ4PFiI6SPqv'
    'GV8X2XI+ELL4GTW41SZk5yY9G2WSmEE/f1EeQehcIrCDSHn9rAO7LzgtwOpyAYQwzXGOwjJY'
    'QTyzxg==';

Matcher _fails(String message) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', message),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const saved = {
    'currentGrades': {'CSE320': 'B+'},
  };

  setUp(() {
    mockCipher();
    _signIn('account-a');
  });

  test('the same account opens its own backup', () async {
    final code = await sealForAccount(jsonEncode(saved));
    expect(await openForAccount(' $code\n'), saved);
  });

  test('the code never shows what it holds', () async {
    final code = await sealForAccount(jsonEncode(saved));
    expect(latin1.decode(base64.decode(code)), isNot(contains('CSE320')));
    expect(await sealForAccount(jsonEncode(saved)), isNot(code));
  });

  test('other, changed, cut and foreign codes are refused', () async {
    final code = await sealForAccount(jsonEncode(saved));
    final bytes = base64.decode(code);
    bytes[70] ^= 1;
    _signIn('account-b');
    final foreign = await sealForAccount(jsonEncode(saved));
    _signIn('account-a');
    for (final bad in [
      foreign,
      base64.encode(bytes),
      code.substring(0, 80),
      'hello',
      '',
      base64.encode(GZipEncoder().encode(utf8.encode('{}'))),
    ]) {
      await expectLater(
        openForAccount(bad),
        _fails('This backup is damaged or from another account.'),
        reason: bad,
      );
    }
  });

  test('the Apple cipher opens a code made elsewhere', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(await openForAccount(_known), saved);
    final code = await sealForAccount(jsonEncode(saved));
    expect(await openForAccount(code), saved);
  }, skip: !Platform.isMacOS);

  test('it asks for a sign-in when the account is not known', () async {
    _signIn(null);
    await expectLater(
      sealForAccount('{}'),
      _fails('Sign in again to use backup.'),
    );
  });

  testWidgets('a busy semester still fits in one QR picture', (tester) async {
    final code = await sealForAccount(
      jsonEncode({
        'courseMarks': {
          for (var course = 0; course < 6; course++)
            'CSE${320 + course}': {
              'session': 627123,
              'picked': false,
              'own': true,
              'parts': [
                for (final (index, name) in [
                  'Quiz',
                  'Assignment',
                  'Mid',
                  'Lab',
                  'Project',
                  'Final',
                ].indexed)
                  {
                    'name': name,
                    'weight': 5.0 + index * 5,
                    'scores': [
                      for (var score = 0; score < 4; score++)
                        {
                          'got': (course * 7 + score * 3) % 20 + .5,
                          'outOf': 20.0,
                        },
                    ],
                  },
              ],
            },
        },
        'plannedCourses': [
          for (var course = 0; course < 25; course++)
            {
              'term': 6 + course ~/ 4,
              'code': 'CSE${400 + course}',
              'title': 'Planned Course Number $course',
              'credit': '3',
              'grade': 'A',
            },
        ],
      }),
    );
    await tester.runAsync(() async {
      final picture = await decodeImageFromList(await qrPicture(code));
      final pixels = await picture.toByteData();
      expect(
        readQrPixels(
          pixels!.buffer.asUint8List(),
          picture.width,
          picture.height,
        ),
        code,
      );
    });
  });

  testWidgets('a dense QR picture reads back', (tester) async {
    final random = Random(25);
    final code = base64.encode(List.generate(2100, (_) => random.nextInt(256)));
    await tester.runAsync(() async {
      final picture = await decodeImageFromList(await qrPicture(code));
      final pixels = await picture.toByteData();
      expect(
        readQrPixels(
          pixels!.buffer.asUint8List(),
          picture.width,
          picture.height,
        ),
        code,
      );
    });
  });
}
