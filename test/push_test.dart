import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:preconnect/features/notifications/data/device_registry.dart';

void main() {
  test('push registration validates the server acknowledgement', () async {
    var status = 500;
    var payload = '{"ok":true}';
    final requests = <http.Request>[];
    final registry = PushDeviceRegistry(
      registerUrl: 'https://example.test/register',
      unregisterUrl: 'https://example.test/unregister',
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(payload, status);
      }),
    );
    await expectLater(
      registry.register(token: 'synthetic_registration', platform: 'android'),
      throwsStateError,
    );
    status = 200;
    payload = '{"ok":false}';
    await expectLater(
      registry.post('https://example.test/subscribe', {'topic': 'all'}),
      throwsStateError,
    );
    payload = '{"ok":true}';
    await registry.register(
      token: 'synthetic_registration',
      platform: 'android',
    );
    expect(jsonDecode(requests.last.body), {
      'token': 'synthetic_registration',
      'platform': 'android',
    });
    await registry.unregister('synthetic_registration');
    expect(requests.last.url.path, '/unregister');
  });

  test('push registration bounds stalled requests', () async {
    final registry = PushDeviceRegistry(
      registerUrl: 'https://example.test/register',
      unregisterUrl: 'https://example.test/unregister',
      timeout: const Duration(milliseconds: 10),
      client: MockClient((_) => Completer<http.Response>().future),
    );
    await expectLater(
      registry.register(token: 'synthetic_registration', platform: 'web'),
      throwsA(isA<TimeoutException>()),
    );
  });
}
