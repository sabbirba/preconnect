import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:preconnect/api/api_config.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:preconnect/tools/http/http_utils.dart';

import 'package:flutter/foundation.dart'
    show
        ValueNotifier,
        defaultTargetPlatform,
        kIsWeb,
        kReleaseMode,
        TargetPlatform;

import 'package:local_auth/local_auth.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:home_widget/home_widget.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/platform_stub.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/storage_web.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:preconnect/tools/store_actions.dart';

class TokenPersistenceException implements Exception {
  TokenPersistenceException(this.message);
  final String message;

  @override
  String toString() => 'TokenPersistenceException: $message';
}

class TokenStorage {
  TokenStorage();

  static final TokenStorage instance = TokenStorage();
  static const String _cachedHasSessionKey =
      PreConnectStorageKeys.cachedHasAuthSession;

  static const Set<String> _sensitiveKeys = {
    PreConnectStorageKeys.accessToken,
    PreConnectStorageKeys.refreshToken,
    PreConnectStorageKeys.idToken,
    PreConnectStorageKeys.chatToken,
    PreConnectStorageKeys.pendingSignOuts,
    'wifi_captive_password',
    'wifi_captive_session_token',
    'wifi_captive_psession_id',
    'libsync_cookies',
    'libsync_google_refresh_token',
    'libsync_profile',
    'libsync_oauth_state',
    PreConnectStorageKeys.pkceVerifier,
  };

  static const _secureStorage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
    mOptions: MacOsOptions(usesDataProtectionKeychain: kReleaseMode),
  );

  Future<String?> read({required String key}) async {
    if (kIsWeb) {
      try {
        return await webExtensionStorageGet(key);
      } catch (error) {
        throw TokenPersistenceException(
          'Failed to read browser storage for "$key" '
          '(${error.runtimeType}).',
        );
      }
    }

    if (_sensitiveKeys.contains(key)) return _readSecureValue(key);

    final value = await AppStorage.instance.getString(key);
    if (value == null || value.isEmpty) return null;
    return value;
  }

  Future<void> write({required String key, String? value}) async {
    if (kIsWeb) {
      try {
        await webExtensionStorageSet(key, value);
      } catch (error) {
        throw TokenPersistenceException(
          'Failed to write browser storage for "$key" '
          '(${error.runtimeType}).',
        );
      }
      await _updateCachedSessionFlagForKey(key, value);
      return;
    }

    if (_sensitiveKeys.contains(key)) {
      await _writeSecureValue(key, value);
    } else {
      if (value == null || value.isEmpty) {
        await AppStorage.instance.remove(key);
      } else {
        await AppStorage.instance.setString(key, value);
      }
    }

    await _updateCachedSessionFlagForKey(key, value);
  }

  Future<void> deleteAll() async {
    await Future.wait([
      for (final key in _sensitiveKeys)
        if (key != PreConnectStorageKeys.pendingSignOuts)
          kIsWeb
              ? AppStorage.instance.remove(key)
              : _writeSecureValue(key, null),
    ]);

    await AppStorage.instance.setBool(_cachedHasSessionKey, false);
    unawaited(
      AppLog.write('Auth Session: Tokens cleared and session invalidated'),
    );
  }

  Future<void> _updateCachedSessionFlagForKey(String key, String? value) async {
    if (key != PreConnectStorageKeys.accessToken) return;
    final hasValue = value != null && value.isNotEmpty;
    await AppStorage.instance.setBool(_cachedHasSessionKey, hasValue);
  }

  Future<String?> _readSecureValue(String key) async {
    try {
      final value = await _secureStorage.read(key: key);
      if (value == null || value.isEmpty) return null;
      return value;
    } catch (e) {
      throw TokenPersistenceException(
        'Failed to read secure storage for "$key" (${e.runtimeType}).',
      );
    }
  }

  Future<void> _writeSecureValue(String key, String? value) async {
    try {
      if (value == null || value.isEmpty) {
        await _secureStorage.delete(key: key);
      } else {
        await _secureStorage.write(key: key, value: value);
      }
    } catch (e) {
      throw TokenPersistenceException(
        'Failed to persist secure storage for "$key" (${e.runtimeType}).',
      );
    }
  }
}

