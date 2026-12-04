class PreConnectStorageKeys {
  PreConnectStorageKeys._();

  static const String accessToken = 'access_token';
  static const String refreshToken = 'refresh_token';
  static const String idToken = 'id_token';
  static const String chatToken = 'chat_token';
  static const String cachedHasAuthSession = 'cached_has_auth_session';
  static const String pendingShortcutAction = 'pending_shortcut_action';
  static const String pkceVerifier = '_pkce_verifier';
  static const String seatStatusCacheJson = 'seat_status_cache_json';
}

class PreConnectRouteTokens {
  PreConnectRouteTokens._();

  static const String privateAccess = 'secure_access_gate_v1';
}

class PreConnectBrowserActionIds {
  PreConnectBrowserActionIds._();

  static const String shortcutCustomSchedule = 'quick.customSchedule';
  static const String shortcutProfile = 'quick.profile';
  static const String shortcutClasses = 'quick.classes';
  static const String shortcutExams = 'quick.exams';
  static const String shortcutFriends = 'quick.friends';
  static const String shortcutShare = 'quick.share';
  static const String shortcutScan = 'quick.scan';
  static const String shortcutSeatStatus = 'quick.seatStatus';
  static const String shortcutAdvisingHelper = 'quick.advisingHelper';
  static const String shortcutWishlist = 'quick.wishlist';
  static const String shortcutNotifications = 'quick.notifications';
}

class PreConnectPushConfig {
  PreConnectPushConfig._();

  static const String gcmTokenKey = 'preconnect.gcmToken';
  static const String chromeExtensionPlatform = 'chrome_extension';
  static const String syncPushTokenMessageType = 'preconnect.syncPushToken';
  static const String seatStatusPinScope = 'seat_status';
  static const List<String> defaultTopics = <String>[
    'all',
    'announcements',
    'news',
    'wifi',
    'notice',
    'printer',
    'general',
    'exam',
    'holiday',
    'materials',
    'prerequisites',
  ];

  static const String registerDevicePath = '/push/device/register';
  static const String unregisterDevicePath = '/push/device/unregister';
  static const String subscribeTopicPath = '/push/topic/subscribe';
  static const String unsubscribeTopicPath = '/push/topic/unsubscribe';

  static String coursePinsKey(String scope) => 'course_pins_$scope';
  static String seatTopic(String sectionId) => 'seat_${sectionId.trim()}';
}
