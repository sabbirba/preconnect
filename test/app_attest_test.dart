import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:preconnect/api/app_attest.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('preconnect/attest');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  final requests = <http.Request>[];
  var keys = 0;
  var invalidKey = false;
  var supported = true;
  late Directory directory;

  AppAttest attest({int registerStatus = 204}) => AppAttest(
    client: MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/attest/challenge') {
        return http.Response(jsonEncode({'challenge': 'challenge_one'}), 200);
      }
      return http.Response('', registerStatus);
    }),
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('preconnect_attest_');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppStorage.initialize(cacheDirectory: directory);
    calls.clear();
    requests.clear();
    keys = 0;
    invalidKey = false;
    supported = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      final arguments = (call.arguments as Map?)?.cast<String, String>();
      switch (call.method) {
        case 'supported':
          return supported;
        case 'generateKey':
          keys++;
          return 'key_$keys';
        case 'attest':
          return 'attestation_for_${arguments!['challenge']}';
        case 'assertion':
          if (invalidKey) {
            throw PlatformException(code: 'invalid_key');
          }
          return 'signed:${arguments!['keyId']}:${arguments['clientData']}';
        case 'deviceToken':
          return 'device_token';
      }
      return null;
    });
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
    await directory.delete(recursive: true);
  });

  test(
    'registers once, then signs each request with time, method and path',
    () async {
      final service = attest();
      final headers = await service.headers('post', '/api/swap/post');
      final time = headers['X-Attest-Time']!;
      expect(headers, {
        'X-Attest-Key': 'key_1',
        'X-Attest-Assertion': 'signed:key_1:$time:POST:/api/swap/post',
        'X-Attest-Time': time,
      });
      expect(requests.map((request) => request.url.path), [
        '/attest/challenge',
        '/attest/register',
      ]);
      expect(jsonDecode(requests.last.body), {
        'keyId': 'key_1',
        'attestation': 'attestation_for_challenge_one',
        'challenge': 'challenge_one',
      });
      await service.headers('POST', '/api/chat/session');
      expect(requests, hasLength(2));
      expect(
        await AppAttest(
          client: MockClient((_) async => http.Response('', 500)),
        ).headers('POST', '/x'),
        hasLength(3),
      );
    },
  );

  test(
    'an invalid key is forgotten and replaced on the next request',
    () async {
      final service = attest();
      await service.headers('POST', '/x');
      invalidKey = true;
      expect(await service.headers('POST', '/x'), isEmpty);
      invalidKey = false;
      expect((await service.headers('POST', '/x'))['X-Attest-Key'], 'key_2');
    },
  );

  test('unsupported devices and other platforms send nothing', () async {
    supported = false;
    expect(await attest().headers('POST', '/x'), isEmpty);
    expect(requests, isEmpty);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls.clear();
    expect(await attest().headers('POST', '/x'), isEmpty);
    expect(calls, isEmpty);
  });

  test('a failed registration waits before trying again', () async {
    final service = attest(registerStatus: 400);
    expect(await service.headers('POST', '/x'), isEmpty);
    expect(await service.headers('POST', '/x'), isEmpty);
    expect(calls.where((method) => method == 'generateKey'), hasLength(1));
  });

  test('the device token is sent signed at most twice a day', () async {
    final service = attest();
    await service.syncDevice();
    await service.syncDevice();
    final sync = requests.where((r) => r.url.path == '/attest/device').toList();
    expect(sync, hasLength(1));
    expect(jsonDecode(sync.single.body), {'deviceToken': 'device_token'});
    expect(
      sync.single.headers['X-Attest-Assertion'],
      startsWith('signed:key_1:'),
    );
    expect(
      sync.single.headers['X-Attest-Assertion'],
      endsWith(':POST:/attest/device'),
    );
  });
}