const Map<String, String> imageRequestHeaders = <String, String>{
  'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/125.0 Safari/537.36',
};

Future<Map<String, String>> imageHeadersFor(Uri uri) async {
  final headers = {...imageRequestHeaders};
  if (uri.host != 'connect.bracu.ac.bd') return headers;
  final storage = TokenStorage.instance;
  final token = await storage.read(key: PreConnectStorageKeys.accessToken);
  if (token != null && token.isNotEmpty) {
    headers['Authorization'] = 'Bearer $token';
  }
  final idToken = await storage.read(key: PreConnectStorageKeys.idToken);
  if (idToken != null && idToken.isNotEmpty) headers['X-ID-Token'] = idToken;
  return headers;
}

const String kPreConnectUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Mobile) '
    'AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/120.0.0.0 Mobile Safari/537.36 PreConnect';

class CaptiveLoginCredentials {
  const CaptiveLoginCredentials({required this.password});

  final String password;
}

class CaptiveLoginStore {
  CaptiveLoginStore._();

  static final CaptiveLoginStore instance = CaptiveLoginStore._();
  static const String defaultCampusSsid = 'Student-WiFi';
  static const String _passwordKey = 'wifi_captive_password';

  static bool isCampusSsid(String? ssid) => ssid == defaultCampusSsid;

  static bool mayBeCampusSsid(String? ssid) =>
      ssid == null || isCampusSsid(ssid);

  static bool mayAutoLogin(String? ssid, {required bool captive}) =>
      isCampusSsid(ssid) || (ssid == null && captive);

  final TokenStorage _storage = TokenStorage.instance;

  Future<CaptiveLoginCredentials?> read() async {
    final password = await _storage.read(key: _passwordKey) ?? '';
    if (password.isEmpty) return null;
    return CaptiveLoginCredentials(password: password);
  }

  Future<void> save({required String password}) async {
    await _storage.write(key: _passwordKey, value: password);
    await publishTileReady();
  }

  static const String tileReadyKey = 'wifi_tile_ready';

  Future<void> publishTileReady() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final saved = (await read()) != null;
      await HomeWidget.saveWidgetData<bool>(tileReadyKey, saved);
    } catch (error) {
      unawaited(AppLog.write('Wi-Fi tile flag failed: $error'));
    }
  }

  static const String _lastPortalUrlKey = 'wifi_captive_last_portal_url';
  static const String _successUrlKey = 'wifi_captive_success_url';
  static const String _lastLoginAtKey = 'wifi_captive_last_login_at';
  static const String _sessionTokenKey = 'wifi_captive_session_token';
  static const String _psessionIdKey = 'wifi_captive_psession_id';
  static const String _validPeriodKey = 'wifi_captive_valid_period';
  static const String _remainTimeKey = 'wifi_captive_remain_time';

  Future<String?> readLastPortalUrl() {
    return _storage.read(key: _lastPortalUrlKey);
  }

  Future<void> saveLastPortalUrl(String url) async {
    await _storage.write(key: _lastPortalUrlKey, value: url);
  }

  Future<String?> readSuccessUrl() {
    return _storage.read(key: _successUrlKey);
  }

  Future<void> saveSuccessUrl(String url) async {
    await _storage.write(key: _successUrlKey, value: url);
  }

  Future<String?> readSessionToken() {
    return _storage.read(key: _sessionTokenKey);
  }

  Future<void> saveSessionToken(String token) async {
    await _storage.write(key: _sessionTokenKey, value: token);
  }

  Future<String?> readPSessionId() {
    return _storage.read(key: _psessionIdKey);
  }

  Future<void> savePSessionId(String id) async {
    await _storage.write(key: _psessionIdKey, value: id);
  }

  Future<String?> readValidPeriod() {
    return _storage.read(key: _validPeriodKey);
  }

  Future<void> saveValidPeriod(String period) async {
    await _storage.write(key: _validPeriodKey, value: period);
  }

  Future<String?> readRemainTime() {
    return _storage.read(key: _remainTimeKey);
  }

  Future<void> saveRemainTime(String time) async {
    await _storage.write(key: _remainTimeKey, value: time);
  }

  Future<int?> readLastLoginAt() async {
    final raw = await _storage.read(key: _lastLoginAtKey);
    return raw != null ? int.tryParse(raw) : null;
  }

  Future<void> saveLastLoginAt(int timestamp) async {
    await _storage.write(key: _lastLoginAtKey, value: timestamp.toString());
  }

  Future<void> clear() async {
    await _storage.write(key: _passwordKey, value: null);
    await _storage.write(key: _lastPortalUrlKey, value: null);
    await _storage.write(key: _successUrlKey, value: null);
    await _storage.write(key: _lastLoginAtKey, value: null);
    await _storage.write(key: _sessionTokenKey, value: null);
    await _storage.write(key: _psessionIdKey, value: null);
    await _storage.write(key: _validPeriodKey, value: null);
    await _storage.write(key: _remainTimeKey, value: null);
    await publishTileReady();
  }
}

