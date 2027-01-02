import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/auth.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:preconnect/tools/http/http_headers.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/runtime_stub.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/runtime_web.dart';
import 'package:preconnect/tools/token_refresh.dart';
import 'package:preconnect/tools/token_storage.dart';

bool usesBrowserConnectSession({
  required String url,
  required bool isWeb,
  required bool runtimeAvailable,
}) {
  final uri = Uri.tryParse(url);
  return isWeb &&
      runtimeAvailable &&
      uri?.scheme == 'https' &&
      uri?.host == 'connect.bracu.ac.bd' &&
      uri!.path.startsWith('/api/');
}

class ApiClient {
  static final ApiClient _instance = ApiClient._internal();
  static ApiClient? _testOverride;
  factory ApiClient() => _testOverride ?? _instance;

  @visibleForTesting
  static set testOverride(ApiClient? client) => _testOverride = client;

  ApiClient._internal() : _http = HttpUtils.client, _refresh = null;
  ApiClient.testing(
    this._http, {
    Future<TokenRefreshStatus> Function()? refresh,
  }) : _refresh = refresh;

  final http.Client _http;
  final Future<TokenRefreshStatus> Function()? _refresh;
  int _cacheRevision = 0;

  final TokenStorage _storage = TokenStorage.instance;
  final Map<String, Future<http.Response>> _inFlightRequests =
      <String, Future<http.Response>>{};
  final Map<String, _CachedHttpResponse> _cachedResponses =
      <String, _CachedHttpResponse>{};
  final Map<String, String> _etags = <String, String>{};
  final Map<String, ({String etag, String body})> _verifiedEtags =
      <String, ({String etag, String body})>{};
  static const Duration _requestTimeout = Duration(seconds: 12);
  static const String _cachedJsonContentType =
      'application/json; charset=utf-8';
  static const Duration _defaultGetCacheTtl = Duration(seconds: 2);
  static const Duration _accessTokenCacheTtl = Duration(seconds: 2);

  String? _cachedAccessToken;
  DateTime? _cachedAccessTokenAt;

  String? etagOf(String url) => _etags[url];

  void clearTransientCaches() {
    _cacheRevision++;
    _inFlightRequests.clear();
    _cachedResponses.clear();
    _verifiedEtags.clear();
    _cachedAccessToken = null;
    _cachedAccessTokenAt = null;
    _cachedPortfolioId = null;
  }

  void invalidateResponses(bool Function(String url) matches) {
    bool matchesKey(String key) {
      final parts = key.split('\n');
      return parts.length > 1 && matches(parts[1]);
    }

    _cacheRevision++;
    _cachedResponses.removeWhere((key, _) => matchesKey(key));
    _inFlightRequests.removeWhere((key, _) => matchesKey(key));
  }

  void _purgeExpiredResponseCache() {
    _cachedResponses.removeWhere(
      (_, cachedResponse) => cachedResponse.isExpired,
    );
    if (_cachedResponses.length <= 200) return;

    final excess = _cachedResponses.length - 150;
    final keysToRemove = _cachedResponses.keys.take(excess).toList();
    for (final key in keysToRemove) {
      _cachedResponses.remove(key);
    }
  }

  Future<bool> hasConnection() async {
    try {
      final connectivityResult = await Connectivity().checkConnectivity();
      final isOffline =
          connectivityResult.isEmpty ||
          connectivityResult.every((r) => r == ConnectivityResult.none);
      return !isOffline;
    } catch (_) {
      return true;
    }
  }

  Future<String?> getAccessToken() async {
    final signingIn = AuthService.pendingSignIn;
    if (signingIn != null) await signingIn;
    final cachedToken = _cachedAccessToken;
    final cachedAt = _cachedAccessTokenAt;
    if (cachedToken != null &&
        cachedToken.isNotEmpty &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) <= _accessTokenCacheTtl) {
      return cachedToken;
    }

