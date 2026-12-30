import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:chrome_extension/permissions.dart';
import 'package:chrome_extension/runtime.dart';
import 'package:chrome_extension/src/js/tabs.dart' as $js;
import 'package:preconnect/tools/extension_config.dart';
import 'package:preconnect/tools/extension_bridge.dart';
import 'package:preconnect/tools/pkce.dart';
import 'package:preconnect/tools/platform_stub.dart'
    show WebExtensionLoginState;
import 'package:preconnect/tools/runtime_web.dart';

class WebExtensionLoginFlow {
  WebExtensionLoginFlow() {
    if (!isChromeRuntimeAvailable()) return;
    _messageSub = chrome.runtime.onMessage.listen(_handleMessage);
  }

  final _events = StreamController<WebExtensionLoginState>.broadcast();
  StreamSubscription<OnMessageEvent>? _messageSub;

  Stream<WebExtensionLoginState> get events => _events.stream;

  void _handleMessage(OnMessageEvent event) {
    final resp = decodeExtensionMessage(event.message as JSAny?);
    if (resp == null) return;
    final type = '${resp['type'] ?? ''}';
    if (type == 'preconnect.loginStarted') {
      _events.add(const WebExtensionLoginState.started());
      _ack(event);
      return;
    }
    if (type == 'preconnect.loginComplete') {
      _events.add(const WebExtensionLoginState.complete());
      _ack(event);
      return;
    }
    if (type == 'preconnect.loginFailed') {
      _events.add(WebExtensionLoginState.failed('${resp['error'] ?? ''}'));
      _ack(event);
    }
  }

  void _ack(OnMessageEvent event) {
    acknowledgeExtensionMessage(event);
  }

  Future<void> start({String? idp}) async {
    if (Uri.base.scheme == 'moz-extension') {
      await _startFirefox(idp: idp);
      return;
    }
    try {
      if (Uri.base.scheme == 'safari-web-extension' &&
          !await _allowSafariSites()) {
        _events.add(
          const WebExtensionLoginState.failed('Safari: BRACU was not allowed.'),
        );
        return;
      }
      final message = <String, dynamic>{'type': 'preconnect.startLogin'};
      if (idp != null) message['idp'] = idp;
      await chrome.runtime.sendMessage(null, jsonEncode(message).toJS, null);
    } catch (_) {}
  }

  Future<bool> _allowSafariSites() async {
    final sites = Permissions(
      origins: const ['https://*.bracu.ac.bd/*', 'https://*.preconnect.app/*'],
    );
    final alreadyAllowed = chrome.permissions.contains(sites);
    if (!await chrome.permissions.request(sites)) return false;
    if (!await alreadyAllowed) {
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    return true;
  }

  Future<void> _startFirefox({String? idp}) async {
    try {
      final verifier = generatePkceVerifier();
      final challenge = codeChallengeS256(verifier);
      final authUrl = WebExtensionApiConfig.authUrlWithPkce(
        challenge,
        idp: idp,
      );

      final createProps =
          {'url': authUrl, 'active': true}.jsify() as $js.CreateProperties;
      final jsTab = await $js.chrome.tabs.create(createProps).toDart;
      final dartTab = jsTab.dartify() as Map;
      final tabId = dartTab['id'];
      int? resolvedTabId;
      if (tabId is num) {
        resolvedTabId = tabId.toInt();
      }

      if (resolvedTabId == null) {
        _events.add(
          const WebExtensionLoginState.failed(
            'Firefox: unable to open login tab.',
          ),
        );
        return;
      }

      _events.add(const WebExtensionLoginState.started());

      try {
        await chrome.runtime.sendMessage(
          null,
          jsonEncode({
            'type': 'preconnect.loginTabCreated',
            'tabId': resolvedTabId,
            'verifier': verifier,
          }).toJS,
          null,
        );
      } catch (_) {}
    } catch (e) {
      _events.add(WebExtensionLoginState.failed('Firefox login error: $e'));
    }
  }

  Future<void> logout() async {
    try {
      await chrome.runtime.sendMessage(
        null,
        jsonEncode(<String, dynamic>{'type': 'preconnect.startLogout'}).toJS,
        null,
      );
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _messageSub?.cancel();
    await _events.close();
  }
}
