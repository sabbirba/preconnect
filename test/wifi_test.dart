import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/tools/network_assist.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/tools/wifi_http.dart';
import 'package:preconnect/tools/wifi_tile.dart';

void main() {
  group('isTrustedPortal', () {
    test('accepts campus hosts and private gateways', () {
      for (final url in [
        'https://wifi2.bracu.ac.bd:19008/portal',
        'http://bracu.ac.bd/',
        'http://172.16.0.1:8080/portal',
        'http://172.31.255.1/',
        'http://10.0.0.1/',
        'http://192.168.1.1/',
      ]) {
        expect(
          CaptiveWifiHttp.isTrustedPortal(Uri.parse(url)),
          isTrue,
          reason: url,
        );
      }
    });

    test('rejects everything else', () {
      for (final url in [
        'http://evil.example.com/portal',
        'https://bracu.ac.bd.evil.com/',
        'http://8.8.8.8/',
        'http://172.32.0.1/',
        'http://[::1]/',
        'ftp://10.0.0.1/',
      ]) {
        expect(
          CaptiveWifiHttp.isTrustedPortal(Uri.parse(url)),
          isFalse,
          reason: url,
        );
      }
      expect(CaptiveWifiHttp.isTrustedPortal(null), isFalse);
    });

    test('resolvePortalUri ignores untrusted portal urls', () {
      AndroidNetworkStatus status(String url) => AndroidNetworkStatus(
        connected: true,
        validated: false,
        captive: true,
        transport: 'wifi',
        androidApi: 0,
        ssid: null,
        captiveWifiUrl: url,
        gatewayAddress: null,
        canExtendSession: null,
        sessionExpiryTimeMillis: null,
      );
      expect(
        CaptiveWifiHttp.resolvePortalUri(status('https://evil.example.com/')),
        CaptiveWifiHttp.defaultProbeUri,
      );
      expect(
        CaptiveWifiHttp.resolvePortalUri(status('http://10.0.0.1/portal')),
        Uri.parse('http://10.0.0.1/portal'),
      );
    });

    test('credentials are never posted to an untrusted host', () async {
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      await expectLater(
        CaptiveWifiHttp.instance.postOnce(
          client: client,
          uri: Uri.parse('https://evil.example.com/portalauth/login'),
          body: 'userName=x&userPass=y',
          cookies: {},
        ),
        throwsA(isA<UntrustedPortalException>()),
      );
    });

    test('cancel stops a sign-in stuck on a silent gateway', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((_) {});
      final watch = Stopwatch()..start();
      final login = CaptiveWifiHttp.instance.loginViaCaptiveApi(
        studentId: 'id',
        password: 'pw',
        captiveWifiUrl: Uri.parse('http://127.0.0.1:${server.port}/portal'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      CaptiveWifiHttp.instance.cancel();
      expect(await login, isFalse);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    });

    test('auto-connect requires the campus SSID', () {
      expect(CaptiveLoginStore.isCampusSsid('Student-WiFi'), isTrue);
      expect(CaptiveLoginStore.isCampusSsid(' student-wifi '), isFalse);
      expect(CaptiveLoginStore.isCampusSsid(null), isFalse);
    });

    test('connect shows when Android hides the network name', () {
      expect(CaptiveLoginStore.mayBeCampusSsid(null), isTrue);
      expect(CaptiveLoginStore.mayBeCampusSsid('Student-WiFi'), isTrue);
      expect(CaptiveLoginStore.mayBeCampusSsid('Guest-WiFi'), isFalse);
      expect(CaptiveLoginStore.mayBeCampusSsid('BRACU-LAB'), isFalse);
    });

    test('auto sign-in without the network name needs a login page', () {
      expect(
        CaptiveLoginStore.mayAutoLogin('Student-WiFi', captive: false),
        isTrue,
      );
      expect(CaptiveLoginStore.mayAutoLogin(null, captive: true), isTrue);
      expect(CaptiveLoginStore.mayAutoLogin(null, captive: false), isFalse);
      expect(
        CaptiveLoginStore.mayAutoLogin('Guest-WiFi', captive: true),
        isFalse,
      );
    });

    test('only the studentwifi scheme is handled by the tile', () {
      expect(WifiTile.handles(Uri.parse('studentwifi://login')), isTrue);
      expect(WifiTile.handles(Uri.parse('todaywidget://refresh')), isFalse);
      expect(WifiTile.handles(null), isFalse);
    });
  });
}
