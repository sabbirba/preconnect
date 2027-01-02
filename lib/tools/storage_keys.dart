class StorageKeys {
  StorageKeys._();

  static const String currentSessionSemesterId = 'currentSessionSemesterId';
  static const String studentId = 'studentId';
  static const String fullName = 'fullName';
  static const String studentEmail = 'studentEmail';
  static const String shortCode = 'shortCode';
  static const String program = 'program';
  static const String departmentName = 'departmentName';
  static const String currentSemester = 'currentSemester';
  static const String cgpa = 'cgpa';
  static const String earnedCredit = 'earnedCredit';
  static const String photoFilePath = 'photoFilePath';
  static const String mobileNo = 'mobileNo';
  static const String themeMode = 'themeMode';
  static const String homeTab = 'home_tab';
  static const String plannerWishlist = 'planner_wishlist_v1';
  static const String plannerSections = 'planner_sections_v1';
  static const String qrBase64 = 'qr_base64';
  static const String qrHash = 'qr_hash';
  static const String qrPayloadVersion = 'qr_payload_version';
  static const String alarmsSnapshot = 'alarms_snapshot_v1';
  static const String portfolios = 'portfolios';
  static const String paymentPortfolios = 'payment_portfolios';
  static const String examMapIndex = 'exammap_index_v1';
  static const String chatPushTopics = 'chat_push_topics';
  static const String chatRoomsSnapshot = 'chat_rooms_snapshot_v2';
  static const String chatRecent = 'chat_recent_v2';
  static const String chatSettings = 'chat_settings_v1';
  static const String chatScheduled = 'chat_scheduled_v1';
  static const String chatUsed = 'chat_used_v1';
  static const String chatSignInExpired = 'chat_sign_in_expired_v2';
  static const String chatSession = 'chat_session_v1';
  static const String lostFoundPosts = 'lostfound_posts_v1';
  static const String swapPosts = 'swap_posts_v1';
  static const String chatMaterials = 'chat_materials_v1';
  static const String chatMaterialVotes = 'chat_material_votes_v1';
  static const String lostFoundLastType = 'lostfound_last_type';
  static const String lostFoundLastCategory = 'lostfound_last_category';
  static const String pushTopics = 'push_topics_v1';
  static const String drafts = 'drafts_v1';
  static String examMapParsed(int semesterSessionId) =>
      'exammap_parsed_${semesterSessionId}_v1';
  static String examMapMid(int semesterSessionId) =>
      'exammap_mid_${semesterSessionId}_v1';
  static String examMapFinal(int semesterSessionId) =>
      'exammap_final_${semesterSessionId}_v1';
  static const String wishlistQueue = 'wishlist_queue_v1';
  static const String wishlistCourses = 'wishlist_courses_v1';
}
