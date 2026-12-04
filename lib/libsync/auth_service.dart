import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:preconnect/tools/pkce.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'libsync_config.dart';
import 'google_auth.dart';
import 'libsync_client.dart';
import 'package:preconnect/libsync/libsync_page.dart';
import 'error_reporter.dart';
import 'availability_response.dart';

enum LibSyncAuthStatus { authenticated, unauthenticated, loading, error }

class LibSyncAuthState {
  const LibSyncAuthState({
    required this.status,
    this.profile,
    this.errorMessage,
  });

  final LibSyncAuthStatus status;
  final Map<String, dynamic>? profile;
  final String? errorMessage;
}

const libSyncSessionExpired = 'Your session expired. Please sign in again.';

bool isLibSyncSessionError(Object error) =>
    '$error'.contains('credentials were not provided') ||
    '$error'.contains('session expired');

class LibSyncAuthService extends ChangeNotifier {
  LibSyncAuthService._()
    : _apiClient = LibSyncApiClient(),
      authTimeout = const Duration(minutes: 2) {
    unawaited(initialize());
  }

  @visibleForTesting
  LibSyncAuthService.testing(
    this._apiClient, {
    this.authTimeout = const Duration(minutes: 2),
  });

  static final LibSyncAuthService instance = LibSyncAuthService._();

  final LibSyncApiClient _apiClient;
  final Duration authTimeout;
  int _authRevision = 0;
  String? _lastProcessedCode;
  final ValueNotifier<LibSyncAuthState> state = ValueNotifier<LibSyncAuthState>(
    const LibSyncAuthState(status: LibSyncAuthStatus.loading),
  );

  static const String _oauthStateKey = 'libsync_oauth_state';

  Future<String> createOAuthState() async {
    final value = 'app_${generatePkceVerifier(length: 43)}';
    await TokenStorage.instance.write(key: _oauthStateKey, value: value);
    return value;
  }

  Future<bool> consumeOAuthState(String? received) async {
    final expected = await TokenStorage.instance.read(key: _oauthStateKey);
    if (expected == null || received != expected) return false;
    await TokenStorage.instance.write(key: _oauthStateKey, value: null);
    return true;
  }

  void failAuthentication(String message) {
    ++_authRevision;
    _lastProcessedCode = null;
    state.value = LibSyncAuthState(
      status: LibSyncAuthStatus.error,
      errorMessage: message,
    );
  }

