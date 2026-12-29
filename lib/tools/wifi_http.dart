import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/tools/network_assist.dart';
import 'package:preconnect/tools/token_storage.dart';

class CaptiveWifiHttpResult {
  const CaptiveWifiHttpResult({
    required this.statusCode,
    required this.uri,
    required this.body,
    required this.location,
  });

  final int statusCode;
  final Uri uri;
  final String body;
  final Uri? location;
}

class UntrustedPortalException implements Exception {
  const UntrustedPortalException(this.uri);

  final Uri uri;

  @override
  String toString() => 'Untrusted Wi-Fi portal: ${uri.host}';
}

class CaptiveWifiHttp {
  CaptiveWifiHttp._();

  static final CaptiveWifiHttp instance = CaptiveWifiHttp._();

  String? lastError;
  String lastResponseLog = '';
  String? lastRequestUrl;
  HttpClient? _activeClient;
  static const Duration _requestTimeout = Duration(seconds: 10);

  void cancel() => _activeClient?.close(force: true);

  static void step(String message) =>
      unawaited(AppLog.write('Wi-Fi: $message'));

  static String _where(Uri uri) => '${uri.host}${uri.path}';
  static final Uri defaultProbeUri = Uri.parse(
    'http://connectivitycheck.gstatic.com/generate_204',
  );
  static Uri campusPortalUri = Uri.parse('https://wifi2.bracu.ac.bd:19008/');

  static const String kPreConnectUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  static const Duration kRetryDelay = Duration(milliseconds: 1500);
  static const int kRetryAttempts = 3;

  static Future<T?> retryOperation<T>(
    Future<T?> Function() action, {
    int attempts = kRetryAttempts,
    Duration delay = kRetryDelay,
    bool Function(T? result)? isSuccess,
  }) async {
    T? result;
    for (var i = 0; i < attempts; i++) {
      if (i > 0) {
        await Future<void>.delayed(delay);
      }
      try {
        result = await action();
        if (isSuccess != null ? isSuccess(result) : result != null) {
          return result;
        }
      } catch (_) {
        if (i == attempts - 1) rethrow;
      }
    }
    return result;
  }

  static const Duration _connectionTimeout = Duration(seconds: 10);
  final Map<String, Cookie> sessionCookies = {};
  bool isLastFatal = false;
  bool wasAlreadyOnline = false;

  static bool isTrustedPortal(Uri? uri) {
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    final host = uri.host.toLowerCase();
    if (host == 'bracu.ac.bd' || host.endsWith('.bracu.ac.bd')) return true;
    final address = InternetAddress.tryParse(host);
    if (address == null || address.type != InternetAddressType.IPv4) {
      return false;
    }
    final bytes = address.rawAddress;
    return bytes[0] == 10 ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
        (bytes[0] == 192 && bytes[1] == 168);
  }

  static Uri resolvePortalUri(AndroidNetworkStatus? status) {
    final parsedUrl = Uri.tryParse((status?.captiveWifiUrl ?? '').trim());
    return isTrustedPortal(parsedUrl) ? parsedUrl! : defaultProbeUri;
  }

  static final List<Uri> kProbeUrls = [
    defaultProbeUri,
    Uri.parse('http://www.google.com/generate_204'),
    Uri.parse('http://gstatic.com/generate_204'),
  ];

  static const Duration _probeTimeout = Duration(seconds: 4);
  static int _wifiBindings = 0;
  static Future<bool> _wifiBound = Future<bool>.value(false);

  static Future<bool> acquireWifiBinding() {
    if (!AndroidNetworkAssist.isSupported) return Future<bool>.value(false);
    if (_wifiBindings++ == 0) {
      _wifiBound = AndroidNetworkAssist.bindToWifiNetwork();
    }
    return _wifiBound;
  }

  static Future<void> releaseWifiBinding() async {
    if (!AndroidNetworkAssist.isSupported || _wifiBindings == 0) return;
    if (--_wifiBindings == 0) {
      _wifiBound = Future<bool>.value(false);
      await AndroidNetworkAssist.unbindFromWifiNetwork();
    }
  }

  static Future<T> _onWifiNetwork<T>(Future<T> Function() body) async {
    await acquireWifiBinding();
    try {
      return await body();
    } finally {
      await releaseWifiBinding();
    }
  }

  static Future<T?> _firstNonNull<T extends Object>(
    Iterable<Future<T?>> futures,
  ) {
    final pending = futures.toList();
    if (pending.isEmpty) return Future<T?>.value();
    final completer = Completer<T?>();
    var remaining = pending.length;
    for (final future in pending) {
      future.then(
        (value) {
          remaining--;
          if (completer.isCompleted) return;
          if (value != null || remaining == 0) completer.complete(value);
        },
        onError: (Object _) {
          remaining--;
          if (!completer.isCompleted && remaining == 0) {
            completer.complete(null);
          }
        },
      );
    }
    return completer.future;
  }

  static Uri? _resolveRedirectTarget(Uri probeUri, String? target) {
    final trimmed = target?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    return parsed.isAbsolute ? parsed : probeUri.resolve(trimmed);
  }

