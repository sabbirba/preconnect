import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/shared_widgets/code_share.dart';
import 'package:preconnect/tools/account_seal.dart';
import 'package:preconnect/tools/qr_reader.dart';

void _signIn(String? account) {
  String part(Object value) => base64Url.encode(utf8.encode(jsonEncode(value)));
  FlutterSecureStorage.setMockInitialValues({
    if (account != null)
      'id_token': '${part({})}.${part({'sub': account})}.${part('x')}',
  });
}

Matcher _fails(String message) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', message),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const saved = {
    'currentGrades': {'CSE320': 'B+'},
  };

  setUp(() => _signIn('account-a'));

  test('the same account opens its own backup', () async {
    final code = await sealForAccount(jsonEncode(saved));
    expect(await openForAccount(' $code\n'), saved);
  });

  test('a backup made before opens on every platform', () async {
    const code =
        'UEsDBBQAAQhjAJphnl12L6hPPwAAACEAAAAEAAsAZGF0YQGZBwABAEFFAwgAmYa0e9HTcV'
        '6vftZfJIiftGpQWtO0p5pnu7z/o+KpPX119b00H0EdcBAdSf4H5t0zAaX4Ml0QHdWGJSFE'
        'PejGUEsBAhQAFAABCGMAmmGeXXYvqE8/AAAAIQAAAAQAFAAAAAAAAAAAAKQBAAAAAGRhdG'
        'EBmQcAAQBBRQMIAFVUBQAB5aA0a1BLBQYAAAAAAQABAEYAAABsAAAAAAA=';
    expect(await openForAccount(code), saved);
  });

  test('the code never shows what it holds', () async {
    final code = await sealForAccount(jsonEncode(saved));
    expect(latin1.decode(base64.decode(code)), isNot(contains('CSE320')));
    expect(
      () => ZipDecoder()
          .decodeBytes(base64.decode(code), password: 'account-b')
          .single
          .readBytes(),
      throwsA(isA<ArchivePasswordException>()),
    );
    expect(await sealForAccount(jsonEncode(saved)), isNot(code));
  });

  test('another account cannot open it', () async {
    final code = await sealForAccount(jsonEncode(saved));
    _signIn('account-b');
    await expectLater(
      openForAccount(code),
      _fails('This backup is from another account.'),
    );
  });

  test('changed, cut and foreign codes are refused', () async {
    const invalid = 'This backup code is not valid.';
    final code = await sealForAccount(jsonEncode(saved));
    final bytes = base64.decode(code);
    bytes[70] ^= 1;
    for (final bad in [
      base64.encode(bytes),
      code.substring(0, 80),
      'hello',
      '',
      base64.encode(GZipEncoder().encode(utf8.encode('{}'))),
    ]) {
      await expectLater(openForAccount(bad), _fails(invalid), reason: bad);
    }
  });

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
}