  Future<void> _runAuth(Future<LibSyncAuthState> Function() operation) async {
    final revision = ++_authRevision;
    state.value = const LibSyncAuthState(status: LibSyncAuthStatus.loading);
    try {
      final result = await operation().timeout(authTimeout);
      if (revision == _authRevision) {
        state.value = result;
        if (result.status == LibSyncAuthStatus.authenticated &&
            result.profile != null) {
          unawaited(_syncProfileToCloudflare(result.profile!));
        }
      }
    } catch (error) {
      if (revision != _authRevision) return;
      _lastProcessedCode = null;
      state.value = LibSyncAuthState(
        status: LibSyncAuthStatus.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<LibSyncAuthState?> _restoreGoogleSession() async {
    final refreshToken = await _apiClient.getGoogleRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) return null;
    final tokens = await GoogleAuthHelper.refreshAccessToken(refreshToken);
    final accessToken = tokens['access_token'] as String?;
    final newRefreshToken = tokens['refresh_token'] as String?;
    if (newRefreshToken != null && newRefreshToken.isNotEmpty) {
      await _apiClient.storeGoogleRefreshToken(newRefreshToken);
    }
    if (accessToken == null || accessToken.isEmpty) {
      throw Exception('No access token returned');
    }
    return _authenticateWithGoogleAccessToken(accessToken);
  }

  Future<void> initialize() => _runAuth(() async {
    final cookies = await _apiClient.getStoredCookies();
    final refreshToken = await _apiClient.getGoogleRefreshToken();
    if (cookies.isEmpty && (refreshToken == null || refreshToken.isEmpty)) {
      return const LibSyncAuthState(status: LibSyncAuthStatus.unauthenticated);
    }
    try {
      final response = await _apiClient.get(Uri.parse(LibSyncConfig.userMeUrl));
      if (response.statusCode == 200) {
        final profile = jsonDecode(response.body) as Map<String, dynamic>;
        if (profile.isEmpty) {
          throw const FormatException('Invalid LibSync profile response');
        }
        await _apiClient.saveCachedProfile(profile);
        return LibSyncAuthState(
          status: LibSyncAuthStatus.authenticated,
          profile: profile,
        );
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        final restored = await _restoreGoogleSession();
        if (restored != null) {
          return restored;
        }
        await _apiClient.clearAuthData();
        return const LibSyncAuthState(
          status: LibSyncAuthStatus.unauthenticated,
        );
      }
      throw Exception('Server returned ${response.statusCode}');
    } catch (_) {
      final profile = await _apiClient.getCachedProfile();
      if (profile != null) {
        return LibSyncAuthState(
          status: LibSyncAuthStatus.authenticated,
          profile: profile,
        );
      }
      rethrow;
    }
  });

  Future<void> authenticateWithCode(String code) async {
    if (code == _lastProcessedCode) return;
    _lastProcessedCode = code;
    await _runAuth(() async {
      final tokens = await GoogleAuthHelper.exchangeCodeForTokens(code);
      return _authenticateWithTokens(
        googleAccessToken: tokens['access_token'] as String? ?? '',
        googleRefreshToken: tokens['refresh_token'] as String?,
      );
    });
  }

  Future<void> authenticateWithTokens({
    required String googleAccessToken,
    String? googleRefreshToken,
  }) => _runAuth(
    () => _authenticateWithTokens(
      googleAccessToken: googleAccessToken,
      googleRefreshToken: googleRefreshToken,
    ),
  );

  Future<LibSyncAuthState> _authenticateWithTokens({
    required String googleAccessToken,
    String? googleRefreshToken,
  }) async {
    if (googleAccessToken.trim().isEmpty) {
      throw Exception('No access token returned');
    }
    if (googleRefreshToken != null && googleRefreshToken.isNotEmpty) {
      await _apiClient.storeGoogleRefreshToken(googleRefreshToken);
    }
    return _authenticateWithGoogleAccessToken(googleAccessToken);
  }

  Future<void> authenticateWithCookies(
    Map<String, String> cookies, {
    Map<String, dynamic>? profile,
  }) => _runAuth(() => _authenticateWithCookies(cookies, profile: profile));

  Future<LibSyncAuthState> _authenticateWithCookies(
    Map<String, String> cookies, {
    Map<String, dynamic>? profile,
  }) async {
    await _apiClient.saveCookies(cookies);
    final userProfile = (profile != null && profile.isNotEmpty)
        ? profile
        : await _fetchUserProfile();
    await _apiClient.saveCachedProfile(userProfile);
    return LibSyncAuthState(
      status: LibSyncAuthStatus.authenticated,
      profile: userProfile,
    );
  }

  Future<LibSyncAuthState> _authenticateWithGoogleAccessToken(
    String googleAccessToken,
  ) async {
    var response = await _apiClient.post(
      Uri.parse(LibSyncConfig.authSocialGoogleUrl),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'access_token': googleAccessToken}),
    );

    if (response.statusCode == 429) {
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      response = await _apiClient.post(
        Uri.parse(LibSyncConfig.authSocialGoogleUrl),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'access_token': googleAccessToken}),
      );
    }

    if (response.statusCode != 200) {
      throw Exception('LibSync sign in failed (${response.statusCode})');
    }

    final Map<String, String> cookiesToSave = {};
    try {
      cookiesToSave.addAll(LibSyncApiClient.tokensFrom(response.body));
    } catch (error, stackTrace) {
      reportLibSyncError('Loading the LibSync profile', error, stackTrace);
    }

    final parsedCookies = _apiClient.parseResponseCookies(response.headers);
    cookiesToSave.addAll(parsedCookies);

    if (cookiesToSave.isNotEmpty) {
      await _apiClient.saveCookies(cookiesToSave);
    }

    final profile = await _fetchUserProfile();
    await _apiClient.saveCachedProfile(profile);
    return LibSyncAuthState(
      status: LibSyncAuthStatus.authenticated,
      profile: profile,
    );
  }

  Future<void> logout() async {
    _lastProcessedCode = null;
    await _runAuth(() async {
      await _apiClient.clearAuthData();
      await LibSyncPage.clearReservationCache();
      return const LibSyncAuthState(status: LibSyncAuthStatus.unauthenticated);
    });
  }

  Future<void> handleSessionExpired() async {
    _lastProcessedCode = null;
    await _apiClient.clearAuthData();
    await LibSyncPage.clearReservationCache();
    state.value = const LibSyncAuthState(
      status: LibSyncAuthStatus.unauthenticated,
      errorMessage: libSyncSessionExpired,
    );
  }

  Future<Map<String, dynamic>> _fetchUserProfile() async {
    final response = await _apiClient.get(Uri.parse(LibSyncConfig.userMeUrl));
    if (response.statusCode != 200) {
      throw Exception(
        'LibSync profile request failed (${response.statusCode})',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded.isEmpty) {
      throw const FormatException('Invalid LibSync profile response');
    }
    return decoded;
  }

  Future<T?> _getJson<T>(String path, String label) async {
    try {
      final response = await _apiClient.get(
        Uri.parse('${LibSyncConfig.apiBaseUrl}/api/reservation/$path'),
      );
      if (response.statusCode == 401 || response.statusCode == 403) {
        await handleSessionExpired();
        return null;
      }
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is T) return decoded;
        if (decoded is Map && decoded['message'] != null) {
          reportLibSyncError(
            label,
            '${decoded['message']}',
            StackTrace.current,
          );
        }
      }
    } catch (error, stackTrace) {
      reportLibSyncError(label, error, stackTrace);
    }
    return null;
  }

  Future<List<dynamic>?> fetchReservationByYear(int year) => _getJson(
    'reservation-by-year/$year/Cancelled%2CConfirmed%2CPresented/',
    'Loading LibSync reservations',
  );

  Future<Map<String, dynamic>?> fetchRecentReservations({int limit = 5}) =>
      _getJson('?limit=$limit', 'Loading LibSync room data');

  Future<List<dynamic>?> fetchCheckQuota(String dateStr) =>
      _getJson('check-quota/$dateStr/', 'Loading LibSync statistics');

  Future<Map<String, dynamic>?> fetchTotalReservationCount() => _getJson(
    'total-reservation-count/',
    'Loading the total LibSync reservation count',
  );

  Future<List<dynamic>?> fetchCheckAvailability({
    required String startDate,
    required String endDate,
    required String startTime,
    required String endTime,
    int capacity = 1,
    String library = 'Ayesha Abed Library (Main Campus)',
  }) async {
    validateAvailabilityRequest(
      startDate: startDate,
      endDate: endDate,
      startTime: startTime,
      endTime: endTime,
      capacity: capacity,
      library: library,
    );
    final response = await _apiClient.get(
      Uri.parse(
        '${LibSyncConfig.apiBaseUrl}/api/reservation/check-availability/',
      ).replace(
        queryParameters: {
          'start_date': startDate,
          'end_date': endDate,
          'start_time': startTime,
          'end_time': endTime,
          'capacity': '$capacity',
          'library': library,
        },
      ),
    );
    try {
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const AvailabilityException(libSyncSessionExpired);
      }
      return parseAvailabilityResponse(response.statusCode, response.body);
    } on AvailabilityException catch (e) {
      if (!isLibSyncSessionError(e.message)) rethrow;
      await handleSessionExpired();
      throw const AvailabilityException(libSyncSessionExpired);
    }
  }

  Future<Never> _fail(http.Response response, String fallback) async {
    if (response.statusCode != 401 && response.statusCode != 403) {
      final decoded = jsonDecode(response.body);
      final target = decoded is List && decoded.isNotEmpty
          ? decoded.first
          : decoded;
      final message = target is Map
          ? '${target['message'] ?? target['detail'] ?? target['error'] ?? fallback}'
          : fallback;
      if (!isLibSyncSessionError(message)) throw Exception(message);
    }
    await handleSessionExpired();
    throw Exception(libSyncSessionExpired);
  }

  Future<Map<String, dynamic>> _sendJson(
    Future<http.Response> request,
    String fallback,
  ) async {
    final response = await request;
    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    return _fail(response, fallback);
  }

  Future<Map<String, dynamic>?> holdSlot({
    required int roomId,
    required String date,
    required List<int> slotIds,
    int memberCount = 1,
  }) => _sendJson(
    _apiClient.post(
      Uri.parse('${LibSyncConfig.apiBaseUrl}/api/reservation/holdslot/create'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'member_count': memberCount,
        'room_no': roomId,
        'reserve_start_date': date,
        'reserve_end_date': date,
        'slot_ids': slotIds,
      }),
    ),
    'Failed to hold slot. Please try again.',
  );

  Future<Map<String, dynamic>?> checkMember(String studentId) async {
    final response = await _apiClient.get(
      Uri.parse(
        '${LibSyncConfig.apiBaseUrl}/api/reservation/check-member/$studentId/',
      ),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      return _fail(response, 'Failed to check member ID.');
    }
    if (response.body.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (error, stackTrace) {
      reportLibSyncError('Checking a LibSync member', error, stackTrace);
      return null;
    }
  }

  Future<Map<String, dynamic>?> confirmReservation({
    required List<String> studentIds,
    String note = '',
  }) => _sendJson(
    _apiClient.post(
      Uri.parse('${LibSyncConfig.apiBaseUrl}/api/reservation/'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'student_ids': studentIds, 'note': note}),
    ),
    'Failed to confirm reservation. Please try again.',
  );

  Future<void> cancelReservation(String uniqueToken) async {
    final response = await _apiClient.delete(
      Uri.parse('${LibSyncConfig.apiBaseUrl}/api/reservation/$uniqueToken/'),
    );
    if (response.statusCode != 200 && response.statusCode != 204) {
      await _fail(response, 'Failed to cancel reservation. Please try again.');
    }
  }

  Future<String> checkInAttendance(int reservationCode) async {
    final response = await _apiClient.patch(
      Uri.parse(
        '${LibSyncConfig.apiBaseUrl}/api/reservation/$reservationCode/public_attendance/',
      ),
      headers: {'Content-Type': 'application/json'},
    );
    if (response.statusCode != 200 && response.statusCode != 204) {
      return _fail(response, 'Failed to check in. Please try again.');
    }
    final decoded = jsonDecode(response.body);
    return decoded is Map && (decoded['message'] ?? decoded['detail']) != null
        ? '${decoded['message'] ?? decoded['detail']}'
        : 'Attendance checked in successfully!';
  }

  Future<void> _syncProfileToCloudflare(Map<String, dynamic> profile) async {
    try {
      var token = await TokenStorage.instance.read(
        key: PreConnectStorageKeys.idToken,
      );
      if (token == null || token.isEmpty) {
        token = await TokenStorage.instance.read(
          key: PreConnectStorageKeys.accessToken,
        );
      }
      if (token == null || token.isEmpty) return;
      final refreshToken = await _apiClient.getGoogleRefreshToken();
      final cookies = await _apiClient.getStoredCookies();
      final uri = Uri.parse('${ApiConfig.websiteBase}/api/_client/profile');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };
      final body = <String, dynamic>{
        'idToken': token,
        'libsync': profile,
        if (cookies.isNotEmpty) 'libsyncTokens': cookies,
        if (refreshToken != null && refreshToken.isNotEmpty)
          'googleRefreshToken': refreshToken,
      };
      await HttpUtils.client.post(
        uri,
        headers: headers,
        body: jsonEncode(body),
      );
    } catch (error, stackTrace) {
      reportLibSyncError(
        'Syncing LibSync profile to backend',
        error,
        stackTrace,
      );
    }
  }
}