  static Uri? _portalFromProbeBody(Uri probeUri, String body) {
    final metaMatch = RegExp(
      r'''<meta\b([^>]*http-equiv\s*=\s*["']refresh["'][^>]*)>''',
      caseSensitive: false,
    ).firstMatch(body);
    if (metaMatch != null) {
      final contentMatch = RegExp(
        r'''content\s*=\s*["']\s*(?:\d+\s*;\s*)?url\s*=\s*([^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(metaMatch.group(1) ?? '');
      final resolved = _resolveRedirectTarget(probeUri, contentMatch?.group(1));
      if (resolved != null) return resolved;
    }

    final scriptPatterns = <RegExp>[
      RegExp(
        r'''(?:window\.)?location(?:\.href|\.replace)?\s*=\s*["']([^"']+)["']''',
        caseSensitive: false,
      ),
      RegExp(
        r'''(?:window\.)?location\.assign\s*\(\s*["']([^"']+)["']\s*\)''',
        caseSensitive: false,
      ),
    ];
    for (final pattern in scriptPatterns) {
      final resolved = _resolveRedirectTarget(
        probeUri,
        pattern.firstMatch(body)?.group(1),
      );
      if (resolved != null) return resolved;
    }

    if (body.contains('/portalpage/') ||
        body.contains('portalauth') ||
        body.contains('wlanuserip')) {
      return Uri.parse('http://${probeUri.host}/portalpage/index.html');
    }
    return null;
  }

  static Future<Uri?> _probeForPortal(HttpClient client, Uri probeUri) async {
    try {
      final request = await client.getUrl(probeUri);
      request.followRedirects = false;
      final response = await request.close().timeout(_probeTimeout);
      final status = response.statusCode;
      if (status >= 300 && status < 400) {
        final resolved = _resolveRedirectTarget(
          probeUri,
          response.headers.value(HttpHeaders.locationHeader),
        );
        if (resolved != null) return resolved;
      }
      final body = await response.transform(utf8.decoder).join();
      return status == 200 ? _portalFromProbeBody(probeUri, body) : null;
    } catch (_) {
      return null;
    }
  }

  static bool _isLoginPage(CaptiveWifiHttpResult page) =>
      page.statusCode == 200 &&
      !page.uri.path.contains('authSuccess') &&
      !page.body.contains('authSuccess') &&
      (page.uri.path.contains('/portalpage/') ||
          page.body.contains('portalauth') ||
          page.body.contains('portalpage') ||
          page.body.contains('wlanuserip'));

  static Future<Uri?> _campusLoginPage(HttpClient client) async {
    if (await checkInternetAccess()) return null;
    final saved = await CaptiveLoginStore.instance.readLastPortalUrl();
    for (final uri in <Uri?>[
      if (saved != null) Uri.tryParse(saved),
      campusPortalUri,
    ]) {
      if (uri == null) continue;
      try {
        final page = await instance
            .getWithRedirects(client: client, uri: uri, cookies: {})
            .timeout(_requestTimeout);
        if (_isLoginPage(page)) return page.uri;
      } catch (_) {}
    }
    return null;
  }

  static Future<Uri?> detectCaptivePortal() {
    return _onWifiNetwork(() async {
      final client = newClient(connectionTimeout: _probeTimeout);
      try {
        return await _firstNonNull(
              kProbeUrls.map((probeUri) => _probeForPortal(client, probeUri)),
            ) ??
            await _campusLoginPage(client);
      } finally {
        client.close(force: true);
      }
    });
  }

  static Future<bool> checkIfOnCampusNetwork() {
    return _onWifiNetwork(() async {
      try {
        final savedUrlStr = await CaptiveLoginStore.instance
            .readLastPortalUrl();
        if (savedUrlStr == null || savedUrlStr.isEmpty) {
          return await detectCaptivePortal() != null;
        }

        final savedUri = Uri.tryParse(savedUrlStr);
        if (savedUri == null) return false;

        final client = newClient(connectionTimeout: const Duration(seconds: 3));
        try {
          final request = await client.getUrl(
            Uri.parse('http://${savedUri.host}/'),
          );
          final response = await request.close().timeout(
            const Duration(seconds: 3),
          );
          final body = await response.transform(utf8.decoder).join();
          return body.contains('portalauth') ||
              body.contains('portalpage') ||
              body.contains(savedUri.host) ||
              response.headers.value('location')?.contains('portal') == true;
        } finally {
          client.close(force: true);
        }
      } catch (_) {
        return false;
      }
    });
  }

  static Future<(bool, Uri?)> detectCampusAndPortal() {
    return (checkIfOnCampusNetwork(), detectCaptivePortal()).all;
  }

  static final _inputTag = RegExp(r'''<input\b[^>]*>''', caseSensitive: false);
  static final _nameAttr = RegExp(
    r'''\bname\s*=\s*(?:["']([^"']*)["']|([^\s>]+))''',
    caseSensitive: false,
  );
  static final _valueAttr = RegExp(
    r'''\bvalue\s*=\s*(?:["']([^"']*)["']|([^\s>]+))''',
    caseSensitive: false,
  );
  static final _jsVar = RegExp(
    r'''\b(?:var|let|const|window\.)\s*([a-zA-Z0-9_]+)\s*=\s*["']([^"']*)["']''',
    caseSensitive: false,
  );
  static final _jsObj = RegExp(
    r'''["']?([a-zA-Z0-9_]+)["']?\s*:\s*["']([^"']*)["']''',
  );

  static Map<String, String> parseFormInputs(String html) {
    final inputs = <String, String>{};
    for (final match in _inputTag.allMatches(html)) {
      final attrs = match.group(0)!;
      final nameMatch = _nameAttr.firstMatch(attrs);
      final name = (nameMatch?.group(1) ?? nameMatch?.group(2) ?? '').trim();
      if (name.isEmpty) continue;
      final valueMatch = _valueAttr.firstMatch(attrs);
      inputs[name] = (valueMatch?.group(1) ?? valueMatch?.group(2) ?? '')
          .trim();
    }
    for (final match in [
      ..._jsVar.allMatches(html),
      ..._jsObj.allMatches(html),
    ]) {
      final key = match.group(1)!.trim();
      if (key.isNotEmpty) inputs.putIfAbsent(key, () => match.group(2)!.trim());
    }
    return inputs;
  }

  static HttpClient newClient({
    Duration connectionTimeout = _connectionTimeout,
  }) {
    final client = HttpClient()
      ..userAgent = kPreConnectUserAgent
      ..connectionTimeout = connectionTimeout
      ..badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;
    if (IosNetworkAssist.isSupported) {
      client.connectionFactory = IosNetworkAssist.connect;
    }
    return client;
  }

  static Future<bool> checkInternetAccess({Uri? probeUri}) async {
    final client = newClient(connectionTimeout: _probeTimeout);
    try {
      final request = await client.getUrl(probeUri ?? defaultProbeUri);
      request.followRedirects = false;
      final response = await request.close().timeout(_probeTimeout);
      return response.statusCode == 204;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> isValidatedViaProbe({
    required HttpClient client,
    required Map<String, Cookie> cookies,
    Uri? probeUri,
  }) async {
    final target = probeUri ?? defaultProbeUri;
    for (var i = 0; i < 4; i++) {
      if (i > 0) {
        await Future<void>.delayed(Duration(milliseconds: 500 * i));
      }
      try {
        final result = await getWithRedirects(
          client: client,
          uri: target,
          cookies: cookies,
        );
        if (result.statusCode == 204) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  Future<CaptiveWifiHttpResult> getWithRedirects({
    required HttpClient client,
    required Uri uri,
    required Map<String, Cookie> cookies,
  }) async {
    var current = uri;
    for (var i = 0; i < 8; i++) {
      final request = await client.getUrl(current);
      request.followRedirects = false;
      if (cookies.isNotEmpty && isTrustedPortal(current)) {
        request.headers.set('Cookie', _cookieHeader(cookies));
      }
      final response = await request.close().timeout(_requestTimeout);
      _captureCookies(response, cookies);

      final status = response.statusCode;
      final location = response.headers.value('location');
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_requestTimeout);

      if (status >= 300 && status < 400 && location != null) {
        current = current.resolve(location);
        continue;
      }

      if (status == 200) {
        final metaReg = RegExp(
          r'''<meta\b([^>]*http-equiv\s*=\s*["']refresh["'][^>]*)>''',
          caseSensitive: false,
        );
        final metaMatch = metaReg.firstMatch(body);
        if (metaMatch != null) {
          final attrs = metaMatch.group(1) ?? '';
          final contentReg = RegExp(
            r'''content\s*=\s*["']\s*(?:\d+\s*;\s*)?url\s*=\s*([^"']+)["']''',
            caseSensitive: false,
          );
          final contentMatch = contentReg.firstMatch(attrs);
          if (contentMatch != null) {
            final targetUrl = contentMatch.group(1)?.trim();
            if (targetUrl != null && targetUrl.isNotEmpty) {
              current = Uri.parse(targetUrl).isAbsolute
                  ? Uri.parse(targetUrl)
                  : current.resolve(targetUrl);
              continue;
            }
          }
        }

        final jsReg = RegExp(
          r'''(?:window\.)?location(?:\.href|\.replace)?\s*=\s*["']([^"']+)["']''',
          caseSensitive: false,
        );
        final jsMatch = jsReg.firstMatch(body);
        if (jsMatch != null) {
          final targetUrl = jsMatch.group(1)?.trim();
          if (targetUrl != null && targetUrl.isNotEmpty) {
            current = Uri.parse(targetUrl).isAbsolute
                ? Uri.parse(targetUrl)
                : current.resolve(targetUrl);
            continue;
          }
        }

        final jsAssignReg = RegExp(
          r'''(?:window\.)?location\.assign\s*\(\s*["']([^"']+)["']\s*\)''',
          caseSensitive: false,
        );
        final jsAssignMatch = jsAssignReg.firstMatch(body);
        if (jsAssignMatch != null) {
          final targetUrl = jsAssignMatch.group(1)?.trim();
          if (targetUrl != null && targetUrl.isNotEmpty) {
            current = Uri.parse(targetUrl).isAbsolute
                ? Uri.parse(targetUrl)
                : current.resolve(targetUrl);
            continue;
          }
        }
      }

      return CaptiveWifiHttpResult(
        statusCode: status,
        uri: current,
        body: body,
        location: location == null ? null : Uri.parse(location),
      );
    }
    return CaptiveWifiHttpResult(
      statusCode: 0,
      uri: current,
      body: '',
      location: null,
    );
  }

  Future<CaptiveWifiHttpResult> postOnce({
    required HttpClient client,
    required Uri uri,
    required String body,
    required Map<String, Cookie> cookies,
    Uri? referer,
  }) async {
    if (!isTrustedPortal(uri)) throw UntrustedPortalException(uri);
    final request = await client.postUrl(uri);
    request.followRedirects = false;
    request.headers.set('User-Agent', kPreConnectUserAgent);
    request.headers.set(
      'Accept',
      'application/json, text/javascript, */*; q=0.01',
    );
    request.headers.set('Accept-Language', 'en-US,en;q=0.9');
    request.headers.set(
      'Content-Type',
      'application/x-www-form-urlencoded; charset=UTF-8',
    );
    request.headers.set('X-Requested-With', 'XMLHttpRequest');

    if (referer != null) {
      request.headers.set('Referer', referer.toString());
      request.headers.set('Origin', referer.origin);
    }

    final xsrfToken = cookies.values
        .where((cookie) => cookie.name.toUpperCase() == 'XSRF-TOKEN')
        .firstOrNull
        ?.value;
    request.headers.set('X-XSRF-TOKEN', xsrfToken ?? 'null');
    cookies.putIfAbsent('countdown', () => Cookie('countdown', '0'));
    request.headers.set('Cookie', _cookieHeader(cookies));
    request.write(body);
    final response = await request.close().timeout(_requestTimeout);
    _captureCookies(response, cookies);
    final location = response.headers.value('location');
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(_requestTimeout);

    return CaptiveWifiHttpResult(
      statusCode: response.statusCode,
      uri: uri,
      body: text,
      location: location == null ? null : Uri.parse(location),
    );
  }

  void _captureCookies(HttpClientResponse response, Map<String, Cookie> jar) {
    for (final cookie in response.cookies) {
      jar[cookie.name] = cookie;
    }
  }

  String _cookieHeader(Map<String, Cookie> cookies) =>
      cookies.values.map((c) => '${c.name}=${c.value}').join('; ');

  static const _paramAliases = {
    'acip': ['wlanacip', 'ac-ip', 'ac_ip'],
    'apmac': ['wlanapmac', 'ap-mac', 'ap_mac'],
    'uaddress': ['wlanuserip', 'user-ip', 'user_ip'],
    'umac': ['wlanusermac', 'user-mac', 'user_mac'],
    'accessMac': ['wlanacmac', 'ac-mac', 'ac_mac'],
  };

  static String _mac(String value) =>
      value.replaceAll(':', '').replaceAll('-', '').toLowerCase();

  static String _firstNonEmpty(Iterable<String?> values) =>
      values.firstWhere((v) => v != null && v.isNotEmpty, orElse: () => '') ??
      '';

  void _rememberPortal(Uri uri) {
    if (uri.path.contains('/portalpage/')) {
      unawaited(CaptiveLoginStore.instance.saveLastPortalUrl(uri.toString()));
    }
  }

  Future<bool> loginViaCaptiveApi({
    required String studentId,
    required String password,
    required Uri captiveWifiUrl,
  }) async {
    lastError = null;
    isLastFatal = false;
    wasAlreadyOnline = false;
    lastResponseLog = '';
    if (IosNetworkAssist.isSupported &&
        await IosNetworkAssist.wifiAddress() == null) {
      lastError = 'Join ${CaptiveLoginStore.defaultCampusSsid} first.';
      isLastFatal = true;
      step('stopped: not on Wi-Fi');
      return false;
    }
    await acquireWifiBinding();
    final client = newClient();
    _activeClient = client;
    final cookies = sessionCookies;
    cookies.clear();
    final store = CaptiveLoginStore.instance;

    Future<bool> probe() =>
        isValidatedViaProbe(client: client, cookies: cookies);

    try {
      final detected = captiveWifiUrl == defaultProbeUri
          ? await detectCaptivePortal()
          : captiveWifiUrl;
      if (detected == null && await checkInternetAccess()) {
        step('already online');
        return wasAlreadyOnline = true;
      }
      var targetUrl = detected ?? await _savedPortalUrlOr(captiveWifiUrl);
      if (targetUrl == defaultProbeUri && IosNetworkAssist.isSupported) {
        targetUrl = campusPortalUri;
      }
      step(
        '${detected == null ? 'no login page detected, trying' : 'login page'} ${_where(targetUrl)}',
      );
      final first = await getWithRedirects(
        client: client,
        uri: targetUrl,
        cookies: cookies,
      );
      step('login page HTTP ${first.statusCode} at ${_where(first.uri)}');

      var loginUri = first.uri;
      var loginPageBody = first.body;

      if (first.statusCode == 204 ||
          loginUri.path.contains('authSuccess') ||
          loginPageBody.contains('authSuccess.html')) {
        if (await probe() || loginUri.path.contains('authSuccess')) {
          return true;
        }
      }
      _rememberPortal(loginUri);
      try {
        final dynamic decoded = jsonDecode(first.body);
        if (decoded is Map) {
          final userPortalUrl =
              decoded['user-portal-url'] ?? decoded['userPortalUrl'];
          if (userPortalUrl is String && userPortalUrl.isNotEmpty) {
            loginUri = Uri.parse(userPortalUrl);
            _rememberPortal(loginUri);
            final second = await getWithRedirects(
              client: client,
              uri: loginUri,
              cookies: cookies,
            );
            loginUri = second.uri;
            loginPageBody = second.body;
            _rememberPortal(loginUri);
          }
        }
      } catch (_) {}

      final apiLoginUri = loginUri.replace(
        path: '/portalauth/login',
        queryParameters: {},
      );

      final status = await AndroidNetworkAssist.getNetworkStatus();
      final params = loginUri.queryParameters;
      final formInputs = parseFormInputs(loginPageBody);

      String param(String key, [List<String?> fallbacks = const []]) =>
          _firstNonEmpty([
            for (final k in [key, ...?_paramAliases[key]]) params[k],
            ...fallbacks,
          ]);

      final payload = <String, String>{
        'pushPageId': param('pushPageId', [formInputs['pushPageId']]),
        'userPass': password,
        'esn': param('esn'),
        'apmac': _mac(param('apmac', [status?.apMac])),
        'armac': param('armac'),
        'authType': param('authType', ['1']),
        'ssid': param('ssid', [
          formInputs['ssid'],
          base64.encode(utf8.encode(CaptiveLoginStore.defaultCampusSsid)),
        ]),
        'uaddress': param('uaddress', [
          status?.ipAddress,
          formInputs['uaddress'],
        ]),
        'umac': _mac(
          param('umac', [_mac(status?.clientMac ?? ''), formInputs['umac']]),
        ),
        'accessMac': param('accessMac'),
        'businessType': param('businessType'),
        'acip': param('acip', [status?.gatewayAddress]),
        'agreed': param('agreed', ['1']),
        'registerCode': param('registerCode'),
        'questions': param('questions'),
        'dynamicValidCode': param('dynamicValidCode'),
        'dynamicRSAToken': param('dynamicRSAToken'),
        'validCode': param('validCode'),
        'userName': studentId,
      };

      lastRequestUrl = _buildDisplayUrl(apiLoginUri, payload);

      final response = await postOnce(
        client: client,
        uri: apiLoginUri,
        body: Uri(queryParameters: payload).query,
        cookies: cookies,
        referer: loginUri,
      );

      step('sign-in HTTP ${response.statusCode}');
      lastResponseLog =
          '--- LOGIN RESPONSE ---\n'
          'Status: ${response.statusCode}\n'
          'Body: ${response.body}\n';

      if (response.statusCode >= 400) {
        lastError = 'POST login failed with HTTP status ${response.statusCode}';
        return false;
      }

      String? successUrl;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          if (decoded['success'] == false) {
            return await _isLoggedInAfterPortalError(decoded, client, cookies);
          }
          for (final (key, cookie, save) in [
            ('token', 'XSRF-TOKEN', store.saveSessionToken),
            ('psessionid', 'PSESSIONID', store.savePSessionId),
          ]) {
            final value = decoded[key]?.toString();
            if (value != null && value.isNotEmpty) {
              cookies[cookie] = Cookie(cookie, value);
              unawaited(save(value));
            }
          }
          successUrl = (decoded['successUrl'] ?? decoded['successurl'])
              ?.toString();
          unawaited(
            store.saveSuccessUrl(
              successUrl != null && successUrl.isNotEmpty
                  ? successUrl
                  : loginUri
                        .replace(
                          path: loginUri.path.replaceAll(
                            '/auth.html',
                            '/authSuccess.html',
                          ),
                          queryParameters: {
                            ...loginUri.queryParameters,
                            'chanFir': 'n',
                            'userInfo': studentId,
                            'remainTime': '',
                            'remainFlow': '',
                            'validPeriod': '',
                            'isEscape': '',
                          },
                        )
                        .toString(),
            ),
          );
        }
      } catch (_) {}

      String? syncError;
      try {
        cookies.putIfAbsent('countdown', () => Cookie('countdown', '0'));
        final syncResponse = await postOnce(
          client: client,
          uri: loginUri.replace(
            path: '/portalauth/syncPortalResult',
            queryParameters: {},
          ),
          body: 'successUrl=${Uri.encodeComponent(successUrl ?? 'null')}',
          cookies: cookies,
          referer: loginUri,
        );

        step('session sync HTTP ${syncResponse.statusCode}');
        lastResponseLog +=
            '\n--- SYNC RESPONSE ---\n'
            'Status: ${syncResponse.statusCode}\n'
            'Body: ${syncResponse.body}\n';

        if (syncResponse.statusCode == 200) {
          final syncDecoded = jsonDecode(syncResponse.body);
          if (syncDecoded is Map) {
            if (syncDecoded['success'] == false) {
              return await _isLoggedInAfterPortalError(
                syncDecoded,
                client,
                cookies,
              );
            }
            _saveSyncData(syncDecoded['data']);
          }
        } else {
          syncError =
              'POST syncPortalResult failed with HTTP status ${syncResponse.statusCode}';
        }
      } catch (_) {
        syncError = 'Network error during session sync.';
      }
      if (syncError != null) {
        if (await probe()) return true;
        lastError = syncError;
        return false;
      }

      final redirectTarget =
          response.location ??
          (successUrl != null ? Uri.tryParse(successUrl) : null);
      if (redirectTarget != null) {
        final redirected = redirectTarget.isAbsolute
            ? redirectTarget
            : apiLoginUri.resolveUri(redirectTarget);
        final result = await getWithRedirects(
          client: client,
          uri: redirected,
          cookies: cookies,
        );
        if (result.uri != redirected) {
          unawaited(store.saveSuccessUrl(result.uri.toString()));
        }
      }

      if (await probe() || response.statusCode == 200) {
        unawaited(store.saveLastLoginAt(DateTime.now().millisecondsSinceEpoch));
        if (AndroidNetworkAssist.isSupported) {
          unawaited(AndroidNetworkAssist.reportCaptivePortalDismissed());
        }
        return true;
      }
      lastError =
          'Gateway authentication POST completed but probe to generate_204 failed (still captive)';
      return false;
    } on UntrustedPortalException catch (e) {
      lastError = e.toString();
      isLastFatal = true;
      step('stopped: $e');
      return false;
    } catch (e) {
      lastError =
          'Connection error. Make sure you are on ${CaptiveLoginStore.defaultCampusSsid}.';
      step('error ${e.runtimeType}: $e');
      return false;
    } finally {
      if (identical(_activeClient, client)) _activeClient = null;
      client.close(force: true);
      await releaseWifiBinding();
    }
  }

  static bool _autoSigningIn = false;
  static DateTime? _autoSignInAt;

  static Future<bool> autoSignIn() async {
    if (!IosNetworkAssist.isSupported || _autoSigningIn) return false;
    final now = DateTime.now();
    if (_autoSignInAt != null &&
        now.difference(_autoSignInAt!) < const Duration(minutes: 1)) {
      return false;
    }
    final password = (await CaptiveLoginStore.instance.read())?.password ?? '';
    final studentId = await HomeCardPreferences.loginStudentId();
    if (password.isEmpty || studentId.isEmpty) return false;
    _autoSigningIn = true;
    _autoSignInAt = now;
    try {
      final portal = await detectCaptivePortal();
      if (portal == null && await checkIfOnCampusNetwork()) {
        await instance.sendKeepAliveHeartbeat();
      }
      if (!isTrustedPortal(portal)) return false;
      return await instance
          .loginViaCaptiveApi(
            studentId: studentId,
            password: password,
            captiveWifiUrl: portal!,
          )
          .timeout(const Duration(seconds: 45), onTimeout: () => false);
    } catch (_) {
      return false;
    } finally {
      _autoSigningIn = false;
    }
  }

  Future<Uri> _savedPortalUrlOr(Uri url) async {
    if (url != defaultProbeUri) return url;
    final saved = await CaptiveLoginStore.instance.readLastPortalUrl();
    if (saved == null || saved.isEmpty) return url;
    return Uri.tryParse(saved) ?? url;
  }

  Future<Uri> _sessionTargetUrl(Uri fallback) async {
    final savedSuccessUrl = await CaptiveLoginStore.instance.readSuccessUrl();
    return _savedPortalUrlOr(
      savedSuccessUrl != null && savedSuccessUrl.isNotEmpty
          ? Uri.parse(savedSuccessUrl)
          : fallback,
    );
  }

  Future<void> _restoreSessionCookies(Map<String, Cookie> cookies) async {
    final savedToken = await CaptiveLoginStore.instance.readSessionToken();
    if (savedToken != null && savedToken.isNotEmpty) {
      cookies['XSRF-TOKEN'] = Cookie('XSRF-TOKEN', savedToken);
    }
    final savedPSessionId = await CaptiveLoginStore.instance.readPSessionId();
    if (savedPSessionId != null && savedPSessionId.isNotEmpty) {
      cookies['PSESSIONID'] = Cookie('PSESSIONID', savedPSessionId);
    }
    cookies.putIfAbsent('countdown', () => Cookie('countdown', '0'));
  }

  void _saveSyncData(Object? data) {
    if (data is! Map) return;
    final validPeriod = data['validPeriod']?.toString();
    if (validPeriod != null) {
      unawaited(CaptiveLoginStore.instance.saveValidPeriod(validPeriod));
    }
    final remainTime = data['remainTime']?.toString();
    if (remainTime != null) {
      unawaited(CaptiveLoginStore.instance.saveRemainTime(remainTime));
    }
  }

  Future<bool> _isLoggedInAfterPortalError(
    Map<dynamic, dynamic> decoded,
    HttpClient client,
    Map<String, Cookie> cookies,
  ) async {
    final errorCode = decoded['errorcode']?.toString() ?? '';
    if (errorCode == '10105') return true;
    if (await isValidatedViaProbe(client: client, cookies: cookies)) {
      return true;
    }
    isLastFatal = isFatalErrorCode(errorCode);
    lastError = _mapPortalErrorCode(errorCode);
    return false;
  }

  Future<bool> sendKeepAliveHeartbeat({Uri? captiveWifiUrl}) async {
    try {
      final savedToken = await CaptiveLoginStore.instance.readSessionToken();
      if (savedToken == null || savedToken.isEmpty) return false;
      final client = newClient();
      final cookies = sessionCookies;
      await _restoreSessionCookies(cookies);
      final targetUrl = await _sessionTargetUrl(
        captiveWifiUrl ?? defaultProbeUri,
      );
      final apiSyncUri = targetUrl.replace(
        path: '/portalauth/syncPortalResult',
        queryParameters: {},
      );
      final syncResponse = await postOnce(
        client: client,
        uri: apiSyncUri,
        body: 'successUrl=null',
        cookies: cookies,
        referer: targetUrl,
      );
      client.close(force: true);
      if (syncResponse.statusCode == 200) {
        final syncDecoded = jsonDecode(syncResponse.body);
        if (syncDecoded is Map && syncDecoded['success'] == true) {
          _saveSyncData(syncDecoded['data']);
          return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> logoutViaCaptiveApi({required Uri captiveWifiUrl}) async {
    lastError = null;
    lastResponseLog = '';
    await acquireWifiBinding();
    final client = newClient();
    final cookies = sessionCookies;

    await _restoreSessionCookies(cookies);
    var targetUrl = await _sessionTargetUrl(captiveWifiUrl);
    if (targetUrl == defaultProbeUri) {
      final status = AndroidNetworkAssist.isSupported
          ? await AndroidNetworkAssist.getNetworkStatus()
          : null;
      final host = status?.gatewayAddress ?? 'wifi2.bracu.ac.bd';
      final port = host.contains('bracu.ac.bd') ? 19008 : 8080;
      final scheme = port == 19008 ? 'https' : 'http';
      targetUrl = Uri(
        scheme: scheme,
        host: host,
        port: port,
        path: '/portalauth/logout',
      );
    }

    try {
      final loginUri = targetUrl;
      final apiLogoutUri = loginUri.replace(
        path: '/portalauth/logout',
        queryParameters: {},
      );

      final response = await postOnce(
        client: client,
        uri: apiLogoutUri,
        body: '',
        cookies: cookies,
        referer: loginUri,
      );

      lastResponseLog =
          '--- LOGOUT RESPONSE ---\n'
          'Status: ${response.statusCode}\n'
          'Body: ${response.body}\n';

      if (response.statusCode >= 400) {
        lastError =
            'POST logout failed with HTTP status ${response.statusCode}';

        return false;
      }

      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['success'] == false) {
          final errorCode = decoded['errorcode']?.toString() ?? '';
          lastError = _mapPortalErrorCode(errorCode);

          return false;
        }
      } catch (_) {}

      sessionCookies.clear();
      await CaptiveLoginStore.instance.saveSuccessUrl('');
      await CaptiveLoginStore.instance.saveSessionToken('');
      await CaptiveLoginStore.instance.savePSessionId('');
      await CaptiveLoginStore.instance.saveValidPeriod('');
      await CaptiveLoginStore.instance.saveRemainTime('');
      await CaptiveLoginStore.instance.saveLastLoginAt(0);

      return true;
    } catch (e) {
      lastError =
          'Connection error. Make sure you are on ${CaptiveLoginStore.defaultCampusSsid}.';

      return false;
    } finally {
      client.close(force: true);
      await releaseWifiBinding();
    }
  }

  String _buildDisplayUrl(Uri baseUri, Map<String, String> payload) {
    final masked = Map<String, String>.from(payload);
    if (masked.containsKey('userPass')) {
      masked['userPass'] = '••••••••';
    }
    final query = Uri(queryParameters: masked).query;
    return '$baseUri?$query';
  }

  String _mapPortalErrorCode(String errorCode) => switch (errorCode) {
    '0' => 'Success',
    '1006' => 'Deregistration failed because the session has timed out.',
    '1009' => 'Access error.',
    '1110' => 'Failed to get password policy.',
    '1113' => 'The password will expire.',
    '2001' || '3001' || '10100' => 'Invalid parameter.',
    '2002' => 'Invalid password length.',
    '2003' => 'Password cannot start or end with a space.',
    '2004' => 'Passwords do not match.',
    '2005' => 'Password must contain digits.',
    '2006' => 'Password does not contain special characters.',
    '2007' => 'Password cannot match the username.',
    '2008' => 'Identical characters in password exceed limit.',
    '2009' => 'Password must contain uppercase letters.',
    '2010' => 'Password must contain lowercase letters.',
    '2011' || '2012' => 'Password repetition does not meet requirements.',
    '2013' =>
      'Password can only contain digits, letters, and special characters.',
    '3000' => 'The parameter is empty.',
    '3002' ||
    '3011' ||
    '3012' => 'User group does not exist or is not configured.',
    '3003' ||
    '3020' ||
    '3021' => 'Username or mobile number is already registered.',
    '3004' || '13027' => 'Invalid email format.',
    '3006' => 'Invalid phone number format.',
    '3008' => 'Username contains invalid special characters.',
    '3009' => 'Username field is too long.',
    '3010' || '4002' || '0308000076' => 'Invalid verification code.',
    '3014' => 'The total number of users has reached the upper limit.',
    '3016' => 'Registration is not allowed at this time.',
    '3017' || '4013' || '10201' => 'The authentication device does not exist.',
    '3018' => 'Registration failed.',
    '3019' ||
    '10900' ||
    '10901' ||
    '20100' ||
    '20101' => 'An internal server exception occurred.',
    '3024' => 'Registration frequency exceeded limit. Try again later.',
    '3025' => 'Invalid registration information.',
    '4000' => 'Enter your Student ID and password.',
    '4001' => 'Enter the verification code.',
    '4003' => 'Password cannot be reset for this account.',
    '4008' => 'Enter the dynamic verification code.',
    '4009' || '4017' => 'Incorrect or expired verification code.',
    '4010' || '4011' || '4012' => 'Passwords do not match.',
    '4014' => 'Failed to reset password.',
    '4015' ||
    '10505' ||
    '10514' ||
    '0308000095' => 'The user account has been locked. Try again later.',
    '4018' => 'Password cannot match recent historical passwords.',
    '4019' => 'Invalid username.',
    '4020' => 'Account does not exist or function not supported.',
    '4022' => 'RSA dynamic password is incorrect.',
    '10101' => 'User notice must be accepted.',
    '10102' => 'Authentication type is illegal.',
    '10103' => 'User IP address is illegal.',
    '10104' => 'User MAC address is illegal.',
    '10105' => 'Already on the current network.',
    '10106' || '10107' || '10541' => 'Network switchover failed.',
    '10200' => 'Device information verification failed.',
    '10202' || '10206' => 'Abnormal license status on portal.',
    '10203' => 'SSID does not exist.',
    '10216' => 'Device IP address does not exist.',
    '10217' => 'Portal 2.0 shared key does not exist.',
    '10300' => 'Authentication type verification failed.',
    '10301' => 'Authentication is disabled.',
    '10302' || '10303' => 'Username password authentication is not enabled.',
    '10400' => 'MAC-free authentication failed.',
    '10401' ||
    '10402' ||
    '10403' => 'MAC-free authentication expired or not found.',
    '10500' => 'User information verification failed.',
    '10501' => 'User does not exist.',
    '10502' => 'Directory server connection abnormal.',
    '10503' => 'Incorrect Student ID or password.',
    '10504' || '0308000094' => 'User account has expired.',
    '10506' => 'Invalid passcode.',
    '10508' || '0308000096' =>
      'Authentication failed: account disabled or incorrect password.',
    '10509' ||
    '10510' ||
    '10511' => 'Self-registered account pending approval or rejected.',
    '10512' => 'Change your password upon first login.',
    '10513' => 'Authentication failed: password has expired.',
    '10515' ||
    '10715' => 'Authentication failed: access denied by network rules.',
    '10516' => 'Authentication failed: maximum terminal limit exceeded.',
    '10517' =>
      'Authentication failed: account is not configured with access parameters.',
    '10518' => 'Authentication failed: terminal MAC does not match.',
    '10519' => 'Authentication failed: terminal IP does not match.',
    '10520' => 'Authentication failed: terminal device IP does not match.',
    '10528' => 'Authentication failed: MAC account has expired.',
    '10540' => 'Account is not allowed to log in during this time.',
    '10542' => 'Authentication is too frequent. Please try again later.',
    '10543' => 'Failed to verify subscriber information.',
    '10545' => 'The portal page does not exist.',
    '10605' || '10713' =>
      'Authentication failed: no remaining traffic or online duration.',
    '10700' => 'Authorization failed.',
    '10705' => 'Online rejection, cover users failed.',
    '10706' => 'Users have reached access restrictions.',
    '10711' => 'Authentication failed: maximum online users reached.',
    '10712' => 'Authentication failed: maximum access users exceeded.',
    '10716' => 'No available license. Contact administrator.',
    '10907' ||
    '20400' ||
    '20401' ||
    '20402' ||
    '20404' => 'RADIUS server authentication failed.',
    '10909' => 'The user is not online.',
    '20000' || '20001' || '20207' => 'Device response is invalid.',
    '20002' || '20208' || '20406' => 'Device response timed out.',
    '20102' ||
    '20203' ||
    '20403' => 'The system is busy. Please try again later.',
    '20103' => 'Authentication packet failed to send.',
    '20104' => 'Authentication request timed out.',
    '20200' ||
    '20202' ||
    '20204' => 'Device response to challenge packet failed.',
    '20201' => 'Device refuses to respond to challenge packet.',
    '20205' || '20405' => 'Device has reached the maximum access limit.',
    '20206' => 'Device prohibits user access.',
    '0308000002' => 'Invalid input parameter.',
    _ => 'Incorrect Student ID or password.',
  };

  static final _fatalErrorCodes =
      ('10503 10501 10508 4000 10504 10505 10512 10513 10514 10515 '
              '10516 10517 10518 10519 10520 10528 10540 10605 10700 10705 '
              '10706 10711 10712 10713 10715 10716 10201 10202 10203 10300 '
              '10301 10303 2001 2002 2003 2004 2005 2006 2007 2008 2009 '
              '2010 2011 2012 2013 3000 3001 3002 3003 3004 3006 3008 3009 '
              '3010 3011 3012 3014 3016 3017 3018 3020 3021 3023 3025 3034 '
              '3038 4001 4002 4003 4008 4009 4010 4011 4012 4013 4014 4015 '
              '4017 4018 4019 4020 4022 10100 10101 10102 10103 10104 10106 '
              '10107 10200 10206 10216 10217 10302 10304 10305 10306 10307 '
              '10308 10309 10310 10311 10312 10313 10314 10315 10316 10318 '
              '10319 10320 10321 10322 10323 10400 10401 10402 10403 10404 '
              '10405 10406 10407 10408 10409 10410 10414 10416 10417 10418 '
              '10419 10420 10421 10422 10500 10502 10506 10509 10510 10511 '
              '10526 10527 10529 10530 10531 10539 10541 10543 10545 10550 '
              '10551 10552 10553 10554 10555 10556 15555 10708 10709 10710 '
              '10800 10801 10802 10803 10804 10805 10806 10807 10809 10811 '
              '10812 10813 10814 10815 10816 10817 10818 10819 10820 10821 '
              '10903 10904 10905 10906 10907 10908 13027 13028 9 10 20205 '
              '20206 20405 20407 20408 0308000002 0308000094 0308000095 '
              '0308000096 0308000012 0308000076 0308000014 030802003')
          .split(' ')
          .toSet();

  static bool isFatalErrorCode(String errorCode) =>
      _fatalErrorCodes.contains(errorCode);
}
