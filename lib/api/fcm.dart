import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/tools/app_paths.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/html_text.dart';
import 'package:preconnect/tools/notification_text.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/api/dataset_sync.dart';
import 'package:preconnect/features/notifications/data/device_registry.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/tools/push_stub.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/push_web.dart';
import 'package:preconnect/tools/runtime_stub.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/runtime_web.dart';
import 'package:url_launcher/url_launcher.dart';

@pragma('vm:entry-point')
class FCMService {
  FCMService._internal();
  static final FCMService _instance = FCMService._internal();
  factory FCMService() => _instance;
  static FCMService get instance => _instance;

  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static const MethodChannel _push = MethodChannel('preconnect/push');
  static String? _cachedToken;
  static String? _topicsToken;
  static Future<Set<String>>? _topics;
  void Function()? _openCaptiveWifi;
  Future<void> Function(String url)? _openUrl;
  void Function()? _openNotifications;
  void Function(String roomId)? _openChat;
  void Function(String postId)? _openLostFound;

  void configureNavigation({
    required void Function() openCaptiveWifi,
    required Future<void> Function(String url) openUrl,
    void Function()? openNotifications,
    void Function(String roomId)? openChat,
    void Function(String postId)? openLostFound,
  }) {
    _openCaptiveWifi = openCaptiveWifi;
    _openUrl = openUrl;
    _openNotifications = openNotifications;
    _openChat = openChat;
    _openLostFound = openLostFound;
  }

