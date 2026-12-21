import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:preconnect/api/advising_service.dart';
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/mercure_service.dart';
import 'package:preconnect/api/wishlist_engine.dart';
import 'package:preconnect/model/advising_phase.dart';
import 'package:preconnect/tools/advising_background.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/sse_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalOnly extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..findProxy = (uri) =>
          uri.host == '127.0.0.1' ? 'DIRECT' : 'PROXY 127.0.0.1:1';
  }
}

class _Probe extends ChangeNotifier with ActivityLogger {
  @override
  String get helperName => 'Test Helper';
}

class _FakeConnect {
  _FakeConnect({
    this.offered = const [],
    this.sessionFailures = 0,
    this.permissionStatus = 200,
    this.probation = false,
  });

  final List<Map<String, dynamic>> offered;
  int sessionFailures;
  final int permissionStatus;
  final bool probation;
  final List<Map<String, dynamic>> wishlist = [];
  final List<String> calls = [];
  final List<http.Request> requests = [];

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    calls.add('${request.method} $path');
    requests.add(request);
    if (path.endsWith('/wishlist-session')) {
      if (sessionFailures > 0) {
        sessionFailures--;
        return http.Response('{"message":"Busy"}', 503);
      }
      return http.Response('{"minLoad":3,"maxLoad":15}', 200);
    }
    if (path.contains('/check-permission/')) {
      return http.Response('"200 OK"', permissionStatus);
    }
    if (path.endsWith('/check-probation')) {
      return http.Response('{"isProbationStudent":$probation}', 200);
    }
    if (request.method == 'POST' && path.endsWith('-session')) {
      return http.Response('{}', 200);
    }
    if (path.contains('/adv/v1/student-courses') &&
        !path.endsWith('/confirm')) {
      return http.Response(request.method == 'GET' ? '[]' : '"200 OK"', 200);
    }
    if (path.endsWith('/offered-courses')) {
      return http.Response(jsonEncode(offered), 200);
    }
    if (path.endsWith('/status')) return http.Response('{"status":false}', 200);
    if (path.endsWith('/confirm')) return http.Response('{}', 200);
    if (request.method == 'POST' &&
        path.endsWith(ApiConfig.wishlistMutationPath)) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      wishlist.add(
        offered.firstWhere((c) => c['courseId'] == body['courseId']),
      );
      Timer(const Duration(milliseconds: 20), () {
        MercureService.instance.handleData(
          jsonEncode({'type': 'WISH_LIST_MODIFY_STATUS', 'data': 'ADDED'}),
        );
      });
      return http.Response('', 200);
    }
    if (request.method == 'GET' && path.contains('/adv/v1/wishlists/')) {
      return http.Response(jsonEncode(wishlist), 200);
    }
    return http.Response('{}', 404);
  }
}

Map<String, dynamic> _course(int id, String code, int credit) => {
  'courseId': id,
  'courseCode': code,
  'name': 'Sample Course $code',
  'courseCredit': credit,
};

