import 'dart:async';
import 'dart:convert';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/native_shell.dart';
import 'package:preconnect/tools/runtime_stub.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/runtime_web.dart';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:preconnect/tools/version_compare.dart';
import 'package:preconnect/api/dataset_sync.dart';
import 'package:preconnect/api/fcm.dart';
import 'package:preconnect/features/auth/data/oauth_exchange.dart';
import 'package:preconnect/features/auth/application/auth_bridge.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/api/auth.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/libsync/auth_service.dart';
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/api/mercure_service.dart';
import 'package:preconnect/pages/home.dart';
import 'package:preconnect/pages/notifications.dart';
import 'package:preconnect/pages/chat_pages.dart';
import 'package:preconnect/pages/login.dart';
import 'package:preconnect/pages/wifi_printer.dart';
import 'package:preconnect/pages/home_tab.dart';
import 'package:preconnect/pages/onboarding.dart';
import 'package:preconnect/pages/advising_helper.dart';
import 'package:preconnect/pages/campus_floors.dart';
import 'package:preconnect/pages/captive_wifi.dart';
import 'package:preconnect/pages/device_diagnostics.dart';
import 'package:preconnect/pages/settings.dart';
import 'package:preconnect/pages/shared_materials.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:preconnect/api/funding.dart';
import 'package:preconnect/pages/shared_widgets/map_shared.dart';
import 'package:preconnect/pages/devs.dart';
import 'package:preconnect/pages/whats_new.dart';
import 'package:preconnect/pages/wishlist.dart';
import 'package:preconnect/tools/app_navigator.dart';
import 'package:preconnect/tools/drafts.dart';
import 'package:preconnect/tools/last_screen.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/quiet_controller.dart';
import 'package:app_links/app_links.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/tools/wifi_http.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/store_actions.dart';
import 'package:preconnect/tools/shortcut_stub.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/shortcut_web.dart';
import 'package:url_launcher/url_launcher.dart';

class AppBootstrapState {
  const AppBootstrapState({
    required this.themeMode,
    required this.isLoggedIn,
    required this.canOpenOffline,
    required this.initialHomeTab,
  });

