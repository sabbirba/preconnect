import 'dart:async';
import 'package:preconnect/features/schedule/application/today_widget.dart';
import 'package:preconnect/tools/ios_alarm.dart';
import 'package:preconnect/tools/image_cache.dart';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/features/auth/application/auth_bridge.dart';
import 'package:preconnect/features/auth/application/session_cleanup.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/tools/app_logout.dart';
import 'package:preconnect/tools/cached_image.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/app_paths.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/token_refresh.dart';
import 'package:preconnect/tools/drafts.dart';
import 'package:preconnect/tools/web_shared.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/libsync/auth_service.dart';
import 'package:preconnect/api/fcm.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/api/seat_pins.dart';

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  final TokenStorage _storage = TokenStorage.instance;
  static const Duration _authRequestTimeout = Duration(seconds: 12);
  static Future<TokenRefreshStatus>? _tokenRefreshInFlight;

  static TokenRefreshStatus? _lastRefreshStatus;
  static DateTime? _lastRefreshTime;
  static const Duration _refreshResultTtl = Duration(seconds: 5);

  static Future<void>? _signingIn;

  static Future<void>? get pendingSignIn => _signingIn;

  static void trackSignIn(Future<Object?> signIn) {
    late final Future<void> tracked;
    tracked = _signingIn = signIn.then<void>((_) {}, onError: (_) {});
    tracked.whenComplete(() {
      if (identical(_signingIn, tracked)) _signingIn = null;
    });
  }

  static bool _isLoggingOut = false;
  Future<void> logout() async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    try {
      final (refreshToken, accessToken) = await (
        _storage.read(key: PreConnectStorageKeys.refreshToken),
        _storage.read(key: PreConnectStorageKeys.accessToken),
      ).all;
      final extensionHandled =
          kIsWeb && await WebLogoutFlow.openConnectLogoutPage();
      await clearLocalSession();
      if (!extensionHandled) {
        unawaited(
          _revokeServerSession([?refreshToken], accessToken: accessToken),
        );
      }
    } finally {
      _isLoggingOut = false;
    }
  }

  Future<void> retryPendingSignOuts() async {
    if (!kIsWeb) await endSsoSessions(const []);
  }

  Future<void> _revokeServerSession(
    List<String> refreshTokens, {
    String? accessToken,
  }) async {
    if (kIsWeb) {
      try {
        await HttpUtils.client
            .delete(AppLogout.mercureLogoutUri)
            .timeout(_authRequestTimeout);
      } catch (error) {
        unawaited(AppLog.write('Server logout revocation failed: $error'));
      }
      return;
    }
    await (
      _revokeMercureSession(accessToken),
      endSsoSessions(refreshTokens),
    ).all;
  }

  Future<void> endSsoSessions(List<String> refreshTokens) async {
    final pending = await _storage.read(
      key: PreConnectStorageKeys.pendingSignOuts,
    );
    final now = DateTime.now();
    final tokens = [
      for (final token in {...refreshTokens, ...?pending?.split('\n')})
        if (token.isNotEmpty &&
            (tokenExpiry(token).millisecondsSinceEpoch == 0 ||
                tokenExpiry(token).isAfter(now)))
          token,
    ];
    if (tokens.isEmpty && pending == null) return;
    final ended = await Future.wait(tokens.map(_endSsoSession));
    final left = [
      for (var i = 0; i < tokens.length; i++)
        if (!ended[i]) tokens[i],
    ];
    await _storage.write(
      key: PreConnectStorageKeys.pendingSignOuts,
      value: left.isEmpty ? null : left.join('\n'),
    );
  }

  Future<bool> _endSsoSession(String refreshToken) async {
    try {
      final response = await HttpUtils.client
          .post(
            Uri.parse(ApiConfig.logoutEndpoint),
            headers: const <String, String>{
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: HttpUtils.formBody(<String, String>{
              'client_id': ApiConfig.clientId,
              'refresh_token': refreshToken,
            }),
          )
          .timeout(_authRequestTimeout);
      final ended =
          response.statusCode < 300 || response.body.contains('invalid_grant');
      if (!ended) {
        unawaited(AppLog.write('SSO sign-out refused: ${response.statusCode}'));
      }
      return ended;
    } catch (error) {
      unawaited(AppLog.write('SSO sign-out failed: $error'));
      return false;
    }
  }

  Future<void> _revokeMercureSession(String? accessToken) async {
    if (accessToken == null || accessToken.isEmpty) return;
    try {
      final uri = AppLogout.mercureLogoutUri;
      await HttpUtils.client
          .delete(
            uri,
            headers: <String, String>{
              ...AppLogout.mercureLogoutHeaders(accessToken: accessToken),
            },
          )
          .timeout(_authRequestTimeout);
    } catch (error) {
      unawaited(AppLog.write('Mercure logout revocation failed: $error'));
    }
  }

  Future<void> _loginMercureSession(String? accessToken) async {
    if (accessToken == null || accessToken.isEmpty) return;
    try {
      final uri = AppLogout.mercureLoginUri;
      await HttpUtils.client
          .post(
            uri,
            headers: <String, String>{
              ...AppLogout.mercureLoginHeaders(accessToken: accessToken),
            },
            body: '{}',
          )
          .timeout(_authRequestTimeout);
    } catch (error) {
      unawaited(AppLog.write('Mercure session login failed: $error'));
    }
  }

  Future<void> clearLocalSession() async {
    await _clearAuthSessionData();
    await _clearLocalCaches();
  }

  Future<void> _clearAuthSessionData() async {
    await clearAuthenticationState(
      storage: _storage,
      clearTransientCaches: ApiClient().clearTransientCaches,
      clearUiArtifacts: AuthUiBridge.clearSessionArtifacts,
    );
  }

  Future<void> _clearLocalCaches() async {
    await (
      FCMService.instance.unregisterDevice(),
      ChatService.instance.reset(),
      SeatPins.instance.reset(),
      TodayWidget.sync(const []),
      IosAlarm.cancelAll(),
    ).all;
    Drafts.instance.reset();
    SessionCaches.clear();
    await (
      AppStorage.instance.clear(),
      AppImageCache.instance.emptyCache(),
    ).all;
    HomeCardPreferences.cardNumberNotifier.value = null;
    HomeCardPreferences.cardStudentIdNotifier.value = null;
    await ProfileImageCache.instance.clear();
    CachedImage.clearMemoryCache();
    resetCachedCurrentSessionSemesterId();
    await LibSyncAuthService.instance.logout();
    try {
      final tempDir = await AppPaths.temporaryDirectory();
      if (await tempDir.exists()) {
        await Future.wait([
          await for (final entity in tempDir.list())
            entity
                .delete(recursive: true)
                .then<void>(
                  (_) {},
                  onError: (Object error) => unawaited(
                    AppLog.write(
                      'Temporary logout file cleanup failed: $error',
                    ),
                  ),
                ),
        ]);
      }
    } catch (error) {
      unawaited(AppLog.write('Temporary logout cleanup failed: $error'));
    }
  }

  Future<TokenRefreshStatus> refreshTokenStatus() async {
    if (_lastRefreshStatus != null && _lastRefreshTime != null) {
      final age = DateTime.now().difference(_lastRefreshTime!);
      if (age < _refreshResultTtl) {
        return _lastRefreshStatus!;
      }
    }

    final inFlight = _tokenRefreshInFlight;
    if (inFlight != null) {
      return inFlight;
    }

    final request = _performTokenRefresh();
    _tokenRefreshInFlight = request;
    try {
      return await request;
    } finally {
      if (identical(_tokenRefreshInFlight, request)) {
        _tokenRefreshInFlight = null;
      }
    }
  }

  Future<TokenRefreshStatus> _performTokenRefresh() async {
    try {
      final refreshToken = await _storage.read(
        key: PreConnectStorageKeys.refreshToken,
      );
      if (refreshToken == null || refreshToken.isEmpty) {
        _cacheRefreshResult(TokenRefreshStatus.invalidSession);
        return TokenRefreshStatus.invalidSession;
      }

      final status = await refreshSessionTokens(
        refreshToken: refreshToken,
        persistTokens: (accessToken, refreshToken, idToken) async {
          await _storage.write(
            key: PreConnectStorageKeys.accessToken,
            value: accessToken,
          );
          await _storage.write(
            key: PreConnectStorageKeys.refreshToken,
            value: refreshToken,
          );
          if (idToken != null && idToken.isNotEmpty) {
            await _storage.write(
              key: PreConnectStorageKeys.idToken,
              value: idToken,
            );
          }
          ApiClient().clearTransientCaches();
          unawaited(_loginMercureSession(accessToken));
        },
      );
      _cacheRefreshResult(status);
      return status;
    } catch (e) {
      _cacheRefreshResult(TokenRefreshStatus.retryableFailure);
      return TokenRefreshStatus.retryableFailure;
    }
  }

  void _cacheRefreshResult(TokenRefreshStatus status) {
    _lastRefreshStatus = status;
    _lastRefreshTime = DateTime.now();
  }

  Future<bool> refreshToken() async {
    return (await refreshTokenStatus()) == TokenRefreshStatus.refreshed;
  }

  Future<bool> isLoggedIn() async {
    await pendingSignIn;
    final token = await _storage.read(key: PreConnectStorageKeys.accessToken);
    return token != null && token.isNotEmpty;
  }

  Future<bool> ensureSignedIn() async {
    await pendingSignIn;
    final accessToken = await _storage.read(
      key: PreConnectStorageKeys.accessToken,
    );
    if (accessToken == null || accessToken.isEmpty) {
      return false;
    }

    final expired = await isTokenExpired();
    if (!expired) {
      return true;
    }

    if (await ApiClient().hasConnection()) {
      await refreshTokenStatus();
    }
    return true;
  }

  Future<DateTime> getTokenExpiryTime() async =>
      tokenExpiry(await _storage.read(key: PreConnectStorageKeys.accessToken));

  Future<bool> isTokenExpired() async {
    final expiryTime = await getTokenExpiryTime();
    return DateTime.now().isAfter(expiryTime);
  }
}
