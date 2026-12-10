import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/tools/wifi_http.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePortal {
  _FakePortal(this.server) {
    server.listen(_handle);
  }

  static const gateway = '10.10.0.1:8080';
  static const portalPath = '/portalpage/abc/pc/auth.html';
  final HttpServer server;
  final posts = <String, Map<String, String>>{};
  final hosts = <String>{};
  bool loggedIn = false;
  String password = 'secret';

  static Future<_FakePortal> start() async =>
      _FakePortal(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  Future<void> _handle(HttpRequest request) async {
    final host = request.headers.host ?? '';
    final port = request.headers.port;
    hosts.add('$host:$port');
    final path = request.uri.path;
    final response = request.response;
    if (path.endsWith('generate_204')) {
      if (loggedIn) {
        response.statusCode = 204;
      } else {
        response.statusCode = 302;
        response.headers.set(
          'location',
          'http://$gateway$portalPath?apmac=AA-BB-CC-DD-EE-FF'
              '&uaddress=10.20.1.5&umac=11:22:33:44:55:66&acip=10.10.0.2'
              '&ssid=U3R1ZGVudC1XaUZp',
        );
      }
    } else if (path == '/') {
      response.write('<a href="/portalpage/">portal</a>');
    } else if (path == portalPath) {
      response.headers.contentType = ContentType.html;
      response.write(
        '<html><input type="hidden" name="pushPageId" value="page-7"></html>',
      );
    } else if (request.method == 'POST' && path.startsWith('/portalauth/')) {
      final body = await utf8.decoder.bind(request).join();
      posts[path] = Uri.splitQueryString(body);
      response.headers.contentType = ContentType.json;
      if (path == '/portalauth/login') {
        final ok = posts[path]!['userPass'] == password;
        response.write(
          jsonEncode(
            ok
                ? {'success': true, 'token': 'tkn', 'psessionid': 'ps'}
                : {'success': false, 'errorcode': '10501'},
          ),
        );
      } else if (path == '/portalauth/syncPortalResult') {
        loggedIn = true;
        response.write(
          jsonEncode({
            'success': true,
            'data': {'validPeriod': '120', 'remainTime': '7200'},
          }),
        );
      } else if (path == '/portalauth/logout') {
        loggedIn = false;
        response.write(jsonEncode({'success': true}));
      }
    } else {
      response.statusCode = 404;
    }
    await response.close();
  }
}

class _ProxyOverrides extends HttpOverrides {
  _ProxyOverrides(this.port);

  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..findProxy = (_) => 'PROXY 127.0.0.1:$port';
  }
}

void main() {
  late _FakePortal portal;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    portal = await _FakePortal.start();
    HttpOverrides.global = _ProxyOverrides(portal.server.port);
  });

  tearDown(() async {
    HttpOverrides.global = null;
    await portal.server.close(force: true);
  });

  Future<bool> login(String password) =>
      CaptiveWifiHttp.instance.loginViaCaptiveApi(
        studentId: '20101234',
        password: password,
        captiveWifiUrl: CaptiveWifiHttp.defaultProbeUri,
      );

  test('signs in through the portal found by the probe', () async {
    expect(await CaptiveWifiHttp.detectCaptivePortal(), isNotNull);
    expect(await login('secret'), isTrue);
    expect(CaptiveWifiHttp.instance.wasAlreadyOnline, isFalse);
    final sent = portal.posts['/portalauth/login']!;
    expect(sent['userName'], '20101234');
    expect(sent['userPass'], 'secret');
    expect(sent['pushPageId'], 'page-7');
    expect(sent['uaddress'], '10.20.1.5');
    expect(sent['apmac'], 'aabbccddeeff');
    expect(sent['umac'], '112233445566');
    expect(portal.posts, contains('/portalauth/syncPortalResult'));
    expect(await CaptiveWifiHttp.checkInternetAccess(), isTrue);
    expect(await CaptiveLoginStore.instance.readRemainTime(), '7200');
    expect(
      await CaptiveLoginStore.instance.readLastPortalUrl(),
      contains(_FakePortal.portalPath),
    );
  });

  test('already signed in needs no password post', () async {
    portal.loggedIn = true;
    expect(await login('secret'), isTrue);
    expect(portal.posts, isEmpty);
    expect(CaptiveWifiHttp.instance.wasAlreadyOnline, isTrue);
  });

  test('wrong password fails with a message', () async {
    expect(await login('wrong'), isFalse);
    expect(CaptiveWifiHttp.instance.lastError, isNotEmpty);
    expect(portal.loggedIn, isFalse);
  });

  test('password only goes to the campus gateway', () async {
    await login('secret');
    final posted = portal.hosts.where((h) => !h.contains('generate'));
    expect(posted, contains(_FakePortal.gateway));
    expect(
      portal.posts.keys.every((path) => path.startsWith('/portalauth/')),
      isTrue,
    );
  });

  test('keeps the session alive while signed in', () async {
    expect(await login('secret'), isTrue);
    portal.posts.clear();
    expect(await CaptiveWifiHttp.checkIfOnCampusNetwork(), isTrue);
    expect(await CaptiveWifiHttp.instance.sendKeepAliveHeartbeat(), isTrue);
    expect(portal.posts, contains('/portalauth/syncPortalResult'));
  });

  test('signs out after signing in', () async {
    expect(await login('secret'), isTrue);
    final out = await CaptiveWifiHttp.instance.logoutViaCaptiveApi(
      captiveWifiUrl: CaptiveWifiHttp.defaultProbeUri,
    );
    expect(out, isTrue);
    expect(portal.loggedIn, isFalse);
    expect(
      await CaptiveLoginStore.instance.readRemainTime(),
      anyOf(isNull, ''),
    );
  });

  test('iPhone signs in on its own with the saved password', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await CaptiveLoginStore.instance.save(password: 'secret');
    await AppStorage.instance.setString(StorageKeys.studentId, '20101234');
    expect(await CaptiveWifiHttp.autoSignIn(), isTrue);
    expect(portal.loggedIn, isTrue);
    expect(await CaptiveWifiHttp.autoSignIn(), isFalse);
  });
}