  final ThemeMode themeMode;
  final bool isLoggedIn;
  final bool canOpenOffline;
  final HomeTab initialHomeTab;
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, required this.bootstrapState});

  final AppBootstrapState bootstrapState;

  static Future<AppBootstrapState> bootstrap() async {
    if (kIsWeb && !isChromeRuntimeAvailable()) {
      final code = Uri.base.queryParameters['code'];
      if (code != null && code.trim().isNotEmpty) {
        try {
          final storedVerifier = await TokenStorage.instance.read(
            key: PreConnectStorageKeys.pkceVerifier,
          );
          await TokenStorage.instance.write(
            key: PreConnectStorageKeys.pkceVerifier,
            value: null,
          );
          await OAuthCodeExchange().exchangeAndPersist(
            code: code,
            verifier: storedVerifier,
          );
        } catch (_) {
        } finally {
          cleanUrlCodeParameter();
        }
      }
      final shortcut = Uri.base.queryParameters['shortcut'];
      if (shortcut != null && shortcut.trim().isNotEmpty) {
        await TokenStorage.instance.write(
          key: PreConnectStorageKeys.pendingShortcutAction,
          value: shortcut.trim(),
        );
      }
    }

    final prefs = AppStorage.instance;
    final savedTheme = await prefs.getString(StorageKeys.themeMode) ?? 'system';
    final initialHomeTab = _decodeHomeTab(
      await prefs.getString(StorageKeys.homeTab),
    );

    final hasToken =
        prefs.getBoolSync(PreConnectStorageKeys.cachedHasAuthSession) ?? false;

    final canOpenOffline = hasToken && _hasOfflineSnapshot();

    return AppBootstrapState(
      themeMode: _decodeTheme(savedTheme),
      isLoggedIn: hasToken,
      canOpenOffline: canOpenOffline,
      initialHomeTab: initialHomeTab,
    );
  }

  static AppBootstrapState bootstrapSync() {
    final prefs = AppStorage.instance;
    final savedTheme = prefs.getStringSync(StorageKeys.themeMode) ?? 'system';
    final initialHomeTab = _decodeHomeTab(
      prefs.getStringSync(StorageKeys.homeTab),
    );

    final hasToken =
        prefs.getBoolSync(PreConnectStorageKeys.cachedHasAuthSession) ?? false;
    final canOpenOffline = hasToken && _hasOfflineSnapshot();

    unawaited(NotificationsPage.preloadData());
    DatasetSync.instance.startLive();
    if (hasToken) {
      MercureService().connect();
    }

    return AppBootstrapState(
      themeMode: _decodeTheme(savedTheme),
      isLoggedIn: hasToken,
      canOpenOffline: canOpenOffline,
      initialHomeTab: initialHomeTab,
    );
  }

  static bool _hasOfflineSnapshot() {
    final prefs = AppStorage.instance;
    final studentId = (prefs.getStringSync(StorageKeys.studentId) ?? '').trim();
    final fullName = (prefs.getStringSync(StorageKeys.fullName) ?? '').trim();
    return studentId.isNotEmpty && fullName.isNotEmpty;
  }

  static Future<void> _warmStartupCaches({bool forceRefresh = false}) async {
    try {
      unawaited(HttpUtils.warmConnections());
      MercureService().connect();
      unawaited(fetchCampusMapData(forceRefresh: forceRefresh));
      unawaited(fetchTransportScheduleUrl(forceRefresh: forceRefresh));
      unawaited(FundingService.fetchStatus());
      unawaited(DevsPage.preload(forceRefresh: forceRefresh));
    } catch (_) {}
  }

  static Future<void> _refreshRemoteData() async {
    await Future.wait([
      HttpUtils.warmConnections(),
      FundingService.fetchStatus(),
      AppContent.refresh(),
      if (kIsWeb) DatasetSync.instance.checkManifest(),
    ]);
  }

  static void warmStartupCaches() {
    unawaited(_warmStartupCaches());
  }

  static bool _launchWarmed = false;

  static void _warmStartupCachesOnLaunch() {
    if (_launchWarmed) return;
    _launchWarmed = true;
    unawaited(_warmStartupCaches());
  }

  static Future<void> warmStartupCachesAsync({bool forceRefresh = false}) {
    return _warmStartupCaches(forceRefresh: forceRefresh);
  }

  static ThemeMode _decodeTheme(String raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static HomeTab _decodeHomeTab(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty || value == 'moreQuickAccess') return HomeTab.dashboard;
    try {
      return HomeTab.values.byName(value);
    } catch (_) {
      return HomeTab.dashboard;
    }
  }

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp>
    with WidgetsBindingObserver, RefreshBusState {
  late final ValueNotifier<ThemeMode> _themeMode;
  late final ThemeData _cachedLightTheme = _buildTheme(
    brightness: Brightness.light,
    scaffoldBackgroundColor: Colors.white,
    primary: AppPalette.primary,
    secondary: AppPalette.accent,
    foreground: Colors.black87,
  );
  late final ThemeData _cachedDarkTheme = _buildTheme(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: Colors.black,
    primary: AppPalette.primary,
    secondary: AppPalette.accent,
    foreground: Colors.white,
    surface: Colors.black,
    onSurface: Colors.white,
    dialogTheme: const DialogThemeData(backgroundColor: Colors.black),
  );
  final _RouteTrackingObserver _routeObserver = _RouteTrackingObserver();
  late bool _initialLoggedIn;
  late bool _canOpenOffline;
  late AppBootstrapState _resolvedBootstrapState;
  bool _appLockEnabled = false;
  bool _isUnlocked = true;
  bool _isUnlocking = false;
  DateTime? _lastPausedAt;

  WebExtensionSessionFlow? _webExtensionSessionFlow;
  StreamSubscription<WebExtensionSessionEvent>? _webSessionSub;
  WebExtensionShortcutBridge? _webShortcutBridge;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<Uri?>? _deepLinkSub;
  DateTime? _lastAppRefreshAt;
  bool _appRefreshInFlight = false;
  bool _logoutNavigationInFlight = false;

  @override
  void initState() {
    super.initState();
    _configurePresentationBridges();
    LastScreen.instance.pageFor = _savedPage;
    _resolvedBootstrapState = widget.bootstrapState;
    _initialLoggedIn = widget.bootstrapState.isLoggedIn;
    WhatsNew.signedInAtLaunch = _initialLoggedIn;
    _canOpenOffline = widget.bootstrapState.canOpenOffline;
    _themeMode = ValueNotifier<ThemeMode>(widget.bootstrapState.themeMode);
    WidgetsBinding.instance.addObserver(this);
    NativeShell.onShortcut = _consumePendingShortcutAction;
    if (!_initialLoggedIn) {
      unawaited(_bootstrapInBackground());
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(triggerAppRefresh());
      });
    }
    if (kIsWeb) {
      _webExtensionSessionFlow = WebExtensionSessionFlow();
      _webSessionSub = _webExtensionSessionFlow!.events.listen(
        _handleWebExtensionSessionEvent,
      );
      _webShortcutBridge = WebExtensionShortcutBridge(
        onShortcut: _handleShortcutAction,
      );
    } else {
      unawaited(_initializeAppLock());
      bindRefreshBus(_onRefreshSignal);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_supportsInAppUpdates) {
        unawaited(_maybeCheckForUpdates());
      }
      unawaited(_runDeferredStartupWork());
      if (_initialLoggedIn) MyApp._warmStartupCachesOnLaunch();
      unawaited(loadChatPages().catchError((Object _) {}));
    });
    unawaited(FCMService.instance.init());
    _connectivitySub = Connectivity().onConnectivityChanged.listen(
      _onConnectivityChanged,
    );
    unawaited(_autoSignInWifi());
    unawaited(AuthService().retryPendingSignOuts());
    if (!kIsWeb) {
      _initDeepLinkListener();
    }
  }

  void _configurePresentationBridges() {
    AuthUiBridge.configure(
      clearLoginArtifacts: LoginPage.clearSessionArtifacts,
      clearPrinterArtifacts: CampusPrinterPage.clearStoredState,
      completeLogout: _completeLogoutNavigation,
    );
    FCMService.instance.configureNavigation(
      openCaptiveWifi: () => _pushPage('wifi', const CaptiveWifiPage()),
      openUrl: (url) async {
        final uri = Uri.tryParse(url);
        if (uri != null) {
          final modes = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
              ? [LaunchMode.inAppBrowserView, LaunchMode.externalApplication]
              : [LaunchMode.externalApplication, LaunchMode.inAppBrowserView];
          for (final mode in modes) {
            try {
              if (await launchUrl(uri, mode: mode)) return;
            } catch (_) {}
          }
        }
        _pushPage('notifications', const NotificationsPage());
      },
      openNotifications: () =>
          _pushPage('notifications', const NotificationsPage()),
      openChat: (roomId) {
        if (ChatService.instance.isViewing(roomId)) return;
        _pushPage('chat:$roomId', ChatPageLoader(openRoomId: roomId));
      },
      openLostFound: (postId) => _pushPage(
        'lostfound:$postId',
        LostFoundPageLoader(focusPostId: postId.isEmpty ? null : postId),
      ),
    );
  }

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  void _initDeepLinkListener() {
    final appLinks = AppLinks();
    _deepLinkSub = appLinks.uriLinkStream.listen((uri) {
      unawaited(_handleIncomingDeepLink(uri));
    }, onError: (err) {});

    appLinks
        .getInitialLink()
        .then((uri) {
          if (uri != null) {
            unawaited(_handleIncomingDeepLink(uri));
          }
        })
        .catchError((_) {});
  }

  Future<void> _handleIncomingDeepLink(Uri uri) async {
    final isMatchingHost =
        uri.host == 'preconnect.app' || uri.host == 'callback';
    final isCallbackPath =
        uri.path.startsWith('/api/auth/callback') ||
        uri.path.startsWith('/auth/callback') ||
        uri.host == 'callback';
    final isValidScheme =
        uri.scheme == 'preconnect' ||
        uri.scheme == 'https' ||
        uri.scheme == 'http';

    if (!isValidScheme || !isMatchingHost || !isCallbackPath) return;
    if (!await LibSyncAuthService.instance.consumeOAuthState(
      uri.queryParameters['state'],
    )) {
      return;
    }
    if (!mounted) return;

    if (uri.queryParameters.containsKey('error')) {
      LibSyncAuthService.instance.failAuthentication(
        'Sign-in was cancelled or could not be completed. Try again.',
      );
      return;
    }

    final token = uri.queryParameters['google_access_token'];
    final refresh = uri.queryParameters['google_refresh_token'];
    final code = uri.queryParameters['code'];

    final Future<void>? authFuture = token != null && token.isNotEmpty
        ? LibSyncAuthService.instance.authenticateWithTokens(
            googleAccessToken: token,
            googleRefreshToken: refresh,
          )
        : code != null && code.isNotEmpty
        ? LibSyncAuthService.instance.authenticateWithCode(code)
        : null;

    if (authFuture != null) {
      unawaited(
        authFuture.then((_) {
          if (!mounted) return;
          _lastAppRefreshAt = null;
          unawaited(triggerAppRefresh(forceRefresh: true));
        }),
      );
    }
  }

  Future<void> _bootstrapInBackground() async {
    try {
      final next = await MyApp.bootstrap();
      if (!mounted) return;
      _resolvedBootstrapState = next;
      _initialLoggedIn = next.isLoggedIn;
      _canOpenOffline = next.canOpenOffline;
      _themeMode.value = next.themeMode;
      setState(() {});
      if (_initialLoggedIn) {
        unawaited(triggerAppRefresh());
      }
    } catch (_) {
      if (!mounted) return;
      _resolvedBootstrapState = const AppBootstrapState(
        themeMode: ThemeMode.system,
        isLoggedIn: false,
        canOpenOffline: false,
        initialHomeTab: HomeTab.dashboard,
      );
      _initialLoggedIn = false;
      _canOpenOffline = false;
      _themeMode.value = ThemeMode.system;
      setState(() {});
    }
  }

  Future<void> _setupQuickAccessShortcuts() async {
    try {
      await _consumePendingShortcutAction();
    } catch (_) {}
  }

  bool get _supportsInAppUpdates =>
      kReleaseMode &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _runDeferredStartupWork() async {
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    await _loadDeferredServices();
    unawaited(AppContent.refresh());
    unawaited(_dropRetiredCaches());
    unawaited(_setupQuickAccessShortcuts());
    if (_initialLoggedIn) {
      _validateSessionInBackground();
    }
  }

  Future<void> _loadDeferredServices() async {
    unawaited(
      Future<void>.value().then((_) {
        LibSyncAuthService.instance.initialize();
      }),
    );
  }

  Future<void> _dropRetiredCaches() async {
    const key = 'freelabs_json_v1';
    final storage = AppStorage.instance;
    if (await storage.containsKey(key)) await storage.remove(key);
  }

  Future<void> _shortcutQueue = Future<void>.value();

  Future<void> _consumePendingShortcutAction() =>
      _shortcutQueue = _shortcutQueue.then((_) => _takeShortcutAction());

  Future<void> _takeShortcutAction() async {
    final pendingAction = kIsWeb
        ? await TokenStorage.instance.read(
            key: PreConnectStorageKeys.pendingShortcutAction,
          )
        : await AppStorage.instance.getFreshString(
            PreConnectStorageKeys.pendingShortcutAction,
          );
    if (pendingAction == null || pendingAction.isEmpty) return;
    await _clearPendingShortcutAction();
    _handleShortcutAction(pendingAction);
  }

  Future<bool> _maybeCheckForUpdates() async {
    if (!_supportsInAppUpdates) return false;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final packageInfo = await PackageInfo.fromPlatform();
        final hour = DateTime.now().millisecondsSinceEpoch ~/ 3600000;
        final response = await HttpUtils.client
            .get(
              Uri.parse(
                'https://itunes.apple.com/lookup?bundleId=${packageInfo.packageName}&t=$hour',
              ),
            )
            .timeout(const Duration(seconds: 10));
        if (response.statusCode != 200) return false;
        final results = (jsonDecode(response.body) as Map)['results'];
        if (results is! List || results.isEmpty) return false;
        final store = results.first as Map;
        if (!isNewerVersion('${store['version'] ?? ''}', packageInfo.version)) {
          return false;
        }
        final system = (await DeviceInfoPlugin().iosInfo).systemVersion;
        if (isNewerVersion('${store['minimumOsVersion'] ?? ''}', system)) {
          return false;
        }
        final trackId = '${store['trackId'] ?? ''}';
        final appId = trackId.isEmpty ? ApiConfig.appStoreId : trackId;
        if (await StoreActions.openProductPage(appId)) return true;
        return await launchUrl(
          Uri.parse('${ApiConfig.appStoreBaseUrl}$appId'),
          mode: LaunchMode.externalApplication,
        );
      }

      final info = await StoreActions.checkForUpdate();
      final availability = (info['updateAvailability'] as num?)?.toInt();
      final installStatus = (info['installStatus'] as num?)?.toInt();

      if (installStatus == StoreUpdateStatus.downloaded ||
          availability == StoreUpdateStatus.inProgress) {
        await StoreActions.completeUpdate();
        return true;
      }

      if (availability == StoreUpdateStatus.available) {
        if (info['isFlexibleUpdateAllowed'] == true) {
          await StoreActions.startUpdate(immediate: false);
          StoreActions.updateEvents.listen((state) {
            if (state['status'] == StoreUpdateStatus.downloaded) {
              unawaited(StoreActions.completeUpdate());
            }
          });
          return true;
        }

        if (info['isImmediateUpdateAllowed'] == true) {
          final result = await StoreActions.startUpdate(immediate: true);
          return result == StoreUpdateStatus.success;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      DatasetSync.instance.startLive();
      if (_initialLoggedIn) {
        MercureService().connect();
      }
      unawaited(_consumePendingShortcutAction());
      unawaited(_autoSignInWifi());
      unawaited(_refreshAndUnlockIfNeeded());
      unawaited(QuietModeController.instance.refresh());
      unawaited(triggerAppRefresh(forceRefresh: true));
      unawaited(MyApp._refreshRemoteData());
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      Drafts.instance.flush();
      if (state == AppLifecycleState.paused) {
        MercureService().pause();
        DatasetSync.instance.stopLive();
        unawaited(ChatService.instance.pause());
      }
      if (_appLockEnabled && _isUnlocked && !_isUnlocking) {
        _lastPausedAt ??= DateTime.now();
      }
    }
  }

  void _onConnectivityChanged(List<ConnectivityResult> results) {
    final isOnline =
        results.isNotEmpty && results.any((r) => r != ConnectivityResult.none);
    unawaited(ChatService.instance.pause());
    if (results.contains(ConnectivityResult.wifi)) {
      unawaited(_autoSignInWifi());
    }
    if (isOnline) {
      ChatService.instance.retryNow();
      if (_initialLoggedIn) {
        MercureService().connect();
      }
      unawaited(triggerAppRefresh(forceRefresh: true));
    }
  }

  Future<void> _autoSignInWifi() async {
    if (await CaptiveWifiHttp.autoSignIn()) {
      showAppBanner('Connected to ${CaptiveLoginStore.defaultCampusSsid}.');
    }
  }

  Future<void> triggerAppRefresh({bool forceRefresh = false}) async {
    if (_appRefreshInFlight) return;
    final now = DateTime.now();
    if (_lastAppRefreshAt != null &&
        now.difference(_lastAppRefreshAt!) <
            Duration(seconds: forceRefresh ? 60 : 10)) {
      return;
    }
    _appRefreshInFlight = true;
    try {
      final connectivity = await Connectivity().checkConnectivity();
      final isOffline =
          connectivity.isEmpty ||
          connectivity.every((r) => r == ConnectivityResult.none);
      if (!isOffline) {
        _lastAppRefreshAt = now;
        if (forceRefresh) ApiClient().clearTransientCaches();
        final activeTab = HomeTabRegistry.activeTab.value;
        final activeReason = switch (activeTab) {
          HomeTab.studentSchedule => 'class_schedule',
          HomeTab.examSchedule => 'exam_schedule',
          HomeTab.profile => 'student_profile',
          HomeTab.dashboard => 'home_dashboard',
          HomeTab.degreeProgress => 'degree_progress',
          HomeTab.notifications => 'notifications',
          _ => 'home_dashboard',
        };
        RefreshBus.instance.notify(reason: activeReason);
        if (activeReason != 'home_dashboard') {
          RefreshBus.instance.notify(reason: 'home_dashboard');
        }
        unawaited(NotificationsPage.preloadData(forceRefresh: forceRefresh));
        if (await ChatService.isUser()) {
          unawaited(ChatService.instance.preload());
        }
      }
    } catch (_) {
    } finally {
      _appRefreshInFlight = false;
    }
  }

  @override
  void dispose() {
    MercureService().disconnect();
    DatasetSync.instance.stopLive();
    _connectivitySub?.cancel();
    _deepLinkSub?.cancel();
    _webSessionSub?.cancel();
    _webExtensionSessionFlow?.dispose();
    unawaited(_webShortcutBridge?.dispose());
    if (!kIsWeb) {
      unbindRefreshBus(_onRefreshSignal);
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _handleWebExtensionSessionEvent(WebExtensionSessionEvent event) {
    if (!mounted) return;
    if (event.type != WebExtensionSessionEventKind.logoutComplete) return;
    unawaited(_completeLogoutNavigation());
  }

  Future<void> _completeLogoutNavigation() async {
    if (!mounted || _logoutNavigationInFlight) return;
    _logoutNavigationInFlight = true;
    MercureService().disconnect();
    _initialLoggedIn = false;
    _canOpenOffline = false;
    _resolvedBootstrapState = const AppBootstrapState(
      themeMode: ThemeMode.system,
      isLoggedIn: false,
      canOpenOffline: false,
      initialHomeTab: HomeTab.dashboard,
    );

    final navigator = AppNavigator.key.currentState;
    if (navigator != null) {
      navigator.pushAndRemoveUntil(
        PageRouteBuilder<void>(
          pageBuilder: (context, animation, secondaryAnimation) =>
              const OnboardingPage(),
          transitionDuration: const Duration(milliseconds: 220),
          reverseTransitionDuration: const Duration(milliseconds: 160),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              ),
              child: child,
            );
          },
        ),
        (route) => false,
      );
    }

    await Future<void>.delayed(const Duration(milliseconds: 240));
    try {
      await AuthService().logout();
    } catch (error) {
      unawaited(AppLog.write('Sign-out cleanup failed: $error'));
    }
    if (mounted) {
      _themeMode.value = ThemeMode.system;
      setState(() {});
    }
    _logoutNavigationInFlight = false;
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    if (isRefreshingFrom('app_lock_settings_changed')) {
      unawaited(_refreshAndUnlockIfNeeded());
    }
    if (isRefreshingFrom('auth')) {
      unawaited(() async {
        final loggedIn = await AuthService().isLoggedIn();
        if (!mounted) return;
        if (!loggedIn) {
          await _completeLogoutNavigation();
        } else {
          setState(() {
            _initialLoggedIn = true;
            _canOpenOffline = true;
          });
        }
      }());
    }
    if (isRefreshingFromAny(<String>{
      'auth',
      'cache_cleared',
      'schedule',
      'class_schedule',
      'exam_schedule',
      'custom_schedules',
      'quiet_mode_settings_changed',
    })) {
      unawaited(QuietModeController.instance.refresh());
    }
  }

  void _handleShortcutAction(String action) {
    if (action == 'captive_wifi') {
      _pushPage('wifi', const CaptiveWifiPage());
      unawaited(_clearPendingShortcutAction());
      return;
    }
    if (action == PreConnectBrowserActionIds.shortcutAdvisingHelper ||
        action == 'advising_helper' ||
        action == 'advisingHelper') {
      _pushPage('advising', const AdvisingHelperPage());
      unawaited(_clearPendingShortcutAction());
      return;
    }
    final tab = _tabFromShortcutAction(action);
    if (tab == null) return;
    _openHomeTab(tab);
    unawaited(_clearPendingShortcutAction());
  }

  static void _pushPage(String id, Widget page) {
    void push() {
      final context = AppNavigator.key.currentContext;
      if (context == null) return;
      if (!id.contains(':') && LastScreen.instance.isOpen(id)) return;
      unawaited(LastScreen.open<void>(context, id, page));
    }

    if (AppNavigator.key.currentState != null) return push();
    WidgetsBinding.instance.addPostFrameCallback((_) => push());
  }

  static Widget? _savedPage(String name, String value) => switch (name) {
    'advising' => const AdvisingHelperPage(),
    'wifi' => const CaptiveWifiPage(),
    'notifications' => const NotificationsPage(),
    'settings' => const SettingsPage(),
    'diagnostics' when !kIsWeb => const DeviceDiagnosticsPage(),
    'materials' => const SharedMaterialsPage(),
    'map' when campusFloorsEnabled => CampusFloorsPage(
      room: value.isEmpty ? null : value,
    ),
    'chat' => const ChatPageLoader(),
    'room' => ChatRoomLoader.saved(value),
    'lostfound' => const LostFoundPageLoader(),
    'swap' => const SectionSwapPageLoader(),
    'wishlist' => const WishlistPage(),
    _ => null,
  };

  Future<void> _clearPendingShortcutAction() async {
    if (kIsWeb) {
      await TokenStorage.instance.write(
        key: PreConnectStorageKeys.pendingShortcutAction,
        value: null,
      );
      return;
    }
    await AppStorage.instance.remove(
      PreConnectStorageKeys.pendingShortcutAction,
    );
  }

  void _openHomeTab(HomeTab tab) {
    if (!_initialLoggedIn && !_canOpenOffline) return;
    HomePage.requestShortcutTab(tab);
    final navigator = AppNavigator.key.currentState;
    if (navigator != null) {
      navigator.pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => HomePage(initialTab: tab)),
        (route) => false,
      );
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppNavigator.key.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => HomePage(initialTab: tab)),
        (route) => false,
      );
    });
  }

  HomeTab? _tabFromShortcutAction(String action) {
    switch (action) {
      case PreConnectBrowserActionIds.shortcutCustomSchedule:
      case 'customSchedule':
      case 'custom_schedule':
        return HomeTab.personalSchedules;
      case PreConnectBrowserActionIds.shortcutProfile:
      case 'profile':
        return HomeTab.profile;
      case PreConnectBrowserActionIds.shortcutClasses:
      case 'classes':
        return HomeTab.studentSchedule;
      case PreConnectBrowserActionIds.shortcutExams:
      case 'exams':
        return HomeTab.examSchedule;
      case PreConnectBrowserActionIds.shortcutFriends:
      case 'friends':
        return HomeTab.friendSchedule;
      case PreConnectBrowserActionIds.shortcutShare:
      case 'share':
      case PreConnectBrowserActionIds.shortcutScan:
      case 'scan':
        return HomeTab.friendSchedule;
      case PreConnectBrowserActionIds.shortcutSeatStatus:
      case 'seatStatus':
      case 'seat_status':
        return HomeTab.seatStatus;
      case PreConnectBrowserActionIds.shortcutWishlist:
      case 'wishlist':
        return HomeTab.wishlist;
      case PreConnectBrowserActionIds.shortcutNotifications:
      case 'notifications':
        return HomeTab.notifications;
      case PreConnectBrowserActionIds.shortcutLibSync:
        return HomeTab.libSync;
      case 'chat':
        return HomeTab.chat;
      default:
        return null;
    }
  }

  Future<void> _initializeAppLock() async {
    final enabled = await AppLockService().isEnabled();
    if (!mounted) return;
    setState(() {
      _appLockEnabled = enabled;
      _isUnlocked = !enabled;
    });
    if (enabled) {
      await _unlockApp();
    }
  }

  Future<void> _refreshAndUnlockIfNeeded() async {
    final enabled = await AppLockService().isEnabled();
    if (!mounted) return;
    if (!enabled) {
      _lastPausedAt = null;
      if (_appLockEnabled || !_isUnlocked) {
        setState(() {
          _appLockEnabled = false;
          _isUnlocked = true;
        });
      }
      return;
    }
    if (!_appLockEnabled) {
      setState(() {
        _appLockEnabled = true;
      });
    }
    if (_lastPausedAt != null && _isUnlocked) {
      final elapsed = DateTime.now().difference(_lastPausedAt!);
      if (elapsed >= AppLockService.timeout) {
        setState(() {
          _isUnlocked = false;
        });
      }
    }
    _lastPausedAt = null;
    if (!_isUnlocked) {
      await _unlockApp();
    }
  }

  Future<void> _unlockApp() async {
    if (_isUnlocking) return;
    _isUnlocking = true;
    final unlocked = await AppLockService().authenticate();
    _isUnlocking = false;
    if (!mounted) return;
    setState(() {
      _isUnlocked = unlocked;
    });
  }

  Widget _buildLockLayer(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: AppPageScaffold(
        title: 'App Locked',
        subtitle: 'Security',
        showBack: false,
        body: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            const Gap(120),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: AppGlass.decorate(
                context,
                BoxDecoration(
                  color: AppPalette.card(context),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Column(
                children: [
                  AppIcon(
                    Icons.lock_outline_rounded,
                    size: 42,
                    color: AppPalette.textPrimary(context),
                  ),
                  const Gap(12),
                  Text(
                    'App Locked',
                    style: TextStyle(
                      color: AppPalette.textPrimary(context),
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const Gap(12),
                  Text(
                    'Use your system lock to continue',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppPalette.textSecondary(context),
                      fontSize: 12,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const Gap(12),
                  AppActionButton(
                    onPressed: _isUnlocking
                        ? null
                        : () {
                            unawaited(_unlockApp());
                          },
                    icon: Icons.fingerprint,
                    label: 'Unlock',
                    outlined: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _persistTheme(ThemeMode mode) async {
    final prefs = AppStorage.instance;
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await prefs.setString(StorageKeys.themeMode, value);
  }

  Future<void> _validateSessionInBackground() async {
    try {
      final signedIn = await AuthService().ensureSignedIn().timeout(
        const Duration(seconds: 10),
        onTimeout: () => true,
      );
      if (!signedIn && mounted) {
        _themeMode.value = ThemeMode.system;
        AppNavigator.key.currentState?.pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const OnboardingPage()),
          (route) => false,
        );
      }
    } catch (_) {}
  }

  ThemeData _buildTheme({
    required Brightness brightness,
    required Color scaffoldBackgroundColor,
    required Color primary,
    required Color secondary,
    required Color foreground,
    Color? surface,
    Color? onSurface,
    DialogThemeData? dialogTheme,
  }) {
    final colorScheme = brightness == Brightness.dark
        ? ColorScheme.dark(
            primary: primary,
            secondary: secondary,
            surface: surface ?? Colors.black,
            onSurface: onSurface ?? Colors.white,
          )
        : ColorScheme.light(primary: primary, secondary: secondary);
    final glass = AppGlass.enabled;
    final dark = brightness == Brightness.dark;
    final glassSurface = AppPalette.surfaceFor(dark);
    final glassFill = AppPalette.raisedFor(dark);
    final glassRim = AppPalette.borderFor(dark);
    final glassSolid = dark
        ? const Color(0xF21C1C1E)
        : Colors.white.withValues(alpha: 0.95);
    return ThemeData(
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackgroundColor,
      dialogTheme: glass
          ? (dialogTheme ?? const DialogThemeData()).copyWith(
              surfaceTintColor: Colors.transparent,
              backgroundColor: glassSolid,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
                side: BorderSide(color: glassRim),
              ),
            )
          : dialogTheme,
      useMaterial3: true,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      cardTheme: glass
          ? CardThemeData(
              color: glassSurface,
              elevation: 0,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: glassRim),
              ),
            )
          : null,
      chipTheme: glass
          ? ChipThemeData(
              backgroundColor: glassFill,
              selectedColor: primary.withValues(alpha: 0.16),
              secondarySelectedColor: primary.withValues(alpha: 0.16),
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              pressElevation: 0,
              side: BorderSide(color: glassRim),
              shape: const StadiumBorder(),
            )
          : null,
      popupMenuTheme: glass
          ? PopupMenuThemeData(
              color: glassSolid,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: glassRim),
              ),
            )
          : null,
      menuTheme: glass
          ? MenuThemeData(
              style: MenuStyle(
                backgroundColor: WidgetStatePropertyAll(glassSolid),
                surfaceTintColor: const WidgetStatePropertyAll(
                  Colors.transparent,
                ),
                elevation: const WidgetStatePropertyAll(0),
                shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: glassRim),
                  ),
                ),
              ),
            )
          : null,
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: glassSurface),
      tooltipTheme: glass
          ? TooltipThemeData(
              decoration: ShapeDecoration(
                color: dark ? const Color(0xE62C2C2E) : const Color(0xE61C1C1E),
                shape: StadiumBorder(
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                ),
              ),
              textStyle: const TextStyle(color: Colors.white, fontSize: 12),
            )
          : null,
      dividerTheme: glass
          ? DividerThemeData(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.07),
              thickness: 0.5,
              space: 1,
            )
          : null,
      progressIndicatorTheme: glass
          ? ProgressIndicatorThemeData(
              color: primary,
              linearTrackColor: primary.withValues(alpha: 0.12),
              circularTrackColor: Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            )
          : null,
      listTileTheme: glass
          ? const ListTileThemeData(tileColor: Colors.transparent)
          : null,
      filledButtonTheme: glass
          ? FilledButtonThemeData(
              style: FilledButton.styleFrom(
                elevation: 0,
                surfaceTintColor: Colors.transparent,
                shape: const StadiumBorder(),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
              ),
            )
          : null,
      elevatedButtonTheme: glass
          ? ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: glassFill,
                elevation: 0,
                surfaceTintColor: Colors.transparent,
                side: BorderSide(color: glassRim),
                shape: const StadiumBorder(),
              ),
            )
          : null,
      checkboxTheme: glass
          ? CheckboxThemeData(
              shape: const CircleBorder(),
              side: BorderSide(color: glassRim, width: 1.5),
            )
          : null,
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: brightness == Brightness.dark
              ? Colors.white
              : primary,
          disabledForegroundColor:
              (brightness == Brightness.dark ? Colors.white : primary)
                  .withValues(alpha: 0.45),
          splashFactory: NoSplash.splashFactory,
          overlayColor: Colors.transparent,
          enableFeedback: false,
          backgroundColor: AppGlass.enabled ? glassFill : null,
          elevation: AppGlass.enabled ? 0 : null,
          surfaceTintColor: Colors.transparent,
          side: BorderSide(
            color: AppGlass.enabled
                ? glassRim
                : (dark ? Colors.white : primary).withValues(alpha: 0.30),
          ),
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kControlRadius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: brightness == Brightness.dark
              ? Colors.white
              : primary,
          splashFactory: NoSplash.splashFactory,
          overlayColor: Colors.transparent,
          enableFeedback: false,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kControlRadius),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeMode,
      builder: (context, mode, _) {
        return ThemeController(
          notifier: _themeMode,
          onChanged: _persistTheme,
          child: MaterialApp(
            title: 'PreConnect',
            debugShowCheckedModeBanner: false,
            theme: _cachedLightTheme,
            darkTheme: _cachedDarkTheme,
            themeMode: mode,
            themeAnimationDuration: const Duration(milliseconds: 140),
            themeAnimationCurve: Curves.easeOutCubic,
            scrollBehavior: const _SmoothScrollBehavior(),
            navigatorKey: AppNavigator.key,
            navigatorObservers: [
              _routeObserver,
              NativeShell.observer,
              LastScreen.instance,
            ],
            builder: (context, child) {
              final overlayStyle = AppPalette.overlayStyle(context);
              final content = Stack(
                children: [
                  AppKeyboardDismiss(child: child ?? const SizedBox.shrink()),
                  if (_appLockEnabled &&
                      !_isUnlocked &&
                      !_routeObserver.isBypassedRoute)
                    Positioned.fill(child: _buildLockLayer(context)),
                ],
              );
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: overlayStyle,
                child: ValueListenableBuilder(
                  valueListenable: HomeCardPreferences.decorationNotifier,
                  builder: (context, decorationsEnabled, _) => Stack(
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: AppPalette.backdrop(
                            context,
                            decorated: decorationsEnabled,
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: ColoredBox(
                          color: Theme.of(context).scaffoldBackgroundColor,
                          child: content,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },

            home: (_initialLoggedIn || _canOpenOffline)
                ? HomePage(initialTab: _resolvedBootstrapState.initialHomeTab)
                : const OnboardingPage(),
          ),
        );
      },
    );
  }
}

class _RouteTrackingObserver extends NavigatorObserver {
  Route<dynamic>? _currentRoute;

  bool get isBypassedRoute {
    return _currentRoute?.settings.name == '/secure_access' &&
        _currentRoute?.settings.arguments ==
            PreConnectRouteTokens.privateAccess;
  }

  void _update(Route<dynamic>? route) {
    _currentRoute = route;
  }

  void _clearShell(Route<dynamic>? route) {
    if (route is PageRoute) NativeShell.clear();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _clearShell(route);
    _update(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _clearShell(route);
    _update(previousRoute);
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _clearShell(newRoute);
    _update(newRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _update(previousRoute);
    super.didRemove(route, previousRoute);
  }
}

class ThemeController extends InheritedWidget {
  const ThemeController({
    super.key,
    required this.notifier,
    required this.onChanged,
    required super.child,
  });

  final ValueNotifier<ThemeMode> notifier;
  final Future<void> Function(ThemeMode mode) onChanged;

  static ValueNotifier<ThemeMode> of(BuildContext context) {
    final ThemeController? controller = context
        .dependOnInheritedWidgetOfExactType<ThemeController>();
    return controller!.notifier;
  }

  static Future<void> setTheme(BuildContext context, ThemeMode mode) async {
    final ThemeController? controller = context
        .dependOnInheritedWidgetOfExactType<ThemeController>();
    if (controller == null) return;
    controller.notifier.value = mode;
    unawaited(controller.onChanged(mode));
  }

  @override
  bool updateShouldNotify(ThemeController oldWidget) {
    return notifier != oldWidget.notifier;
  }
}

class _SmoothScrollBehavior extends ScrollBehavior {
  const _SmoothScrollBehavior();

  @override
  ScrollViewKeyboardDismissBehavior getKeyboardDismissBehavior(
    BuildContext context,
  ) => ScrollViewKeyboardDismissBehavior.onDrag;
}