class CoursePinStore {
  static String _key(String scope) => PreConnectPushConfig.coursePinsKey(scope);

  static List<String> _normalize(Iterable<Object?> values) => {
    for (final value in values)
      if ('$value'.trim().toUpperCase() case final code when code.isNotEmpty)
        code,
  }.toList()..sort();

  static Future<Set<String>> load(String scope) async {
    final values = <Object?>[
      ...?await AppStorage.instance.getStringList(_key(scope)),
      if (kIsWeb) ...await _loadMirroredWebExtensionPins(scope),
    ];
    final pins = _normalize(values).toSet();
    if (kIsWeb && pins.isNotEmpty) await save(scope, pins);
    return pins;
  }

  static Future<void> save(String scope, Set<String> pins) async {
    final values = _normalize(pins);
    await AppStorage.instance.setStringList(_key(scope), values);
    if (kIsWeb) {
      await webExtensionStorageSet(_key(scope), jsonEncode(values));
    }
  }

  static Future<List<Object?>> _loadMirroredWebExtensionPins(
    String scope,
  ) async {
    final raw = await webExtensionStorageGet(_key(scope));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : const [];
    } catch (_) {
      return const [];
    }
  }
}

class HomeCardPreferences {
  HomeCardPreferences._();

  static final decorationNotifier = ValueNotifier(true);

  static const String newIdCardKey = 'profile_new_id_card';

  static final newIdCardNotifier = ValueNotifier(_storedNewIdCard());