  bool get isSupported {
    if (kIsWeb) return isChromeRuntimeAvailable();
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  static bool _isLocalNotifInitialized = false;

  static AndroidFlutterLocalNotificationsPlugin? get _androidNotifications =>
      _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

  static void _handlePayloadTap(String? payload) {
    if (payload == null || payload.isEmpty) return;
    if (payload == 'captive_wifi') {
      _instance._openCaptiveWifi?.call();
      return;
    }
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        _instance._handleNotificationTapAction(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (error) {
      unawaited(AppLog.write('Notification payload decode failed: $error'));
    }
  }

  @pragma('vm:entry-point')
  static void _onBackgroundNotificationResponse(
    NotificationResponse response,
  ) => _handlePayloadTap(response.payload);

  static Future<void> ensureLocalNotificationsInitialized() async {
    if (_isLocalNotifInitialized || kIsWeb) return;
    _isLocalNotifInitialized = true;

    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('status_icon');

    const DarwinInitializationSettings initializationSettingsDarwin =
        DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        );

    const LinuxInitializationSettings initializationSettingsLinux =
        LinuxInitializationSettings(defaultActionName: 'Open notification');

    const InitializationSettings initializationSettings =
        InitializationSettings(
          android: initializationSettingsAndroid,
          iOS: initializationSettingsDarwin,
          macOS: initializationSettingsDarwin,
          linux: initializationSettingsLinux,
        );

    await _localNotifications.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: _onBackgroundNotificationResponse,
      onDidReceiveBackgroundNotificationResponse:
          _onBackgroundNotificationResponse,
    );

    final launchDetails = await _localNotifications
        .getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp ?? false) {
      _handlePayloadTap(launchDetails?.notificationResponse?.payload);
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      const AndroidNotificationChannel channel = AndroidNotificationChannel(
        'high_importance_channel',
        'High Importance Notifications',
        description: 'This channel is used for important notifications.',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      );

      await _androidNotifications?.createNotificationChannel(channel);
    }
  }

  static IOSFlutterLocalNotificationsPlugin? get _iosNotifications =>
      _localNotifications
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();

  static MacOSFlutterLocalNotificationsPlugin? get _macNotifications =>
      _localNotifications
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >();

  static Future<bool> _askNotificationPermission() async {
    final granted = switch (defaultTargetPlatform) {
      TargetPlatform.android =>
        await _androidNotifications?.requestNotificationsPermission(),
      TargetPlatform.iOS => await _iosNotifications?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      ),
      TargetPlatform.macOS => await _macNotifications?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      ),
      _ => false,
    };
    return granted ?? false;
  }

  static Future<bool> _notificationsAllowed() async {
    final allowed = switch (defaultTargetPlatform) {
      TargetPlatform.android =>
        await _androidNotifications?.areNotificationsEnabled(),
      TargetPlatform.iOS =>
        (await _iosNotifications?.checkPermissions())?.isEnabled,
      TargetPlatform.macOS =>
        (await _macNotifications?.checkPermissions())?.isEnabled,
      _ => false,
    };
    return allowed ?? false;
  }

  static String cleanNotificationDescription(
    String rawBody, {
    String? category,
    String? module,
  }) => stripNotificationCategory(rawBody, categories: [category, module]);

  static String _notificationCategory(Map<String, dynamic> data) =>
      (data['category'] ?? data['module'] ?? data['source'] ?? '')
          .toString()
          .trim();

  static String _firstClean(
    List<Object?> values,
    String category, {
    required bool isHtml,
  }) {
    for (final value in values) {
      final text = '${value ?? ''}'.trim();
      final cleaned = cleanNotificationDescription(
        isHtml ? htmlToPlainText(text) : text,
        category: category,
      );
      if (cleaned.isNotEmpty) return cleaned;
    }
    return '';
  }

  @visibleForTesting
  static (String, String) resolveNotificationTitleAndBody(
    Map<String, dynamic> data,
  ) {
    final category = _notificationCategory(data);
    final isHtml = !isUserWrittenNotification(data['type']);
    final title = _firstClean([data['title']], category, isHtml: isHtml);
    final body = _firstClean(
      [
        data['description'],
        data['details'],
        data['content'],
        data['text'],
        data['body'],
        data['message'],
        data['alert'],
        data['headline'],
      ],
      category,
      isHtml: isHtml,
    );
    return (title, body);
  }

  static Map<String, dynamic> _messageData(Object? arguments) =>
      arguments is Map
      ? {for (final entry in arguments.entries) '${entry.key}': entry.value}
      : <String, dynamic>{};

  static Future<bool> _handleIncomingMessage(Map<String, dynamic> data) async {
    final isChat = data['type'] == 'chat_message';
    final isLostFound = data['type'] == 'lost_found';
    if (!isChat) RefreshBus.instance.notify(reason: 'push_notification');
    final isChatForActiveRoom =
        isChat && ChatService.instance.isViewing('${data['roomId'] ?? ''}');
    final (title, body) = resolveNotificationTitleAndBody(data);
    final visible =
        !isChatForActiveRoom && (title.isNotEmpty || body.isNotEmpty);
    final systemShows =
        visible &&
        (isChat || isLostFound) &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS;
    if (visible && !systemShows) {
      final imageUrl = (data['image'] ?? data['imageUrl'] ?? data['image_url'])
          ?.toString()
          .trim();
      await FCMService.instance.showLocalNotificationDirect(
        title: title,
        body: body,
        imageUrl: (imageUrl != null && imageUrl.isNotEmpty) ? imageUrl : null,
        data: data,
        tag: isChat
            ? 'chat_${data['roomId'] ?? ''}'
            : isLostFound
            ? 'lostfound_${data['postId'] ?? ''}'
            : null,
      );
    }
    await DatasetSync.instance.applyPush(data);
    return systemShows;
  }

  Future<String?> _getToken({bool force = false}) async {
    if (!force && _cachedToken != null) return _cachedToken;
    if (isChromeRuntimeAvailable()) {
      return _cachedToken = await _extensionToken();
    }
    try {
      final token = await _push
          .invokeMethod<String>('token')
          .timeout(const Duration(seconds: 15));
      if (token == null || token.isEmpty) return null;
      return _cachedToken = token;
    } catch (error) {
      unawaited(AppLog.write('Push registration failed: ${error.runtimeType}'));
      return null;
    }
  }

  Future<void> _onToken(String token) async {
    if (token.isEmpty || token == _cachedToken) return;
    _cachedToken = token;
    await _sendTokenToBackend(token);
    await _subscribeToDefaultTopics();
  }

  Future<String?> _extensionToken() async {
    Future<String?> read() =>
        TokenStorage.instance.read(key: PreConnectPushConfig.gcmTokenKey);
    var token = await read();
    if (token != null && token.isNotEmpty) return token;
    await requestWebExtensionPushTokenSync();
    for (var attempt = 0; attempt < 5; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      token = await read();
      if (token != null && token.isNotEmpty) break;
    }
    return token;
  }

  Future<void> _sendTokenToBackend(String token) async {
    try {
      await _deviceRegistry().register(
        token: token,
        platform: kIsWeb
            ? (isChromeRuntimeAvailable()
                  ? PreConnectPushConfig.chromeExtensionPlatform
                  : 'web')
            : defaultTargetPlatform.name.toLowerCase(),
      );
    } catch (error) {
      unawaited(AppLog.write('FCM device registration failed: $error'));
    }
  }

  PushDeviceRegistry _deviceRegistry() {
    return PushDeviceRegistry(
      registerUrl:
          '${ApiConfig.realtimeApiBase}${PreConnectPushConfig.registerDevicePath}',
      unregisterUrl:
          '${ApiConfig.realtimeApiBase}${PreConnectPushConfig.unregisterDevicePath}',
      client: HttpUtils.client,
    );
  }

  Future<void> _syncToken() async {
    final token = await _getToken();

    if (token != null) {
      unawaited(_sendTokenToBackend(token));
    }
  }

  Future<bool> subscribeToTopic(String topic) =>
      _setTopic(topic, subscribe: true);

  Future<bool> unsubscribeFromTopic(String topic) =>
      _setTopic(topic, subscribe: false);

  Future<bool> _setTopic(
    String topic, {
    required bool subscribe,
    String? cachedToken,
  }) async {
    if (!isSupported) return false;
    final token = cachedToken ?? await _getToken();
    if (token == null) return false;
    try {
      await _postTopic(token, topic, subscribe: subscribe);
      await _rememberTopic(token, topic, subscribed: subscribe);
      return true;
    } catch (error) {
      unawaited(
        AppLog.write(
          'FCM topic ${subscribe ? 'subscribe' : 'unsubscribe'} failed ($topic): $error',
        ),
      );
      return false;
    }
  }

  Future<void> _postTopic(
    String token,
    String topic, {
    required bool subscribe,
  }) {
    final path = subscribe
        ? PreConnectPushConfig.subscribeTopicPath
        : PreConnectPushConfig.unsubscribeTopicPath;
    return _deviceRegistry().post('${ApiConfig.realtimeApiBase}$path', {
      'token': token,
      'topic': topic,
    });
  }

  Future<void> unregisterDevice() async {
    if (!isSupported) return;
    try {
      final token = await _getToken();
      if (token == null) return;
      final topics = await _subscribedTopics(token);
      await Future.wait<bool>([
        for (final topic in topics.difference(
          PreConnectPushConfig.defaultTopics.toSet(),
        ))
          _setTopic(topic, subscribe: false, cachedToken: token),
      ]);
      await _deviceRegistry().unregister(token);
    } catch (error) {
      unawaited(AppLog.write('FCM device unregistration failed: $error'));
    }
  }

  Future<bool> requestNotificationPermission() async {
    if (!isSupported) return false;
    if (isChromeRuntimeAvailable()) return true;
    try {
      await ensureLocalNotificationsInitialized();
      return await _askNotificationPermission();
    } catch (_) {
      return false;
    }
  }

  Future<bool> isNotificationPermissionGranted() async {
    if (!isSupported) return false;
    if (isChromeRuntimeAvailable()) return true;
    try {
      await ensureLocalNotificationsInitialized();
      return await _notificationsAllowed();
    } catch (_) {
      return false;
    }
  }

  bool _initialized = false;

  Future<void> init() async {
    if (isChromeRuntimeAvailable() || !isSupported || _initialized) return;
    _initialized = true;
    _push.setMethodCallHandler(_onPushCall);
    try {
      final launch = await _push.invokeMethod<Object?>('launchMessage');
      if (launch is Map) _handleNotificationTapAction(_messageData(launch));
    } catch (error) {
      unawaited(AppLog.write('Push launch message failed: $error'));
    }
    await ensureLocalNotificationsInitialized();
    await _askNotificationPermission();

    RefreshBus.instance.stream.listen((reason) {
      if (reason == 'auth') {
        _syncToken();
      }
    });

    await _syncToken();
    await _subscribeToDefaultTopics();
  }

  Future<Object?> _onPushCall(MethodCall call) async {
    final data = _messageData(call.arguments);
    switch (call.method) {
      case 'onMessage':
        return _handleIncomingMessage(data);
      case 'onBackgroundMessage':
        await DatasetSync.instance.applyPush(data);
      case 'onOpened':
        _handleNotificationTapAction(data);
      case 'onToken':
        await _onToken('${call.arguments ?? ''}');
    }
    return null;
  }

  Future<Set<String>> _pinnedSeatTopics() async {
    try {
      final pinned = await CoursePinStore.load(
        PreConnectPushConfig.seatStatusPinScope,
      );
      return {for (final seat in pinned) PreConnectPushConfig.seatTopic(seat)};
    } catch (error) {
      unawaited(AppLog.write('FCM pinned seat load failed: $error'));
      return <String>{};
    }
  }

  Future<void> _subscribeToDefaultTopics() async {
    final token = await _getToken();
    if (token == null) return;
    await _retireStaleToken(token);
    final (pinned, chat, known) = await (
      _pinnedSeatTopics(),
      ChatService.savedPushTopics(),
      _subscribedTopics(token),
    ).all;
    final wanted = {...PreConnectPushConfig.defaultTopics, ...pinned, ...chat};
    final current = {...known};
    await Future.wait<bool>([
      for (final topic in wanted.difference(current))
        _setTopic(topic, subscribe: true, cachedToken: token),
      for (final topic in current.difference(wanted))
        _setTopic(topic, subscribe: false, cachedToken: token),
    ]);
  }

  Future<Set<String>> _subscribedTopics(String token) {
    final loaded = _topics;
    if (loaded != null && _topicsToken == token) return loaded;
    _topicsToken = token;
    return _topics = _loadTopics(token);
  }

  static Future<Object?> _savedTopics() async => jsonDecode(
    await AppStorage.instance.getString(StorageKeys.pushTopics) ?? '{}',
  );

  Future<void> _retireStaleToken(String token) async {
    final saved = await _savedTopics();
    if (saved is! Map) return;
    final old = saved['token'];
    if (old is! String || old.isEmpty || old == token) return;
    final topics = (saved['topics'] as List? ?? const <Object?>[])
        .whereType<String>();
    await Future.wait<void>([
      for (final topic in topics)
        _postTopic(old, topic, subscribe: false).catchError((Object _) {}),
      _deviceRegistry().unregister(old).catchError((Object _) {}),
    ]);
    await AppStorage.instance.remove(StorageKeys.pushTopics);
    _topics = null;
    _topicsToken = null;
  }

  Future<Set<String>> _loadTopics(String token) async {
    final saved = await _savedTopics();
    return saved is Map && saved['token'] == token
        ? {
            ...(saved['topics'] as List? ?? const <Object?>[])
                .whereType<String>(),
          }
        : <String>{};
  }

  Future<void> _rememberTopic(
    String token,
    String topic, {
    required bool subscribed,
  }) async {
    final topics = await _subscribedTopics(token);
    if (subscribed ? !topics.add(topic) : !topics.remove(topic)) return;
    await AppStorage.instance.setString(
      StorageKeys.pushTopics,
      jsonEncode(<String, Object>{'token': token, 'topics': topics.toList()}),
    );
  }

  static DarwinNotificationDetails _darwinDetails(
    List<DarwinNotificationAttachment>? attachments,
    String? tag,
  ) => DarwinNotificationDetails(
    presentAlert: true,
    presentBadge: true,
    presentSound: true,
    presentBanner: true,
    presentList: true,
    interruptionLevel: InterruptionLevel.timeSensitive,
    attachments: attachments,
    threadIdentifier: tag,
  );

  static NotificationDetails _notificationDetails({
    AndroidBitmap<Object>? androidImage,
    List<DarwinNotificationAttachment>? darwinAttachments,
    String? tag,
  }) => NotificationDetails(
    android: AndroidNotificationDetails(
      'high_importance_channel',
      'High Importance Notifications',
      importance: Importance.max,
      priority: Priority.max,
      icon: 'status_icon',
      playSound: true,
      enableVibration: true,
      channelShowBadge: true,
      visibility: NotificationVisibility.public,
      category: AndroidNotificationCategory.event,
      tag: tag,
      largeIcon: androidImage,
      styleInformation: androidImage == null
          ? null
          : BigPictureStyleInformation(
              androidImage,
              hideExpandedLargeIcon: true,
            ),
    ),
    iOS: _darwinDetails(darwinAttachments, tag),
    macOS: _darwinDetails(darwinAttachments, tag),
  );

  Future<(AndroidBitmap<Object>?, List<DarwinNotificationAttachment>?)>
  _imageAttachments(String imageUrl) async {
    try {
      final response = await HttpUtils.client
          .get(Uri.parse(imageUrl))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return (null, null);
      if (defaultTargetPlatform == TargetPlatform.android) {
        return (ByteArrayAndroidBitmap(response.bodyBytes), null);
      }
      final tempDir = await AppPaths.temporaryDirectory();
      final tempFile = File('${tempDir.path}/${imageUrl.hashCode}.png');
      await tempFile.writeAsBytes(response.bodyBytes);
      return (null, [DarwinNotificationAttachment(tempFile.path)]);
    } catch (error) {
      unawaited(AppLog.write('Notification image attachment failed: $error'));
      return (null, null);
    }
  }

  Future<void> showLocalNotificationDirect({
    required String title,
    required String body,
    String? imageUrl,
    Map<String, dynamic> data = const {},
    int? id,
    String? tag,
  }) async {
    if (kIsWeb) return;
    await ensureLocalNotificationsInitialized();
    final category = _notificationCategory(data);
    final resolvedTitle = cleanNotificationDescription(
      title.trim(),
      category: category,
    );
    final shownTitle = resolvedTitle.isNotEmpty
        ? resolvedTitle
        : (category.isNotEmpty ? category : 'PreConnect');
    final resolvedBody = cleanNotificationDescription(
      body.trim(),
      category: category,
    );
    final shownBody = resolvedBody.isNotEmpty
        ? resolvedBody
        : (category.isNotEmpty ? category : 'Open PreConnect for details.');
    final notifId =
        id ??
        (tag == null
            ? (shownTitle.hashCode ^ shownBody.hashCode) & 0x7FFFFFFF
            : defaultTargetPlatform == TargetPlatform.android
            ? 0
            : tag.hashCode & 0x7FFFFFFF);
    final (
      androidImage,
      darwinAttachments,
    ) = (imageUrl != null && imageUrl.isNotEmpty)
        ? await _imageAttachments(imageUrl)
        : (null, null);
    await _localNotifications.show(
      id: notifId,
      title: shownTitle,
      body: shownBody,
      payload: jsonEncode(data),
      notificationDetails: _notificationDetails(
        androidImage: androidImage,
        darwinAttachments: darwinAttachments,
        tag: tag,
      ),
    );
  }

  void _handleNotificationTapAction(Map<String, dynamic> data) {
    if (data['type'] == 'chat_message') {
      _openChat?.call('${data['roomId'] ?? ''}');
      return;
    }
    if (data['type'] == 'lost_found') {
      _openLostFound?.call('${data['postId'] ?? ''}');
      return;
    }
    final action = data['payload'] ?? data['action'];
    if (action == 'captive_wifi') {
      _openCaptiveWifi?.call();
      return;
    }
    if (action == 'notifications') {
      _openNotifications?.call();
      return;
    }
    var url = data['url'] as String?;
    if ((url == null || url.isEmpty) && data['courseCode'] != null) {
      final courseCode = '${data['courseCode'] ?? ''}'.trim();
      final sectionName = '${data['sectionName'] ?? ''}'.trim();
      final facultyName = '${data['facultyName'] ?? ''}'.trim();
      if (courseCode.isNotEmpty) {
        var query = courseCode;
        if (sectionName.isNotEmpty) {
          query += ' $sectionName';
          if (facultyName.isNotEmpty) {
            query += ' $facultyName';
          }
        }
        final formattedQuery = query.replaceAll(' ', '+');
        url = '${ApiConfig.websiteBase}/seat?course=$formattedQuery';
      } else {
        url = '${ApiConfig.websiteBase}/student/advising/seat-status';
      }
    }
    if (url != null && url.isNotEmpty) {
      try {
        final handler = _openUrl;
        if (handler != null) {
          unawaited(handler(url));
        } else {
          final uri = Uri.parse(url);
          unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
        }
      } catch (error) {
        unawaited(AppLog.write('Notification action failed: $error'));
      }
    } else {
      _openNotifications?.call();
    }
  }

  Future<void> sendConfirmationNotification(
    String courseCode,
    String sectionName,
  ) async {
    if (!isSupported) return;
    try {
      await showLocalNotificationDirect(
        id: Object.hash(courseCode, sectionName) & 0x7fffffff,
        title: 'Seat Alerts Enabled',
        body:
            "You'll be notified when a seat becomes available in $courseCode Section $sectionName.",
      );
    } catch (error) {
      unawaited(AppLog.write('Confirmation notification send failed: $error'));
    }
  }
}