Future<void> _until(bool Function() done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!done()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<HttpServer> _sseServer(
  Future<void> Function(HttpRequest) handler,
) async {
  final server = await HttpServer.bind('127.0.0.1', 0);
  server.listen((request) => unawaited(handler(request)));
  return server;
}

void main() {
  late Directory directory;
  late _FakeConnect connect;
  final alerts = <String>[];

  setUpAll(() {
    HttpOverrides.global = _LocalOnly();
    ApiClient.testOverride = ApiClient.testing(
      MockClient((request) => connect.handle(request)),
    );
    AdvisingBackground.alertSink = (title, body) async {
      alerts.add('$title: $body');
    };
  });

  tearDownAll(() {
    MercureService.instance.disconnect();
    ApiClient.testOverride = null;
    HttpOverrides.global = null;
  });

  setUp(() async {
    alerts.clear();
    directory = await Directory.systemTemp.createTemp('preconnect_helper_');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'synthetic_access',
    });
    await AppStorage.initialize(cacheDirectory: directory);
    WishlistAutoEngine.instance.queue.clear();
  });

  tearDown(() async {
    WishlistAutoEngine.instance.stop();
    await directory.delete(recursive: true);
  });

  group('wishlist helper against a fake Connect', () {
    test('adds a queued course, confirms, and tells the user', () async {
      connect = _FakeConnect(offered: [_course(11, 'AAA101', 3)]);
      final engine = WishlistAutoEngine.instance
        ..toggle('AAA101', 'Sample Course AAA101', 3);
      engine.start(portfolioId: '1000');
      await _until(() => !engine.isRunning);

      expect(engine.queue, isEmpty);
      expect(connect.wishlist.map((c) => c['courseCode']), ['AAA101']);
      expect(connect.calls.where((c) => c.endsWith('/confirm')), hasLength(1));
      expect(alerts, contains(startsWith('Wishlist Open: ')));
      expect(
        alerts,
        contains('Wishlist Updated: Added AAA101 to your wishlist.'),
      );
      expect(
        alerts.last,
        'Wishlist Helper Stopped: Wishlist confirmed with 1 course '
        '(3 credits)',
      );
    });

    test('keeps retrying when Connect fails and warns only once', () async {
      connect = _FakeConnect(
        offered: [_course(12, 'BBB201', 3)],
        sessionFailures: 2,
      );
      final engine = WishlistAutoEngine.instance
        ..toggle('BBB201', 'Sample Course BBB201', 3);
      engine.start(portfolioId: '1000');
      await _until(() => !engine.isRunning);

      expect(
        connect.calls.where((c) => c.endsWith('/wishlist-session')),
        hasLength(3),
      );
      expect(
        alerts.where((a) => a.startsWith('Wishlist Helper Retrying')),
        hasLength(1),
      );
      expect(connect.wishlist.map((c) => c['courseCode']), ['BBB201']);
    });

    test('reports a course Connect does not offer', () async {
      connect = _FakeConnect(offered: [_course(13, 'CCC301', 3)]);
      final engine = WishlistAutoEngine.instance
        ..toggle('ZZZ999', 'Missing Course', 3);
      engine.start(portfolioId: '1000');
      await _until(() => !engine.isRunning);

      expect(
        alerts,
        contains('Wishlist Course Failed: Could not add ZZZ999: Not offered'),
      );
      expect(
        alerts.last,
        'Wishlist Helper Stopped: Wishlist is empty; not confirmed',
      );
      expect(connect.calls.where((c) => c.endsWith('/confirm')), isEmpty);
    });

    test('a user stop sends no notification', () async {
      connect = _FakeConnect(sessionFailures: 1000);
      final engine = WishlistAutoEngine.instance
        ..toggle('AAA101', 'Sample Course AAA101', 3);
      engine.start(portfolioId: '1000');
      await _until(() => alerts.isNotEmpty);
      engine.stop();
      expect(alerts.where((a) => a.contains('Stopped')), isEmpty);
    });
  });

  group('advising helper against a fake Connect', () {
    test('retries the section load and warns once when it fails', () async {
      connect = _FakeConnect();
      int loads() =>
          connect.calls.where((c) => c.contains('/advising/sections')).length;
      final engine = AdvisingAutoEngine.instance
        ..syncTargets([
          TargetSectionItem(
            sectionId: 501,
            courseCode: 'AAA101',
            sectionName: '01',
          ),
        ]);
      engine.start(
        portfolioId: '1000',
        publicKey: 'synthetic',
        phase: AdvisingPhase.phaseOne,
      );
      await _until(() => loads() >= 3);
      engine.reset();

      expect(alerts, [
        'Advising Helper Retrying: Could not load sections. '
            'Retrying automatically.',
      ]);
      expect(engine.isRunning, isFalse);
    });
  });

  group('another advising window', () {
    test('stops only for a different key', () async {
      connect = _FakeConnect();
      final engine = AdvisingAutoEngine.instance
        ..syncTargets([
          TargetSectionItem(
            sectionId: 501,
            courseCode: 'AAA101',
            sectionName: '01',
          ),
        ]);
      engine.start(
        portfolioId: '1000',
        publicKey: '2000',
        phase: AdvisingPhase.phaseOne,
      );
      String event(Object key, Object portfolio) =>
          '{"type":"CROSS_SYSTEM_ADVISING","data":'
          '{"portfolioId":"$portfolio","publicKey":$key}}';
      MercureService.instance.handleData(event('"2000"', '1000'));
      MercureService.instance.handleData(event(2000, '1000'));
      MercureService.instance.handleData(event('"3000"', '9999'));
      await Future<void>.delayed(Duration.zero);
      expect(engine.isRunning, isTrue);

      MercureService.instance.handleData(event('"3000"', '1000'));
      await Future<void>.delayed(Duration.zero);
      expect(engine.isRunning, isFalse);
      engine.reset();
    });
  });

  group('advising session against a fake Connect', () {
    test(
      'starts the session first and sends its key without the ID token',
      () async {
        FlutterSecureStorage.setMockInitialValues({
          'access_token': 'synthetic_access',
          'id_token': 'synthetic_id',
        });
        connect = _FakeConnect();
        final service = AdvisingHelperService();
        const phase = AdvisingPhase.phaseOne;
        final key = await service.startSession('49538', phase: phase);
        expect(key, isNotNull);
        await service.fetchAdvisedSections(
          '49538',
          phase: phase,
          publicKey: key!,
        );
        await service.addSection(
          portfolioId: '49538',
          sectionId: 193211,
          publicKey: key,
          phase: phase,
        );
        await service.dropSection(
          portfolioId: '49538',
          sectionId: 193211,
          publicKey: key,
          phase: phase,
        );
        await service.confirmAdvising(
          portfolioId: '49538',
          publicKey: key,
          phase: phase,
        );

        final first = connect.requests[2];
        expect(first.method, 'POST');
        expect(
          first.url.path.endsWith('/advising/49538/phase-one-session'),
          isTrue,
        );
        expect(first.url.queryParameters['sessionKey'], key);
        expect(first.body, '');
        expect(first.headers['content-type'], startsWith('text/plain'));
        expect(
          int.parse(key) - 49538,
          closeTo(DateTime.now().millisecondsSinceEpoch, 5000),
        );
        expect(connect.requests, hasLength(7));
        expect(connect.requests.take(2).map((r) => r.url.path).toList(), [
          '/api/reg/v1/check-permission/4096/49538',
          '/api/adv/v1/advising/49538/check-probation',
        ]);
        for (final request in connect.requests.skip(3)) {
          expect(request.headers['x-advising-session'], key);
        }
        expect(
          connect.requests[3].headers.containsKey('content-type'),
          isFalse,
        );
        for (final request in connect.requests) {
          expect(request.headers['authorization'], 'Bearer synthetic_access');
          expect(request.headers['x-realm'], 'bracu');
          expect(request.headers['x-source'], '3');
          expect(request.headers.containsKey('x-id-token'), isFalse);
        }
      },
    );

    test(
      'a blocked student or a probation student gets Connect text',
      () async {
        connect = _FakeConnect(permissionStatus: 403);
        await expectLater(
          AdvisingHelperService().startSession(
            '49538',
            phase: AdvisingPhase.phaseOne,
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              startsWith('Your advising has been blocked.'),
            ),
          ),
        );
        expect(connect.requests, hasLength(1));
        connect = _FakeConnect(probation: true);
        await expectLater(
          AdvisingHelperService().startSession(
            '49538',
            phase: AdvisingPhase.phaseOne,
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              startsWith('You are currently on probation.'),
            ),
          ),
        );
        expect(connect.requests, hasLength(2));
      },
    );

    test('a failed session start gives no key', () async {
      connect = _FakeConnect();
      expect(
        await AdvisingHelperService().startSession(
          'not a number',
          phase: AdvisingPhase.phaseTwo,
        ),
        isNull,
      );
      expect(connect.requests, isEmpty);
    });
  });

  group('live connection watch', () {
    setUp(() => ActivityLogger.linkGrace = const Duration(milliseconds: 100));

    test('warns after a lasting drop and again when it is back', () async {
      final link = ValueNotifier<bool>(true);
      final probe = _Probe()..watchLinks([link]);
      link.value = false;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(alerts, [
        'Test Helper Lost Connection: Reconnecting automatically. '
            'Keep PreConnect open.',
      ]);
      link.value = true;
      expect(alerts.last, 'Test Helper Reconnected: Live updates are back.');
      expect(probe.activityLogs.first, endsWith('Live connection restored'));
      probe.unwatchLinks();
    });

    test('a short blip is not reported', () async {
      final link = ValueNotifier<bool>(true);
      final probe = _Probe()..watchLinks([link]);
      link.value = false;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      link.value = true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(alerts, isEmpty);
      probe.unwatchLinks();
    });
  });

  group('live stream client', () {
    test('marks the stream up, then down, then reconnects', () async {
      var opens = 0;
      final server = await _sseServer((request) async {
        opens++;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write('event: ping\ndata: $opens\n\n');
        await request.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await request.response.close();
      });
      final events = <String>[];
      final states = <bool>[];
      final client = SseClient(
        name: 'Test',
        request: () async => http.Request(
          'GET',
          Uri.parse('http://127.0.0.1:${server.port}/stream'),
        ),
        onEvent: (_, data) => events.add(data),
        minDelay: const Duration(milliseconds: 50),
      );
      client.connected.addListener(() => states.add(client.connected.value));
      client.start();
      await _until(() => events.length >= 2);
      client.stop();
      await server.close(force: true);

      expect(events.take(2), ['1', '2']);
      expect(states.take(3), [true, false, true]);
      expect(client.connected.value, isFalse);
    });

    test('stops on 401 unless a helper still needs it', () async {
      var opens = 0;
      final server = await _sseServer((request) async {
        opens++;
        request.response.statusCode = opens < 3 ? 401 : 200;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (opens >= 3) request.response.write('data: ok\n\n');
        await request.response.flush();
        await request.response.close();
      });
      Future<http.BaseRequest?> open() async =>
          http.Request('GET', Uri.parse('http://127.0.0.1:${server.port}/'));

      final plain = SseClient(
        name: 'Plain',
        request: open,
        onEvent: (_, _) {},
        minDelay: const Duration(milliseconds: 20),
      )..start();
      await _until(() => !plain.isRunning);
      expect(opens, 1);

      opens = 0;
      final events = <String>[];
      final held = SseClient(
        name: 'Held',
        request: open,
        onEvent: (_, data) => events.add(data),
        persist: () => true,
        minDelay: const Duration(milliseconds: 20),
      )..start();
      await _until(() => events.isNotEmpty);
      held.stop();
      await server.close(force: true);
      expect(opens, greaterThanOrEqualTo(3));
      expect(events.first, 'ok');
    });

    test('keeps trying when no request can be made while held', () async {
      var attempts = 0;
      final client = SseClient(
        name: 'Held',
        request: () async {
          attempts++;
          return null;
        },
        onEvent: (_, _) {},
        persist: () => true,
        minDelay: const Duration(milliseconds: 10),
      )..start();
      await _until(() => attempts >= 3);
      expect(client.isRunning, isTrue);
      client.stop();
    });
  });
}