  static bool _storedNewIdCard() {
    try {
      return AppStorage.instance.getBoolSync(newIdCardKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setNewIdCard(bool value) async {
    newIdCardNotifier.value = value;
    await AppStorage.instance.setBool(newIdCardKey, value);
  }

  static const String cardNumberKey = 'profile_card_number';

  static final cardNumberNotifier = ValueNotifier<int?>(_storedCardNumber());

  static int? _storedCardNumber() {
    try {
      return AppStorage.instance.getIntSync(cardNumberKey);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setCardNumber(int? value) async {
    cardNumberNotifier.value = value;
    if (value == null) {
      await AppStorage.instance.remove(cardNumberKey);
    } else {
      await AppStorage.instance.setInt(cardNumberKey, value);
    }
  }

  static const String cardStudentIdKey = 'profile_card_student_id';

  static final cardStudentIdNotifier = ValueNotifier<String?>(
    _storedCardStudentId(),
  );

  static String? _storedCardStudentId() {
    try {
      final value = AppStorage.instance.getStringSync(cardStudentIdKey)?.trim();
      return value == null || value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  static Future<String> loginStudentId() async {
    final storage = AppStorage.instance;
    final card = (await storage.getString(cardStudentIdKey) ?? '').trim();
    if (card.isNotEmpty) return card;
    return (await storage.getString(StorageKeys.studentId) ?? '').trim();
  }

  static Future<void> saveLoginStudentId(String value) async {
    final account =
        (await AppStorage.instance.getString(StorageKeys.studentId) ?? '')
            .trim();
    await setCardStudentId(value.isEmpty || value == account ? null : value);
  }

  static Future<void> setCardStudentId(String? value) async {
    cardStudentIdNotifier.value = value;
    if (value == null) {
      await AppStorage.instance.remove(cardStudentIdKey);
    } else {
      await AppStorage.instance.setString(cardStudentIdKey, value);
    }
  }

  static const String showQuickAccessSectionKey =
      'home_show_quick_access_section';
  static const String showRamadanCardKey = 'home_show_ramadan_card';
  static const String showExamCountdownCardKey =
      'home_show_exam_countdown_card';
  static const String showTodayScheduleKey = 'home_show_today_schedule';
  static const String showDecorationsKey = 'home_show_decorations';

  static const String showCampusMapContactsKey =
      'home_show_campus_map_contacts';
  static const String showNotificationsIconKey = 'home_show_notifications_icon';
  static const String showFundingSectionKey = 'home_show_funding_section';

  static const HomeCardVisibility defaults = HomeCardVisibility(
    showQuickAccessSection: true,
    showRamadanCard: true,
    showExamCountdownCard: true,
    showDecorations: true,
    showTodaySchedule: true,
    showCampusMapContacts: true,
    showNotificationsIcon: true,
    showFundingSection: true,
  );

  static Future<HomeCardVisibility> load() async {
    return loadSync();
  }

  static HomeCardVisibility loadSync() {
    try {
      final bool showDecorations =
          AppStorage.instance.getBoolSync(showDecorationsKey) ?? true;
      final bool showCampusMapContacts =
          AppStorage.instance.getBoolSync(showCampusMapContactsKey) ?? true;
      final bool showNotificationsIcon =
          AppStorage.instance.getBoolSync(showNotificationsIconKey) ?? true;

      if (decorationNotifier.value != showDecorations) {
        scheduleMicrotask(() {
          decorationNotifier.value = showDecorations;
        });
      }

      return HomeCardVisibility(
        showQuickAccessSection:
            AppStorage.instance.getBoolSync(showQuickAccessSectionKey) ?? true,
        showDecorations: showDecorations,
        showRamadanCard:
            AppStorage.instance.getBoolSync(showRamadanCardKey) ?? true,
        showExamCountdownCard:
            AppStorage.instance.getBoolSync(showExamCountdownCardKey) ?? true,
        showTodaySchedule:
            AppStorage.instance.getBoolSync(showTodayScheduleKey) ?? true,
        showCampusMapContacts: showCampusMapContacts,
        showNotificationsIcon: showNotificationsIcon,
        showFundingSection:
            AppStorage.instance.getBoolSync(showFundingSectionKey) ?? true,
      );
    } catch (_) {
      return defaults;
    }
  }

  static Future<void> setShowRamadanCard(bool value) {
    return AppStorage.instance.setBool(showRamadanCardKey, value);
  }

  static Future<void> setShowDecorations(bool value) async {
    decorationNotifier.value = value;
    await AppStorage.instance.setBool(showDecorationsKey, value);
  }

  static Future<void> setShowExamCountdownCard(bool value) {
    return AppStorage.instance.setBool(showExamCountdownCardKey, value);
  }

  static Future<void> setShowQuickAccessSection(bool value) {
    return AppStorage.instance.setBool(showQuickAccessSectionKey, value);
  }

  static Future<void> setShowTodaySchedule(bool value) {
    return AppStorage.instance.setBool(showTodayScheduleKey, value);
  }

  static Future<void> setShowCampusMapContacts(bool value) {
    return AppStorage.instance.setBool(showCampusMapContactsKey, value);
  }

  static Future<void> setShowNotificationsIcon(bool value) {
    return AppStorage.instance.setBool(showNotificationsIconKey, value);
  }

  static Future<void> setShowFundingSection(bool value) {
    return AppStorage.instance.setBool(showFundingSectionKey, value);
  }
}

class HomeCardVisibility {
  const HomeCardVisibility({
    required this.showQuickAccessSection,
    required this.showRamadanCard,
    required this.showDecorations,
    required this.showExamCountdownCard,
    required this.showTodaySchedule,
    required this.showCampusMapContacts,
    required this.showNotificationsIcon,
    required this.showFundingSection,
  });

  final bool showDecorations;
  final bool showQuickAccessSection;
  final bool showRamadanCard;
  final bool showExamCountdownCard;
  final bool showTodaySchedule;
  final bool showCampusMapContacts;
  final bool showNotificationsIcon;
  final bool showFundingSection;
}

class InAppReviewPrompt {
  InAppReviewPrompt._();

  static bool _hasPromptedThisSession = false;

  static Future<void> requestAfterThreeDays() async {
    if (kIsWeb) return;
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    if (_hasPromptedThisSession) return;
    _hasPromptedThisSession = true;

    await _requestAvailableReview();
  }

  static Future<bool> _requestAvailableReview() async {
    try {
      final available = await StoreActions.isReviewAvailable();
      if (!available) return false;
      return await StoreActions.requestReview();
    } catch (_) {
      return false;
    }
  }

  static Future<void> rate() async {
    await _openStoreListing();
  }

  static Future<bool> _launchExternal(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _openStoreListing({String? iosAppStoreId}) async {
    try {
      if (kIsWeb) {
        final playStoreUri = Uri.parse(ApiConfig.playStoreUrl);
        if (await _launchExternal(playStoreUri)) return true;
        return await launchUrl(playStoreUri, mode: LaunchMode.platformDefault);
      }

      final isApple =
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS;
      if (isApple) {
        var appStoreId = (iosAppStoreId ?? '').trim();
        if (appStoreId.isEmpty) {
          appStoreId = ApiConfig.appStoreId;
        }

        if (appStoreId.isNotEmpty) {
          final nativeUri = Uri.parse(
            'itms-apps://itunes.apple.com/app/id$appStoreId?action=write-review',
          );
          if (await _launchExternal(nativeUri)) return true;

          final webUri = Uri.parse(
            'https://apps.apple.com/app/id$appStoreId?action=write-review',
          );
          if (await _launchExternal(webUri)) return true;
        }

        final fallbackUri = Uri.parse(ApiConfig.appStoreUrl);
        if (await _launchExternal(fallbackUri)) return true;
        return await launchUrl(fallbackUri, mode: LaunchMode.platformDefault);
      }

      var packageName = ApiConfig.androidPackageName;
      try {
        final packageInfo = await PackageInfo.fromPlatform();
        if (packageInfo.packageName.isNotEmpty) {
          packageName = packageInfo.packageName;
        }
      } catch (_) {}

      final marketUri = Uri.parse('market://details?id=$packageName');
      if (await _launchExternal(marketUri)) return true;

      final playStoreUri = Uri.parse(
        '${ApiConfig.playStoreBaseUrl}$packageName',
      );
      if (await _launchExternal(playStoreUri)) return true;
      return await launchUrl(playStoreUri, mode: LaunchMode.platformDefault);
    } catch (_) {
      return false;
    }
  }
}

class PlatformPermissions {
  const PlatformPermissions._();

  static Future<bool> requestScannerCameraPermission() async {
    if (kIsWeb) return true;
    if (defaultTargetPlatform == TargetPlatform.macOS) return true;

    final status = await Permission.camera.status;
    final requested = status.isGranted
        ? status
        : await Permission.camera.request();
    return requested.isGranted;
  }
}

class AppLockService {
  static const String _prefsKey = 'app_lock_enabled';
  static const Duration timeout = Duration(minutes: 1);
  final LocalAuthentication _auth = LocalAuthentication();

  Future<bool> isEnabled() async {
    return await AppStorage.instance.getBool(_prefsKey) ?? false;
  }

  Future<void> setEnabled(bool value) async {
    await AppStorage.instance.setBool(_prefsKey, value);
  }

  Future<bool> authenticate({String reason = ''}) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason.isEmpty
            ? 'Authenticate to unlock PreConnect'
            : reason,
        biometricOnly: false,
        sensitiveTransaction: true,
        persistAcrossBackgrounding: false,
      );
    } catch (_) {
      return false;
    }
  }

  Future<bool> hasDeviceLock() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<bool> unlockSensitive(String reason) async {
    if (kIsWeb) return true;
    return await hasDeviceLock() && await authenticate(reason: reason);
  }

  Future<bool> isBiometricAvailable() async {
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final isSupported = await _auth.isDeviceSupported();
      if (!canCheck && !isSupported) return false;

      final available = await _auth.getAvailableBiometrics();
      return available.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometricOnly({String reason = ''}) async {
    try {
      if (!await isBiometricAvailable()) return false;
      return await _auth.authenticate(
        localizedReason: reason.isEmpty
            ? 'Authenticate to unlock PreConnect'
            : reason,
        biometricOnly: true,
        sensitiveTransaction: true,
        persistAcrossBackgrounding: false,
      );
    } catch (_) {
      return false;
    }
  }
}

Future<bool> looksLikeImageFile(File file) async {
  try {
    final raf = await file.open();
    final header = await raf.read(12);
    await raf.close();
    if (header.length >= 3 &&
        header[0] == 0xFF &&
        header[1] == 0xD8 &&
        header[2] == 0xFF) {
      return true;
    }
    if (header.length >= 4 &&
        header[0] == 0x89 &&
        header[1] == 0x50 &&
        header[2] == 0x4E &&
        header[3] == 0x47) {
      return true;
    }
    if (header.length >= 3 &&
        header[0] == 0x47 &&
        header[1] == 0x49 &&
        header[2] == 0x46) {
      return true;
    }
    if (header.length >= 2 && header[0] == 0x42 && header[1] == 0x4D) {
      return true;
    }
    if (header.length >= 12 &&
        header[0] == 0x52 &&
        header[1] == 0x49 &&
        header[2] == 0x46 &&
        header[3] == 0x46 &&
        header[8] == 0x57 &&
        header[9] == 0x45 &&
        header[10] == 0x42 &&
        header[11] == 0x50) {
      return true;
    }
    return false;
  } catch (_) {
    return false;
  }
}

class ProfileImageCache {
  ProfileImageCache._();
  static final instance = ProfileImageCache._();

  static const _cacheKey = 'profile_image_cache';
  static final Map<String, File> _memCache = <String, File>{};

  final CacheManager _cacheManager = CacheManager(
    Config(
      _cacheKey,
      repo: kIsWeb
          ? NonStoringObjectProvider()
          : JsonCacheInfoRepository(databaseName: _cacheKey),
      stalePeriod: const Duration(days: 90),
      maxNrOfCacheObjects: 50,
      fileService: HttpFileService(
        httpClient: kIsWeb ? null : HttpUtils.client,
      ),
    ),
  );

  File? getFromMemory(String? photoUrl) {
    if (photoUrl == null || photoUrl.isEmpty) return null;
    return _memCache[photoUrl];
  }

  Future<File?> getProfileImage(String? photoUrl) async {
    if (photoUrl == null || photoUrl.isEmpty) return null;

    final mem = _memCache[photoUrl];
    if (mem != null) return mem;

    try {
      final cached = await _cacheManager.getFileFromCache(photoUrl);
      if (cached != null && await looksLikeImageFile(cached.file)) {
        _memCache[photoUrl] = cached.file;
        return cached.file;
      }
    } catch (_) {}

    try {
      final uri = Uri.parse(photoUrl);
      final headers = await imageHeadersFor(uri);
      final fileInfo = await _cacheManager.downloadFile(
        photoUrl,
        authHeaders: headers,
      );
      if (await looksLikeImageFile(fileInfo.file)) {
        _memCache[photoUrl] = fileInfo.file;
        return fileInfo.file;
      }
    } catch (_) {}

    return null;
  }

  void invalidate() {
    _memCache.clear();
  }

  Future<void> clear() async {
    _memCache.clear();
    await _cacheManager.emptyCache();
  }
}