    final token = await _storage.read(key: PreConnectStorageKeys.accessToken);
    final hasToken = token != null && token.isNotEmpty;
    _cachedAccessToken = hasToken ? token : null;
    _cachedAccessTokenAt = DateTime.now();
    return _cachedAccessToken;
  }

  static const Duration _tokenRefreshLeadTime = Duration(seconds: 60);

  Future<TokenRefreshStatus> _refreshTokens() async {
    final status =
        await (_refresh?.call() ?? AuthService().refreshTokenStatus());
    if (status == TokenRefreshStatus.invalidSession) {
      throw const SessionExpiredException();
    }
    if (status == TokenRefreshStatus.refreshed) {
      _cachedAccessToken = null;
      _cachedAccessTokenAt = null;
    }
    return status;
  }

  Future<void> _refreshTokensWithRetry() async {
    if (await _refreshTokens() != TokenRefreshStatus.refreshed) {
      throw const SessionRefreshException();
    }
  }

  bool _expiresSoon(String token) {
    final expiry = tokenExpiry(token);
    return expiry.millisecondsSinceEpoch > 0 &&
        DateTime.now().add(_tokenRefreshLeadTime).isAfter(expiry);
  }

  Future<String?> validAccessToken() async {
    final token = await getAccessToken();
    if (token == null || token.isEmpty || !_expiresSoon(token)) return token;
    if (await _refreshTokens() != TokenRefreshStatus.refreshed) return token;
    return getAccessToken();
  }

  Future<http.Response> authenticatedGet(
    String url, {
    Map<String, String> additionalHeaders = const <String, String>{},
    Set<int> acceptedStatusCodes = const <int>{200},
    Duration cacheDuration = _defaultGetCacheTtl,
    bool bypassCache = false,
  }) => authenticatedRequest(
    'GET',
    url,
    additionalHeaders: additionalHeaders,
    acceptedStatusCodes: acceptedStatusCodes,
    cacheDuration: cacheDuration,
    bypassCache: bypassCache,
  );

  Future<http.Response> authenticatedRequest(
    String method,
    String url, {
    String body = '',
    Map<String, String> additionalHeaders = const <String, String>{},
    Set<int> acceptedStatusCodes = const <int>{200},
    Duration cacheDuration = _defaultGetCacheTtl,
    bool bypassCache = false,
  }) async {
    final normalizedMethod = method.trim().toUpperCase();

    final usesBrowserSession = usesBrowserConnectSession(
      url: url,
      isWeb: kIsWeb,
      runtimeAvailable: isChromeRuntimeAvailable(),
    );
    final token = usesBrowserSession
        ? await getAccessToken()
        : await validAccessToken();
    if ((token == null || token.isEmpty) && !usesBrowserSession) {
      throw const UnauthenticatedException();
    }
    final headers = await _authHeaders(
      token,
      method: normalizedMethod,
      url: url,
      body: body,
    );
    if (additionalHeaders.isNotEmpty) {
      headers.addAll(additionalHeaders);
    }

    final response = await _sendSharedRequest(
      normalizedMethod,
      url,
      headers: headers,
      body: body,
      cacheDuration: cacheDuration,
      bypassCache: bypassCache,
    );
    if (acceptedStatusCodes.contains(response.statusCode)) {
      return response;
    }

    if (response.statusCode == 401) {
      if (usesBrowserSession) {
        throw ApiException(response.statusCode, response.body);
      }
      unawaited(
        AppLog.write(
          'Auth Session (401): $normalizedMethod $url - Retrying with token refresh',
        ),
      );
      await _refreshTokensWithRetry();

      final newToken = await getAccessToken();
      if (newToken == null || newToken.isEmpty) {
        throw const SessionExpiredException();
      }
      final retryHeaders = await _authHeaders(
        newToken,
        method: normalizedMethod,
        url: url,
        body: body,
      );
      if (additionalHeaders.isNotEmpty) {
        retryHeaders.addAll(additionalHeaders);
      }
      final retryResponse = await _sendSharedRequest(
        normalizedMethod,
        url,
        headers: retryHeaders,
        body: body,
        cacheDuration: cacheDuration,
        bypassCache: bypassCache,
      );
      if (acceptedStatusCodes.contains(retryResponse.statusCode)) {
        return retryResponse;
      }
      if (retryResponse.statusCode == 401) {
        throw const SessionExpiredException();
      }
      throw ApiException(retryResponse.statusCode, retryResponse.body);
    }

    throw ApiException(response.statusCode, response.body);
  }

  Future<http.Response> publicGet(
    String url, {
    Map<String, String> headers = const <String, String>{},
    Set<int> acceptedStatusCodes = const <int>{200},
    Duration cacheDuration = _defaultGetCacheTtl,
  }) async {
    final mergedHeaders = <String, String>{
      'Accept': 'application/json',
      ...headers,
    };
    final response = await _sendSharedRequest(
      'GET',
      url,
      headers: mergedHeaders,
      cacheDuration: cacheDuration,
    );
    if (acceptedStatusCodes.contains(response.statusCode)) {
      return response;
    }
    throw ApiException(response.statusCode, response.body);
  }

  Future<Object?> tryPublicJson(
    String url, {
    Duration cacheDuration = _defaultGetCacheTtl,
  }) async {
    try {
      final response = await publicGet(url, cacheDuration: cacheDuration);
      if (response.body.trim().isEmpty) return null;
      return jsonDecode(response.body);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String>> _authHeaders(
    String? token, {
    required String method,
    required String url,
    String body = '',
  }) async {
    final headers = <String, String>{
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      ...ApiConfig.apiHeaders,
    };

    final uri = Uri.tryParse(url);
    if (!kIsWeb && uri != null && uri.host == 'connect.bracu.ac.bd') {
      headers['Origin'] = ApiConfig.connectOrigin;
    }

    return headers;
  }

  Future<http.Response> _sendSharedRequest(
    String method,
    String url, {
    required Map<String, String> headers,
    String body = '',
    Duration cacheDuration = Duration.zero,
    bool bypassCache = false,
  }) async {
    final normalizedMethod = method.trim().toUpperCase();
    if (normalizedMethod != 'GET') {
      return _sendRawRequest(
        normalizedMethod,
        url,
        headers: headers,
        body: body,
      );
    }

    final requestKey = _inFlightRequestKey(
      normalizedMethod,
      url,
      headers: headers,
      body: body,
    );
    _purgeExpiredResponseCache();
    if (!bypassCache && cacheDuration > Duration.zero) {
      final cachedResponse = _cachedResponses[requestKey];
      if (cachedResponse != null && !cachedResponse.isExpired) {
        return cachedResponse.response;
      }
    }
    final inFlight = _inFlightRequests[requestKey];
    if (inFlight != null) return inFlight;

    final request = _fetchSharedResponse(
      normalizedMethod,
      url,
      requestKey,
      headers: headers,
      body: body,
      cacheDuration: cacheDuration,
    );
    _inFlightRequests[requestKey] = request;
    try {
      return await request;
    } finally {
      if (identical(_inFlightRequests[requestKey], request)) {
        _inFlightRequests.remove(requestKey);
      }
    }
  }

  bool _cachedPairMatches(String url, String etag, String body) {
    final verified = _verifiedEtags[url];
    if (verified != null &&
        verified.etag == etag &&
        (identical(verified.body, body) || verified.body == body)) {
      return true;
    }
    if (!etagMatchesBody(etag, body)) return false;
    _verifiedEtags[url] = (etag: etag, body: body);
    return true;
  }

  Future<(String?, String?)> _storedPair(String url) async {
    final cached = await Future.wait(<Future<String?>>[
      AppStorage.instance.getString('etag_$url'),
      AppStorage.instance.getString('etag_resp_$url'),
    ]);
    return (cached[0], cached[1]);
  }

  Future<String?> storedBody(String url) async {
    final (etag, body) = await _storedPair(url);
    if (!isValidHttpEtag(etag) || body == null || body.isEmpty) return null;
    return _cachedPairMatches(url, etag!, body) ? body : null;
  }

  Future<http.Response> _fetchSharedResponse(
    String method,
    String url,
    String requestKey, {
    required Map<String, String> headers,
    required String body,
    required Duration cacheDuration,
  }) async {
    final isPreConnectUrl = Uri.tryParse(url)?.host == 'api.preconnect.app';
    final revision = _cacheRevision;
    final finalHeaders = Map<String, String>.from(headers);
    String? cachedEtag;
    String? cachedBody;

    final usePersistentValidation =
        isPreConnectUrl &&
        !headers.keys.any(
          (key) =>
              const {'authorization', 'x-id-token'}.contains(key.toLowerCase()),
        );

    if (usePersistentValidation) {
      final etagKey = 'etag_$url';
      final bodyKey = 'etag_resp_$url';
      (cachedEtag, cachedBody) = await _storedPair(url);
      if (isValidHttpEtag(cachedEtag) &&
          cachedBody != null &&
          cachedBody.isNotEmpty) {
        if (_cachedPairMatches(url, cachedEtag!, cachedBody)) {
          finalHeaders['If-None-Match'] = cachedEtag;
        }
      } else if (cachedEtag != null) {
        cachedEtag = null;
        cachedBody = null;
        unawaited(
          Future.wait(<Future<void>>[
            AppStorage.instance.remove(etagKey),
            AppStorage.instance.remove(bodyKey),
          ]),
        );
      }
    }

    try {
      var response = await _sendRawRequest(
        method,
        url,
        headers: finalHeaders,
        body: body,
      );
      if (usePersistentValidation) {
        if (response.statusCode == 304 && cachedBody != null) {
          _etags[url] = cachedEtag!;
          response = http.Response(
            cachedBody,
            200,
            headers: <String, String>{
              ...response.headers,
              'content-type': _cachedJsonContentType,
            },
            request: response.request,
            isRedirect: response.isRedirect,
            persistentConnection: response.persistentConnection,
            reasonPhrase: 'OK',
          );
        } else if (response.statusCode == 200) {
          final etag = response.headers['etag'] ?? response.headers['ETag'];
          if (isValidHttpEtag(etag)) _etags[url] = etag!;
          if (revision == _cacheRevision && isValidHttpEtag(etag)) {
            if (response.body.length < 10 * 1024 * 1024) {
              unawaited(AppStorage.instance.setString('etag_$url', etag!));
              unawaited(
                AppStorage.instance.setString('etag_resp_$url', response.body),
              );
            }
          }
        }
      }

      if (cacheDuration == Duration.zero && response.statusCode == 200) {
        _cachedResponses.remove(requestKey);
      }
      if (revision == _cacheRevision &&
          cacheDuration > Duration.zero &&
          response.statusCode == 200) {
        _cachedResponses[requestKey] = _CachedHttpResponse(
          response: response,
          expiresAt: DateTime.now().add(cacheDuration),
        );
      }
      return response;
    } catch (error) {
      unawaited(AppLog.write('Network Request Error: $method $url - $error'));
      if (cachedBody != null && cachedBody.isNotEmpty) {
        return http.Response(
          cachedBody,
          200,
          headers: const <String, String>{
            'content-type': _cachedJsonContentType,
          },
          reasonPhrase: 'OK',
        );
      }
      final expiredCache = _cachedResponses[requestKey];
      if (expiredCache != null) {
        return expiredCache.response;
      }
      rethrow;
    }
  }

  Future<http.Response> _sendRawRequest(
    String method,
    String url, {
    required Map<String, String> headers,
    required String body,
  }) {
    final uri = Uri.parse(url);
    final sanitizedHeaders = kIsWeb
        ? (Map<String, String>.from(headers)..removeWhere((k, _) {
            final lower = k.toLowerCase();
            return lower == 'origin' ||
                lower == 'referer' ||
                lower == 'user-agent' ||
                lower == 'cookie' ||
                lower == 'host' ||
                lower == 'connection';
          }))
        : headers;
    switch (method) {
      case 'GET':
        return _http
            .get(uri, headers: sanitizedHeaders)
            .timeout(_requestTimeout);
      case 'POST':
        return _http
            .post(uri, headers: sanitizedHeaders, body: body)
            .timeout(_requestTimeout);
      case 'PUT':
        return _http
            .put(uri, headers: sanitizedHeaders, body: body)
            .timeout(_requestTimeout);
      case 'PATCH':
        return _http
            .patch(uri, headers: sanitizedHeaders, body: body)
            .timeout(_requestTimeout);
      case 'DELETE':
        return _http
            .delete(
              uri,
              headers: sanitizedHeaders,
              body: body.isEmpty ? null : body,
            )
            .timeout(_requestTimeout);
      default:
        throw ArgumentError.value(method, 'method', 'Unsupported HTTP method');
    }
  }

  String _inFlightRequestKey(
    String method,
    String url, {
    required Map<String, String> headers,
    required String body,
  }) {
    final headerKey =
        headers.entries
            .map((entry) => MapEntry(entry.key.toLowerCase(), entry.value))
            .toList()
          ..sort((a, b) => a.key.compareTo(b.key));
    return <String>[
      method,
      url,
      for (final entry in headerKey) '${entry.key}:${entry.value}',
      body,
    ].join('\n');
  }
}

class _CachedHttpResponse {
  _CachedHttpResponse({required this.response, required this.expiresAt});

  final http.Response response;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

sealed class PreConnectException implements Exception {
  const PreConnectException([this.message]);
  final String? message;

  @override
  String toString() => message ?? runtimeType.toString();
}

class UnauthenticatedException extends PreConnectException {
  const UnauthenticatedException() : super('Not authenticated');
}

class SessionExpiredException extends PreConnectException {
  const SessionExpiredException() : super('Session expired');
}

class SessionRefreshException extends PreConnectException {
  const SessionRefreshException()
    : super('Session refresh is temporarily unavailable');
}

class ApiException extends PreConnectException {
  const ApiException(this.statusCode, [super.message]);
  final int statusCode;

  @override
  String toString() {
    final text = message?.trim() ?? '';
    final readable = text.isNotEmpty && !text.startsWith('<');
    final short = text.length > 200 ? '${text.substring(0, 200)}...' : text;
    return 'ApiException($statusCode${readable ? ': $short' : ''})';
  }
}

final _portfolioIdResolutionFailures = <DateTime>[];
const _portfolioIdQuarantinePeriod = Duration(minutes: 5);

String? _cachedPortfolioId;

Future<String?> resolvePortfolioId({
  required dynamic prefs,
  required Future<void> Function() refreshProfile,
  int maxRetries = 2,
  int currentRetry = 0,
  bool forceRefresh = false,
}) async {
  if (!forceRefresh &&
      _cachedPortfolioId != null &&
      _cachedPortfolioId!.isNotEmpty) {
    return _cachedPortfolioId;
  }
  var id = await prefs.getString('id');
  if (id == null || id.isEmpty) {
    final now = DateTime.now();
    final recentFailures = _portfolioIdResolutionFailures
        .where((t) => now.difference(t) < _portfolioIdQuarantinePeriod)
        .toList();

    if (recentFailures.isNotEmpty) {
      return null;
    }

    if (currentRetry >= maxRetries) {
      _portfolioIdResolutionFailures.add(now);
      return null;
    }
    try {
      await refreshProfile();
    } catch (e) {
      _portfolioIdResolutionFailures.add(now);
      return null;
    }

    id = await prefs.getString('id');
  }
  if (id == null || id.isEmpty) {
    return null;
  }
  _cachedPortfolioId = id;
  return id;
}
