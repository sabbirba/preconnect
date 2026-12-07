import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/mercure_service.dart';
import 'package:preconnect/tools/app_logout.dart';

void main() {
  pushResults();

  test('reads the hub cookie from the dedicated header first', () {
    expect(
      AppLogout.mercureCookie({
        'x-mercure-authorization': 'synthetic.jwt.value',
        'set-cookie': 'mercureAuthorization=other; Path=/',
      }),
      'mercureAuthorization=synthetic.jwt.value',
    );
    expect(
      AppLogout.mercureCookie({
        'x-mercure-authorization': 'mercureAuthorization=synthetic.jwt',
      }),
      'mercureAuthorization=synthetic.jwt',
    );
  });

  test('falls back to the cookie name and value only', () {
    expect(
      AppLogout.mercureCookie({
        'set-cookie':
            'mercureAuthorization=synthetic.jwt; Path=/.well-known/mercure; Secure; HttpOnly',
      }),
      'mercureAuthorization=synthetic.jwt',
    );
    expect(AppLogout.mercureCookie({'set-cookie': 'other=1'}), isNull);
    expect(AppLogout.mercureCookie(const {}), isNull);
  });
}

void push(String type, Object? data) => MercureService.instance.handleData(
  jsonEncode({'type': 'event.$type', 'data': data}),
);

void pushResults() {
  test(
    'an add waits for the pushed result, even one sent before the reply',
    () async {
      final pushed = <String>[];
      await awaitConnectResult('PRE_ADV_MODIFY_STATUS', 'ADDED', () async {
        push('section-updated', {'section': 1});
        push('PRE_ADV_MODIFY_STATUS', 'ADDED');
        pushed.add('sent');
      });
      expect(pushed, ['sent']);
    },
  );

  test('a pushed error or repeat notice becomes the failure message', () async {
    await expectLater(
      awaitConnectResult('WISH_LIST_MODIFY_STATUS', 'ADDED', () async {
        push('WISH_LIST_MODIFY_STATUS', 'Credit limit exceeded');
      }),
      throwsA(
        isA<ConnectPushError>().having(
          (error) => error.message,
          'message',
          'Credit limit exceeded',
        ),
      ),
    );
    await expectLater(
      awaitConnectResult('PRE_ADV_MODIFY_STATUS', 'ADDED', () async {
        push('PRE_ADV_MODIFY_STATUS', {
          'type': 'REPEAT',
          'message': 'This is a repeat course',
        });
      }),
      throwsA(
        isA<ConnectPushError>().having(
          (error) => error.message,
          'message',
          'REPEAT: This is a repeat course',
        ),
      ),
    );
  });

  test('a failed request fails at once without waiting for a push', () async {
    await expectLater(
      awaitConnectResult(
        'PRE_ADV_MODIFY_STATUS',
        'DROPPED',
        () async => throw StateError('400'),
      ),
      throwsStateError,
    );
  });
}
