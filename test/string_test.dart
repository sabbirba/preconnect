import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/tools/string_utils.dart';

void main() {
  group('formatAmount', () {
    test('groups digits the Bangladeshi way', () {
      expect(formatAmount(999), '999');
      expect(formatAmount(12345), '12,345');
      expect(formatAmount(123456), '1,23,456');
      expect(formatAmount(1234.6), '1,235');
      expect(formatAmount(-1234), '-1,234');
    });
  });

  group('fileKindOf', () {
    test(
      'finds the PDF header in the first kilobyte and its end marker in the last',
      () {
        expect(
          fileKindOf(utf8.encode('%PDF-1.7\nrest\n%%EOF\n')),
          FileKind.pdf,
        );
        expect(
          fileKindOf([
            ...List.filled(500, 0x20),
            ...utf8.encode('%PDF-1.4\n%%EOF'),
          ]),
          FileKind.pdf,
        );
      },
    );

    test('reads PostScript, JPEG and PNG from their first bytes', () {
      expect(fileKindOf(utf8.encode('%!PS-Adobe-3.0')), FileKind.postScript);
      expect(fileKindOf([0xFF, 0xD8, 0xFF, 0xE0]), FileKind.jpeg);
      expect(
        fileKindOf([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0]),
        FileKind.png,
      );
    });

    test('ignores the file name and rejects unrelated data', () {
      expect(fileKindOf(utf8.encode('PDF')), isNull);
      expect(fileKindOf(utf8.encode('hello world')), isNull);
      expect(fileKindOf(utf8.encode('notes on %PDF-1.7 headers')), isNull);
      expect(fileKindOf([0x50, 0x4B, 0x03, 0x04]), isNull);
      expect(
        fileKindOf([...List.filled(2000, 0x20), ...utf8.encode('%PDF')]),
        isNull,
      );
    });
  });

  group('rooms', () {
    const combined = 'SUN 2:00PM: 07A-08C; TUE 2:00PM: 09G-31T';

    test('roomForDay picks the room for one day', () {
      expect(roomForDay(combined, 'TUESDAY'), '09G-31T');
      expect(roomForDay(combined, 'SUNDAY'), '07A-08C');
      expect(roomForDay(combined, 'MONDAY'), '');
      expect(roomForDay('Room 5', 'MONDAY'), 'Room 5');
    });

    test('roomsForDays joins the distinct rooms of several days', () {
      expect(roomsForDays(combined, ['SUNDAY', 'TUESDAY']), '07A-08C, 09G-31T');
      expect(roomsForDays('Room 5', ['SUNDAY', 'TUESDAY']), 'Room 5');
    });
  });

  group('pkceAuthUrl', () {
    test('builds the query with encoded values', () {
      final url = ApiConfig.pkceAuthUrl(
        endpoint: 'https://sso.example/auth',
        clientId: 'client',
        redirectUri: 'https://app.example/cb?x=1',
        codeChallenge: 'a+b/c=',
      );
      final uri = Uri.parse(url);
      expect(uri.queryParameters['client_id'], 'client');
      expect(uri.queryParameters['redirect_uri'], 'https://app.example/cb?x=1');
      expect(uri.queryParameters['code_challenge'], 'a+b/c=');
      expect(uri.queryParameters['code_challenge_method'], 'S256');
      expect(uri.queryParameters['response_type'], 'code');
      expect(uri.queryParameters.containsKey('kc_idp_hint'), isFalse);
    });

    test('adds the identity provider hint when given', () {
      final uri = Uri.parse(
        ApiConfig.pkceAuthUrl(
          endpoint: 'https://sso.example/auth',
          clientId: 'client',
          redirectUri: 'https://app.example/cb',
          codeChallenge: 'abc',
          idp: 'google',
        ),
      );
      expect(uri.queryParameters['kc_idp_hint'], 'google');
      expect(uri.queryParameters['code_challenge'], 'abc');
    });
  });

  test('errors read as plain sentences', () {
    const offline = 'Could not connect. Check your internet connection.';
    expect(errorText(Exception('Could not sign in')), 'Could not sign in.');
    expect(errorText(StateError('Sign in again.')), 'Sign in again.');
    expect(errorText('SocketException: Failed host lookup'), offline);
    for (final raw in [null, '', 'Exception: {"code": 500}']) {
      expect(errorText(raw), 'Something went wrong. Try again.');
    }
  });
}
