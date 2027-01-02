import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/api/pocketbase_client.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/app_attest.dart';
import 'package:preconnect/api/auth.dart';
import 'package:preconnect/api/custom_schedules.dart';
import 'package:preconnect/api/fcm.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/model/chat.dart';
import 'package:preconnect/model/custom_schedule.dart';
import 'package:preconnect/model/section_info.dart'
    show Section, parseSectionsFromScheduleJson;
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:preconnect/tools/image_compress.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/token_refresh.dart';
import 'package:preconnect/tools/token_storage.dart';

class ChatException implements Exception {
  const ChatException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ChatCooldownException extends ChatException {
  const ChatCooldownException() : super('');
}

class ChatWatch {
  ChatWatch(this._cancel);

  final Future<void> Function() _cancel;

  Future<void> cancel() => _cancel();
}

typedef _Topic = (String, SubscriptionFunc, Map<String, dynamic>);

typedef ChatPreview = ({String author, String name, String text});

class ChatService {
  ChatService._();

  static final ChatService instance = ChatService._();

  static const List<String> reactionEmojis = <String>[
    '👍',
    '❤️',
    '😂',
    '😮',
    '😢',
    '🙏',
  ];
  static const int pageSize = 50;
  static const int recentLimit = 100;
  static const int pinMaxLength = 500;
  static const int _unreadCap = 10;
  static const int _scheduledLimit = 500;
  static const Duration scheduleReminderLead = Duration(hours: 1);
  static const Duration _preloadInterval = Duration(minutes: 5);
  static const Duration _fileTokenLifetime = Duration(minutes: 2);
  static const Duration _retryMin = Duration(seconds: 30);
  static const Duration _retryMax = Duration(minutes: 10);
  static const String _messageExpand = 'author,replyTo,replyTo.author';
  static const Duration _idTokenLead = Duration(seconds: 60);
  static const String _signInExpired =
      'Your BRACU SSO session has expired. Sign in again to use chat.';

  final ValueNotifier<List<ChatRoom>> rooms = ValueNotifier<List<ChatRoom>>(
    const <ChatRoom>[],
  );
  final ValueNotifier<Map<String, int>> unread =
      ValueNotifier<Map<String, int>>(const <String, int>{});
  final ValueNotifier<Set<String>> blocked = ValueNotifier<Set<String>>(
    const <String>{},
  );
  final ValueNotifier<Set<String>> muted = ValueNotifier<Set<String>>(
    const <String>{},
  );
  final ValueNotifier<bool> live = ValueNotifier<bool>(false);
  final ValueNotifier<int> recentVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> scheduledVersion = ValueNotifier<int>(0);
  final ValueNotifier<Map<String, ChatFaculty>> facultyRatings =
      ValueNotifier<Map<String, ChatFaculty>>(const <String, ChatFaculty>{});
  DateTime? _facultyLoadedAt;
  final ValueNotifier<ChatSettings> settings = ValueNotifier<ChatSettings>(
    ChatSettings.initial,
  );

  PocketBase? _pb;
  ChatAuthor? _me;
  String _personalTopic = '';
  DateTime? _sessionAt;
  bool _resumed = false;
  Future<void>? _starting;
  Future<String>? _fileToken;
  DateTime? _fileTokenAt;
  final Map<String, String> _memberIds = <String, String>{};
  final Map<String, DateTime> _lastRead = <String, DateTime>{};
  final Map<String, ChatRecent> _recent = <String, ChatRecent>{};
  final Map<String, ChatPreview> _previews = <String, ChatPreview>{};
  final Map<String, DateTime> _cleared = <String, DateTime>{};
  final Map<String, int> _topicRefs = <String, int>{};
  Future<List<ChatRoom>>? _roomsLoading;
  Future<void>? _unreadLoading;
  Future<ChatWatch>? _roomsWatch;
  DateTime? _retryAt;
  Duration _retryDelay = _retryMin;
  DateTime? _roomsLoadedAt;
  Timer? _persistTimer;
  Timer? _prefetchTimer;
  Future<void>? _prefetching;
  final Map<String, int> _prefetchedAt = <String, int>{};
  Future<void> _scheduling = Future<void>.value();
  int _generation = 0;
  int _liveEpoch = 0;
  String? activeRoomId;

  ChatAuthor? get me => _me;

  bool isViewing(String roomId) => activeRoomId == roomId;

  Future<PocketBase> _client() async {
    final pb = _pb;
    if (pb != null && pb.authStore.isValid && _sessionAt != null) return pb;
    if (_sessionAt == null && await _resume()) return _pb!;
    await (_starting ??= _start().whenComplete(() => _starting = null));
    return _pb!;
  }

  Map<String, dynamic>? _savedSession() {
    try {
      final saved = jsonDecode(
        AppStorage.instance.getStringSync(StorageKeys.chatSession) ?? '',
      );
      return saved is Map ? saved.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _resume() async {
    final generation = _generation;
    final saved = _savedSession();
    final student = saved?['student'];
    final at = DateTime.fromMillisecondsSinceEpoch(
      (saved?['at'] as num?)?.toInt() ?? 0,
    );
    if (student is! Map) return false;
    final (token, expired, mark) = await (
      TokenStorage.instance.read(key: PreConnectStorageKeys.chatToken),
      AppStorage.instance.getString(StorageKeys.chatSignInExpired),
      _sessionMark(),
    ).all;
    if (token == null || token.isEmpty || generation != _generation) {
      return false;
    }
    if (expired == mark) return false;
    final record = student.cast<String, dynamic>();
    final pb = _pb ??= _newClient();
    pb.authStore.save(token, RecordModel.fromJson(record));
    if (!pb.authStore.isValid) {
      pb.authStore.clear();
      return false;
    }
    _me = ChatAuthor.fromJson(record);
    _personalTopic = '${saved?['pushTopic'] ?? ''}';
    _sessionAt = at;
    _resumed = true;
    unawaited(_syncEnrollment('${saved?['enrollment'] ?? ''}', generation));
    return true;
  }

  String _enrollmentKey(Map<String, Object?> enrollment) => sha256
      .convert(
        utf8.encode(
          jsonEncode([enrollment['semesterId'], enrollment['sections']]),
        ),
      )
      .toString();

  Future<void> _syncEnrollment(String savedKey, int generation) async {
    try {
      final enrollment = await _enrollment();
      if (generation != _generation || _enrollmentKey(enrollment) == savedKey) {
        return;
      }
      await (_starting ??= _start().whenComplete(() => _starting = null));
      await loadRooms(force: true);
    } catch (_) {}
  }

  PocketBase _newClient() =>
      PocketBase(ApiConfig.pocketBaseUrl, client: HttpUtils.client);

  Future<http.Response> _requestSession(
    String idToken,
    Map<String, Object?> enrollment,
  ) async {
    final url = Uri.parse(ApiConfig.chatSessionUrl);
    final attest = await AppAttest.instance.headers('POST', url.path);
    return HttpUtils.client
        .post(
          url,
          headers: <String, String>{
            ...attest,
            'Authorization': 'Bearer $idToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(enrollment),
        )
        .timeout(const Duration(seconds: 30));
  }

  Future<String> _idToken() async {
    final storage = TokenStorage.instance;
    var token = await storage.read(key: PreConnectStorageKeys.idToken);
    if (token == null || token.isEmpty) {
      throw const ChatException('Sign in to use chat.');
    }
    if (tokenExpiry(token).isAfter(DateTime.now().add(_idTokenLead))) {
      return token;
    }
    await _refreshTokens();
    token = await storage.read(key: PreConnectStorageKeys.idToken);
    if (token == null ||
        token.isEmpty ||
        !tokenExpiry(token).isAfter(DateTime.now())) {
      throw const ChatException(_signInExpired);
    }
    return token;
  }

  Future<void> _refreshTokens() async {
    final status = await AuthService().refreshTokenStatus();
    if (status != TokenRefreshStatus.invalidSession) return;
    await AppStorage.instance.setString(
      StorageKeys.chatSignInExpired,
      await _sessionMark(),
    );
    unawaited(pause());
    throw const ChatException(_signInExpired);
  }

  Future<String> _sessionMark() async {
    final refreshToken = await TokenStorage.instance.read(
      key: PreConnectStorageKeys.refreshToken,
    );
    return sha256.convert(utf8.encode(refreshToken ?? '')).toString();
  }

  Future<(int, List<Section>)> enrolledSections() async {
    final schedules = ScheduleService();
    final sessions = await schedules.fetchSemesterSessions();
    final semesterId = sessions.isEmpty ? 0 : sessions.first.semesterSessionId;
    final sections = parseSectionsFromScheduleJson(
      semesterId > 0
          ? await schedules.fetchStudentScheduleForSemester(
              semesterSessionId: semesterId,
            )
          : null,
    );
    return (
      semesterId,
      [
        for (final section in sections)
          if ((section.parentSectionId ?? 0) == 0) section,
      ],
    );
  }

  Future<Map<String, Object?>> _enrollment() async {
    final (semesterId, sections) = await enrolledSections();
    return <String, Object?>{
      'semesterId': semesterId,
      'sections': [
        for (final section in sections)
          {
            'courseCode': section.courseCode,
            'sectionId': section.sectionId,
            'sectionName': section.sectionName,
            if (section.faculty case final faculty?)
              'faculty': <String, String>{
                'initial': faculty.shortName,
                'name': faculty.staffName,
                'photo': faculty.imgUrl ?? '',
              },
          },
      ],
      'photo': AppStorage.instance.getStringSync(StorageKeys.photoFilePath),
    };
  }

  Future<void> _start() async {
    final generation = _generation;
    final (expired, mark) = await (
      AppStorage.instance.getString(StorageKeys.chatSignInExpired),
      _sessionMark(),
    ).all;
    if (expired == mark) throw const ChatException(_signInExpired);
    final (idToken, enrollment) = await (_idToken(), _enrollment()).all;
    final enrollmentKey = _enrollmentKey(enrollment);
    var response = await _requestSession(idToken, enrollment);
    if (response.statusCode == 401) {
      await _refreshTokens();
      final refreshed = await _idToken();
      if (refreshed != idToken) {
        response = await _requestSession(refreshed, enrollment);
      }
    }
    if (response.statusCode == 401) {
      throw ChatException(_serverMessage(_decodeMessage(response.body)));
    }
    if (response.statusCode != 200) {
      throw const ChatException('Chat is unavailable right now.');
    }
    if (generation != _generation) {
      throw const ChatException('Sign in to use chat.');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final student = (body['student'] as Map).cast<String, dynamic>();
    final pb = _pb ??= _newClient();
    pb.authStore.save('${body['token']}', RecordModel.fromJson(student));
    _me = ChatAuthor.fromJson(student);
    _personalTopic = '${body['pushTopic'] ?? ''}';
    final startedAt = DateTime.now();
    _sessionAt = startedAt;
    _resumed = false;
    _fileTokenAt = null;
    await Future.wait([
      TokenStorage.instance.write(
        key: PreConnectStorageKeys.chatToken,
        value: '${body['token']}',
      ),
      AppStorage.instance.setString(
        StorageKeys.chatSession,
        jsonEncode(<String, dynamic>{
          'student': student,
          'pushTopic': _personalTopic,
          'at': startedAt.millisecondsSinceEpoch,
          'enrollment': enrollmentKey,
        }),
      ),
    ]);
    unawaited(AppAttest.instance.syncDevice());
  }

  Object? _decodeMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map ? decoded['message'] : null;
    } catch (_) {
      return null;
    }
  }

  String _serverMessage(
    Object? message, [
    String fallback = 'Chat is unavailable right now.',
  ]) =>
      message is String &&
          message.isNotEmpty &&
          message != 'Failed to create record.'
      ? message
      : fallback;

  ChatRecent recent(String roomId) => _recent[roomId] ?? ChatRecent.empty;

  bool hasRecent(String roomId) => _recent.containsKey(roomId);

  ChatPreview? preview(String roomId) => _previews[roomId];

  void remember(
    String roomId,
    List<ChatMessage> messages,
    List<ChatReaction> reactions,
  ) {
    final kept = messages.length > recentLimit
        ? messages.sublist(messages.length - recentLimit)
        : messages;
    final ids = kept.map((message) => message.id).toSet();
    _previews.remove(roomId);
    _recent[roomId] = ChatRecent(
      kept,
      reactions.where((r) => ids.contains(r.messageId)).toList(),
    );
    scheduleMicrotask(() => recentVersion.value++);
    _persistRecentSoon();
    unawaited(scheduleEvents(kept));
  }

  String sectionFor(ChatEvent event) {
    if (event.sectionName.isNotEmpty) return event.sectionName;
    final prefix = '${event.courseCode}-';
    for (final room in rooms.value) {
      if (room.kind == ChatRoomKind.section && room.title.startsWith(prefix)) {
        return room.title.substring(prefix.length);
      }
    }
    return '';
  }

  String scheduleTitle(ChatEvent event) => personalSchedulesComposeTitle(
    courseCode: event.courseCode,
    sectionName: sectionFor(event),
    suffix: event.title,
  );

  Future<CustomSchedule?> scheduledItem(ChatEvent event) async {
    final title = scheduleTitle(event);
    final items = await CustomSchedulesService().getCachedItems();
    return (items ?? const <CustomSchedule>[])
        .where(
          (item) =>
              item.title == title && item.startTime.isAtSameMomentAs(event.at),
        )
        .firstOrNull;
  }

  Future<void> addToSchedule(ChatEvent event) async {
    if (await scheduledItem(event) != null) return;
    await CustomSchedulesService().createItem(
      kind: event.kind,
      title: scheduleTitle(event),
      startTime: event.at,
      reminderAt: event.at.subtract(scheduleReminderLead),
      courseCode: event.courseCode,
      sectionName: sectionFor(event),
      notes: event.notes,
    );
    scheduledVersion.value++;
  }

  Future<void> removeFromSchedule(ChatEvent event) async {
    final item = await scheduledItem(event);
    if (item == null) return;
    await CustomSchedulesService().deleteItem(item.itemId);
    scheduledVersion.value++;
  }

  Future<void> scheduleEvents(List<ChatMessage> messages) =>
      _scheduling = _scheduling
          .then((_) => _scheduleEvents(messages))
          .catchError((Object _) {});

  Future<void> _scheduleEvents(List<ChatMessage> messages) async {
    final now = DateTime.now();
    final fresh = messages
        .where(
          (message) =>
              !message.isPending &&
              message.event != null &&
              message.event!.at.isAfter(now),
        )
        .toList();
    if (fresh.isEmpty) return;
    final store = AppStorage.instance;
    final handled =
        (await store.getStringList(StorageKeys.chatScheduled) ??
                const <String>[])
            .toList();
    final known = handled.toSet();
    final pending = fresh.where((message) => !known.contains(message.id));
    if (pending.isEmpty) return;
    for (final message in pending) {
      await addToSchedule(message.event!);
      handled.add(message.id);
    }
    await store.setStringList(
      StorageKeys.chatScheduled,
      handled.length > _scheduledLimit
          ? handled.sublist(handled.length - _scheduledLimit)
          : handled,
    );
  }

  void restoreCache() {
    final store = AppStorage.instance;
    try {
      final student = _savedSession()?['student'];
      if (_me == null && student is Map) {
        _me = ChatAuthor.fromJson(student.cast<String, dynamic>());
      }
      if (rooms.value.isEmpty) {
        final decoded = jsonDecode(
          store.getStringSync(StorageKeys.chatRoomsSnapshot) ?? '[]',
        );
        if (decoded is List) {
          rooms.value = decoded
              .whereType<Map>()
              .map((item) => ChatRoom.fromJson(item.cast<String, dynamic>()))
              .toList();
        }
      }
      final savedSettings = jsonDecode(
        store.getStringSync(StorageKeys.chatSettings) ?? '{}',
      );
      if (savedSettings is Map && savedSettings.isNotEmpty) {
        settings.value = ChatSettings.fromJson(
          savedSettings.cast<String, dynamic>(),
        );
      }
      if (_recent.isEmpty) {
        final decoded = jsonDecode(
          store.getStringSync(StorageKeys.chatRecent) ?? '{}',
        );
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.value is Map) {
              _recent['${entry.key}'] = ChatRecent.fromJson(
                (entry.value as Map).cast<String, dynamic>(),
              );
            }
          }
        }
      }
    } catch (_) {}
  }

  void _persistRooms(List<ChatRoom> list) {
    unawaited(
      AppStorage.instance.setString(
        StorageKeys.chatRoomsSnapshot,
        jsonEncode([
          for (final room in list)
            if (!isCleared(room)) room.toJson(),
        ]),
      ),
    );
  }

  void _persistRecentSoon() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(seconds: 1), () {
      final live = rooms.value.map((room) => room.id).toSet();
      unawaited(
        AppStorage.instance.setString(
          StorageKeys.chatRecent,
          jsonEncode(<String, dynamic>{
            for (final entry in _recent.entries)
              if (live.contains(entry.key)) entry.key: entry.value.toJson(),
          }),
        ),
      );
    });
  }

  static Future<bool> isUser() async =>
      await AppStorage.instance.getBool(StorageKeys.chatUsed) ??
      (await savedPushTopics()).isNotEmpty;

  static Future<void> markUsed() =>
      AppStorage.instance.setBool(StorageKeys.chatUsed, true);

  void retryNow() {
    _retryAt = null;
    _retryDelay = _retryMin;
  }

  Future<void> preload() async {
    restoreCache();
    final retryAt = _retryAt;
    if (retryAt != null && DateTime.now().isBefore(retryAt)) return;
    try {
      final resuming = _roomsWatch == null;
      await loadRooms();
      unawaited(prefetchMessages());
      if (resuming) await refreshUnread();
      await keepRoomsLive();
      _retryAt = null;
      _retryDelay = _retryMin;
    } catch (_) {
      _retryAt = DateTime.now().add(_retryDelay);
      _retryDelay = _retryDelay * 2 > _retryMax ? _retryMax : _retryDelay * 2;
    }
  }

  Future<void> prefetchMessages() => _prefetching ??= _prefetchMessages()
      .whenComplete(() => _prefetching = null);

  void _prefetchSoon() {
    _prefetchTimer?.cancel();
    _prefetchTimer = Timer(
      const Duration(seconds: 2),
      () => unawaited(prefetchMessages()),
    );
  }

  Future<void> _prefetchMessages() async {
    final generation = _generation;
    final queue = [
      for (final room in rooms.value)
        if (room.lastMessageAt > 0 && !isCleared(room)) room,
    ];
    Future<void> worker() async {
      while (queue.isNotEmpty && generation == _generation) {
        await _prefetchRoom(queue.removeAt(0), generation);
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) worker()]);
  }

  Future<void> _prefetchRoom(ChatRoom room, int generation) async {
    if (isViewing(room.id) || _prefetchedAt[room.id] == room.lastMessageAt) {
      return;
    }
    final cached = recent(room.id);
    final short = cached.messages.length == pageSize;
    final newest = cached.messages.isEmpty || short
        ? null
        : cached.messages.last;
    if (newest != null &&
        newest.created.millisecondsSinceEpoch >= room.lastMessageAt) {
      _prefetchedAt[room.id] = room.lastMessageAt;
      return;
    }
    try {
      final newer = newest == null
          ? const <ChatMessage>[]
          : await loadNewer(room.id, newest.created, afterId: newest.id);
      final fresh = newest == null || newer.length >= pageSize;
      final fetched = fresh
          ? await _page(room.id, '', const {}, perPage: recentLimit)
          : newer;
      final reactions = await loadReactions([
        for (final message in fetched) message.id,
      ]);
      if (generation != _generation || isViewing(room.id)) return;
      final current = recent(room.id);
      remember(
        room.id,
        fresh ? fetched : [...current.messages, ...fetched],
        fresh ? reactions : [...current.reactions, ...reactions],
      );
      _prefetchedAt[room.id] = room.lastMessageAt;
    } catch (_) {}
  }

  Future<void> pause() async {
    _liveEpoch++;
    _roomsWatch = null;
    _topicRefs.clear();
    live.value = false;
    await _pb?.realtime.unsubscribe();
  }

  Future<List<ChatRoom>> loadRooms({bool force = false}) async {
    final loaded = _roomsLoadedAt;
    if (!force &&
        loaded != null &&
        rooms.value.isNotEmpty &&
        DateTime.now().difference(loaded) < _preloadInterval) {
      return rooms.value;
    }
    return _roomsLoading ??= _loadRooms().whenComplete(
      () => _roomsLoading = null,
    );
  }

  Future<List<ChatRoom>> _dropResumed() async {
    _resumed = false;
    _pb?.authStore.clear();
    _sessionAt = null;
    await AppStorage.instance.remove(StorageKeys.chatSession);
    return _loadRooms();
  }

  Future<List<ChatRoom>> _loadRooms() async {
    final pb = await _client();
    final List<RecordModel> roomRecords;
    final List<RecordModel> memberRecords;
    final List<RecordModel> blockRecords;
    final ResultList<RecordModel> configRecords;
    try {
      (roomRecords, memberRecords, blockRecords, configRecords) = await (
        pb
            .collection('chat_rooms')
            .getFullList(sort: '-active,-lastMessageAt,title'),
        pb.collection('chat_members').getFullList(),
        pb.collection('chat_blocks').getFullList(),
        pb.collection('chat_config').getList(perPage: 1, skipTotal: true),
      ).all;
    } on ParallelWaitError catch (error) {
      final (rooms, members, blocks, config) =
          error.errors as (AsyncError?, AsyncError?, AsyncError?, AsyncError?);
      final rejected = [rooms, members, blocks, config].any(
        (e) =>
            e?.error is ClientException &&
            (e!.error as ClientException).statusCode == 401,
      );
      if (rejected && _resumed) return _dropResumed();
      rethrow;
    }
    if (roomRecords.isEmpty && _resumed) return _dropResumed();
    final config = configRecords.items.firstOrNull;
    if (config != null) {
      settings.value = ChatSettings.fromJson(config.toJson());
      unawaited(
        AppStorage.instance.setString(
          StorageKeys.chatSettings,
          jsonEncode(settings.value.toJson()),
        ),
      );
    }
    final list = roomRecords.map((r) => ChatRoom.fromJson(r.toJson())).toList();
    _memberIds.clear();
    _lastRead.clear();
    _cleared.clear();
    for (final member in memberRecords) {
      _applyMember(member);
    }
    muted.value = memberRecords
        .where((member) => member.getBoolValue('muted'))
        .map((member) => member.getStringValue('room'))
        .toSet();
    blocked.value = blockRecords
        .map((record) => record.getStringValue('blocked'))
        .toSet();
    _dropModerated(list);
    rooms.value = list;
    _roomsLoadedAt = DateTime.now();
    _persistRooms(list);
    unawaited(_syncTopics(list));
    unawaited(refreshUnread());
    return list;
  }

  bool _dropModerated(List<ChatRoom> next) {
    final before = {for (final room in rooms.value) room.id: room.moderatedAt};
    final dropped = next
        .where(
          (room) =>
              room.moderatedAt > (before[room.id] ?? 0) &&
              _recent.remove(room.id) != null,
        )
        .toList();
    if (dropped.isEmpty) return false;
    recentVersion.value++;
    _persistRecentSoon();
    return true;
  }

  Future<void> refreshUnread() => _unreadLoading ??= _refreshUnread()
      .whenComplete(() => _unreadLoading = null);

  Future<void> _refreshUnread() async {
    final pb = await _client();
    final result = await pb.send('/api/chat/unread');
    final counts = result is Map ? result['counts'] : null;
    if (counts is! Map) return;
    unread.value = <String, int>{
      for (final entry in counts.entries)
        '${entry.key}': entry.value is num
            ? (entry.value as num).toInt()
            : int.tryParse('${entry.value}') ?? 0,
    };
  }

  Future<ChatWatch> keepRoomsLive() => _roomsWatch ??= _watchRooms();

  Future<ChatWatch> _watchRooms() async {
    final epoch = _liveEpoch;
    try {
      final pb = await _client();
      final watch = await _subscribe(pb, epoch, [
        (
          'chat_members/*',
          _records(_onMember),
          {
            'filter': pb.filter('student = {:me}', {'me': _me?.id ?? ''}),
          },
        ),
        ('chat_room', (message) => _onRoom(message.jsonData()), const {}),
        (
          'chat_activity',
          (message) => _onActivity(message.jsonData()),
          const {},
        ),
      ]);
      if (epoch == _liveEpoch) live.value = true;
      return watch;
    } catch (_) {
      if (epoch == _liveEpoch) _roomsWatch = null;
      rethrow;
    }
  }

  Future<ChatWatch> _subscribe(
    PocketBase pb,
    int epoch,
    List<_Topic> topics,
  ) async {
    Future<void> release(_Topic entry) {
      final (topic, listener, query) = entry;
      if (epoch != _liveEpoch) return Future<void>.value();
      final key = _topicKey(topic, query);
      final left = (_topicRefs[key] ?? 1) - 1;
      if (left > 0) {
        _topicRefs[key] = left;
        return pb.realtime.unsubscribeByTopicAndListener(topic, listener);
      }
      _topicRefs.remove(key);
      return pb.realtime.unsubscribe(key);
    }

    Future<void> cancel() => Future.wait(topics.map(release));
    if (epoch != _liveEpoch) return ChatWatch(cancel);
    for (final (topic, _, query) in topics) {
      final key = _topicKey(topic, query);
      _topicRefs[key] = (_topicRefs[key] ?? 0) + 1;
    }
    try {
      await Future.wait([
        for (final (topic, listener, query) in topics)
          pb.realtime.subscribe(topic, listener, query: query),
      ]);
    } catch (_) {
      await cancel();
      if (epoch == _liveEpoch) rethrow;
    }
    if (epoch != _liveEpoch) {
      await Future.wait([
        for (final (topic, listener, _) in topics)
          pb.realtime.unsubscribeByTopicAndListener(topic, listener),
      ]);
    }
    return ChatWatch(cancel);
  }

  static String _topicKey(String topic, Map<String, dynamic> query) =>
      query.isEmpty
      ? topic
      : '$topic?options=${Uri.encodeQueryComponent(jsonEncode({'query': query}))}';

  static SubscriptionFunc _records(
    void Function(RecordSubscriptionEvent event) callback,
  ) =>
      (message) =>
          callback(RecordSubscriptionEvent.fromJson(message.jsonData()));

  void _onMember(RecordSubscriptionEvent event) {
    final record = event.record;
    if (event.action == 'create') {
      unawaited(loadRooms(force: true).then((_) {}, onError: (_) {}));
      return;
    }
    if (event.action != 'update' || record == null) return;
    _applyMember(record);
    final roomId = record.getStringValue('room');
    final isMuted = record.getBoolValue('muted');
    if (muted.value.contains(roomId) != isMuted) {
      _setMutedLocally(roomId, isMuted);
    }
  }

  void _onRoom(Map<String, dynamic> data) {
    final list = rooms.value;
    final index = list.indexWhere((room) => room.id == data['id']);
    if (index < 0) return;
    final at = data['lastMessageAt'];
    final updated = ChatRoom.fromJson({
      ...data,
      'lastMessageAt': math.max(
        list[index].lastMessageAt,
        at is num ? at.toInt() : 0,
      ),
    });
    _dropModerated([updated]);
    rooms.value = [...list]..[index] = updated;
  }

  void _onActivity(Map<String, dynamic> data) {
    final roomId = '${data['room'] ?? ''}';
    final author = '${data['author'] ?? ''}';
    final at = data['at'] is num ? (data['at'] as num).toInt() : 0;
    final list = rooms.value;
    final index = list.indexWhere((room) => room.id == roomId);
    if (index < 0) {
      unawaited(loadRooms(force: true).then((_) {}, onError: (_) {}));
      return;
    }
    final room = list[index];
    if (at > room.lastMessageAt) {
      rooms.value = [...list]
        ..[index] = ChatRoom.fromJson({...room.toJson(), 'lastMessageAt': at});
    }
    if (isViewing(roomId) || blocked.value.contains(author)) return;
    _prefetchSoon();
    _previews[roomId] = (
      author: author,
      name: '${data['name'] ?? ''}',
      text: '${data['preview'] ?? ''}',
    );
    recentVersion.value++;
    if (author == _me?.id) return;
    final counts = unread.value;
    unread.value = <String, int>{
      ...counts,
      roomId: math.min((counts[roomId] ?? 0) + 1, _unreadCap),
    };
  }

  void _applyMember(RecordModel member) {
    final roomId = member.getStringValue('room');
    _memberIds[roomId] = member.id;
    final read =
        chatDate(member.getStringValue('lastReadAt')) ??
        chatDate(member.getStringValue('created'));
    if (read != null) _lastRead[roomId] = read;
    final cleared = chatDate(member.getStringValue('clearedAt'));
    if (cleared != null) _cleared[roomId] = cleared;
  }

  bool isCleared(ChatRoom room) {
    final cleared = _cleared[room.id];
    return cleared != null &&
        room.lastMessageAt <= cleared.millisecondsSinceEpoch;
  }

  final Map<String, String> _peerNames = <String, String>{};

  final Map<String, String> _roomTopics = <String, String>{};

  String cachedPeerName(String roomId) => _peerNames[roomId] ?? '';

  String cachedTopic(String roomId) => _roomTopics[roomId] ?? '';

  Future<String> peerName(ChatRoom room) async {
    final cached = _peerNames[room.id];
    if (cached != null && _roomTopics.containsKey(room.id)) return cached;
    final parts = room.key.split(':');
    if (parts.length != 3) return '';
    final pb = await _client();
    var id = parts[2];
    final lostFound = parts[0] == 'lostfound';
    if (id == _me?.id || lostFound) {
      RecordModel? post;
      try {
        post = await pb
            .collection(lostFound ? 'lostfound_posts' : 'swap_posts')
            .getOne(parts[1], fields: 'student,type,category');
      } on ClientException catch (error) {
        if (error.statusCode != 404) rethrow;
      }
      if (id == _me?.id) id = post?.getStringValue('student') ?? '';
      if (lostFound) {
        final type = post?.getStringValue('type') ?? '';
        _roomTopics[room.id] = [
          if (type.isNotEmpty) '${type[0].toUpperCase()}${type.substring(1)}',
          post?.getStringValue('category').trim() ?? '',
        ].where((v) => v.isNotEmpty).join(' • ');
      }
    }
    if (cached != null) return cached;
    if (id.isEmpty) return '';
    final student = await pb
        .collection('chat_students')
        .getOne(id, fields: 'name');
    final name = student.getStringValue('name').trim();
    if (name.isNotEmpty) _peerNames[room.id] = name;
    return name;
  }

  Future<void> clearChat(String roomId) async {
    if (_memberIds[roomId] == null) await loadRooms(force: true);
    final memberId = _memberIds[roomId];
    if (memberId == null) throw const ChatException('Please try again.');
    await _postAction('/api/chat/clear', <String, dynamic>{'room': roomId});
    final pb = await _client();
    final room = await pb.collection('chat_rooms').getOne(roomId);
    final last = room.getIntValue('lastMessageAt');
    final at = DateTime.fromMillisecondsSinceEpoch(math.max(last, 1));
    await pb
        .collection('chat_members')
        .update(
          memberId,
          body: <String, dynamic>{
            'clearedAt': at.toUtc().toIso8601String(),
            'lastReadAt': at.toUtc().toIso8601String(),
          },
        );
    _cleared[roomId] = at;
    _lastRead[roomId] = at;
    _recent.remove(roomId);
    _previews.remove(roomId);
    _persistRecentSoon();
    unread.value = <String, int>{...unread.value, roomId: 0};
    rooms.value = [
      for (final item in rooms.value)
        item.id == roomId
            ? ChatRoom.fromJson({...item.toJson(), 'lastMessageAt': last})
            : item,
    ];
    _persistRooms(rooms.value);
    recentVersion.value++;
  }

  Future<void> setMuted(String roomId, bool value) async {
    final memberId = _memberIds[roomId];
    if (memberId == null) return;
    final pb = await _client();
    await pb
        .collection('chat_members')
        .update(memberId, body: <String, dynamic>{'muted': value});
    _setMutedLocally(roomId, value);
  }

  void _setMutedLocally(String roomId, bool value) {
    final next = <String>{...muted.value};
    value ? next.add(roomId) : next.remove(roomId);
    muted.value = next;
    unawaited(_syncTopics(rooms.value));
  }

  static Future<Set<String>> savedPushTopics() async =>
      (await AppStorage.instance.getStringList(StorageKeys.chatPushTopics) ??
              const <String>[])
          .toSet();

  Future<void> _syncTopics(List<ChatRoom> list) async {
    final wanted = <String>{
      if (_personalTopic.isNotEmpty) _personalTopic,
      for (final room in list)
        if (room.active &&
            room.kind == ChatRoomKind.section &&
            !muted.value.contains(room.id) &&
            room.pushTopic.isNotEmpty)
          room.pushTopic,
    };
    final saved = await savedPushTopics();
    await AppStorage.instance.setStringList(
      StorageKeys.chatPushTopics,
      wanted.toList(),
    );
    final fcm = FCMService.instance;
    await Future.wait(<Future<bool>>[
      for (final topic in wanted.difference(saved)) fcm.subscribeToTopic(topic),
      for (final topic in saved.difference(wanted))
        fcm.unsubscribeFromTopic(topic),
    ]);
  }

  DateTime? lastReadAt(String roomId) => _lastRead[roomId];

  Future<List<ChatMessage>> loadMessages(
    String roomId, {
    ChatMessage? before,
    ChatMessage? after,
  }) {
    final edge = before ?? after;
    return _page(
      roomId,
      edge == null
          ? ''
          : before != null
          ? '(created < {:at} || (created = {:at} && id < {:id}))'
          : '(created > {:at} || (created = {:at} && id > {:id}))',
      {if (edge != null) 'at': edge.created.toUtc(), 'id': edge?.id ?? ''},
    );
  }

  Future<List<ChatMessage>> loadNewer(
    String roomId,
    DateTime since, {
    String afterId = '',
  }) => _page(
    roomId,
    afterId.isEmpty
        ? 'created > {:at}'
        : '(created > {:at} || (created = {:at} && id > {:id}))',
    {'at': since.toUtc(), 'id': afterId},
    oldestFirst: true,
  );

  Future<List<ChatMessage>> searchMessages(String roomId, String query) =>
      _page(roomId, 'text ~ {:q}', {'q': query.trim()}, perPage: 30);

  Future<List<ChatMessage>> _page(
    String roomId,
    String condition,
    Map<String, dynamic> params, {
    bool oldestFirst = false,
    int perPage = pageSize,
  }) async {
    final pb = await _client();
    final cleared = _cleared[roomId];
    final result = await pb
        .collection('chat_messages')
        .getList(
          perPage: perPage,
          filter: pb.filter(
            [
              'room = {:room}',
              if (cleared != null) 'created > {:cleared}',
              if (condition.isNotEmpty) condition,
            ].join(' && '),
            {
              ...params,
              'room': roomId,
              if (cleared != null) 'cleared': cleared.toUtc(),
            },
          ),
          sort: oldestFirst ? 'created,id' : '-created,-id',
          expand: _messageExpand,
          skipTotal: true,
        );
    final messages = result.items
        .map((record) => ChatMessage.fromJson(record.toJson()))
        .toList();
    return oldestFirst ? messages : messages.reversed.toList();
  }

  Future<List<T>> _loadForMessages<T>(
    String collection,
    List<String> messageIds,
    T Function(Map<String, dynamic> json) fromJson,
  ) async {
    if (messageIds.isEmpty) return <T>[];
    final pb = await _client();
    final params = <String, dynamic>{};
    final parts = <String>[];
    for (var i = 0; i < messageIds.length; i++) {
      params['m$i'] = messageIds[i];
      parts.add('message = {:m$i}');
    }
    final records = await pb
        .collection(collection)
        .getFullList(filter: pb.filter(parts.join(' || '), params));
    return records.map((r) => fromJson(r.toJson())).toList();
  }

  Future<List<ChatReaction>> loadReactions(List<String> messageIds) =>
      _loadForMessages('chat_reactions', messageIds, ChatReaction.fromJson);

  Future<ChatMessage> send(
    ChatRoom room, {
    String text = '',
    List<Uint8List> images = const <Uint8List>[],
    String replyToId = '',
    List<String> mentions = const <String>[],
    List<String> pollOptions = const <String>[],
    ChatEvent? event,
    List<String> pdfNames = const <String>[],
    List<Uint8List> pdfs = const <Uint8List>[],
    String nonce = '',
  }) async {
    final pb = await _client();
    final compressed = await Future.wait(images.map(compressChatImage));
    final files = <http.MultipartFile>[
      for (final photo in compressed)
        http.MultipartFile.fromBytes('image', photo, filename: 'photo.jpg'),
      for (var i = 0; i < pdfs.length; i++)
        http.MultipartFile.fromBytes('file', pdfs[i], filename: pdfNames[i]),
    ];
    try {
      final record = await pb
          .collection('chat_messages')
          .create(
            body: <String, dynamic>{
              'room': room.id,
              'author': _me?.id ?? '',
              'text': text.trim(),
              if (replyToId.isNotEmpty) 'replyTo': replyToId,
              if (mentions.isNotEmpty) 'mentions': mentions,
              if (nonce.isNotEmpty) 'clientNonce': nonce,
              if (pollOptions.isNotEmpty)
                'poll': <String, dynamic>{'options': pollOptions},
              if (event != null) 'event': event.toJson(),
            },
            files: files,
            expand: _messageExpand,
          );
      return ChatMessage.fromJson(record.toJson());
    } on ClientException catch (error) {
      final ruleRejected = '${error.response['message']}'.startsWith(
        'Failed to create',
      );
      if (error.statusCode == 400 && room.slowSeconds > 0 && ruleRejected) {
        throw const ChatCooldownException();
      }
      throw ChatException(
        !room.active
            ? 'This room is read-only now.'
            : error.statusCode == 400
            ? _serverMessage(
                error.response['message'],
                'Could not send the message.',
              )
            : 'Could not send the message. Check your connection.',
      );
    }
  }

  Future<List<ChatVote>> loadVotes(List<String> messageIds) =>
      _loadForMessages('chat_votes', messageIds, ChatVote.fromJson);

  Future<void> vote(
    String messageId,
    int option,
    List<ChatVote> current,
  ) async {
    final pb = await _client();
    final me = _me?.id ?? '';
    final mine = current
        .where((v) => v.messageId == messageId && v.studentId == me)
        .firstOrNull;
    final votes = pb.collection('chat_votes');
    if (mine == null) {
      await votes.create(
        body: <String, dynamic>{
          'message': messageId,
          'student': me,
          'option': option,
        },
      );
    } else if (mine.option == option) {
      await votes.delete(mine.id);
    } else {
      await votes.update(mine.id, body: <String, dynamic>{'option': option});
    }
  }

  Future<void> pin(String roomId, String text) async {
    final pb = await _client();
    try {
      await pb.send(
        '/api/chat/pin',
        method: 'POST',
        body: <String, dynamic>{'room': roomId, 'text': text},
      );
    } on ClientException catch (error) {
      throw ChatException(
        _serverMessage(error.response['message'], 'Could not update the pin.'),
      );
    }
  }

  Future<void> toggleReaction(
    String messageId,
    String emoji,
    List<ChatReaction> current,
  ) async {
    final pb = await _client();
    final me = _me?.id ?? '';
    final mine = current.where(
      (r) => r.messageId == messageId && r.emoji == emoji && r.studentId == me,
    );
    if (mine.isNotEmpty) {
      await pb.collection('chat_reactions').delete(mine.first.id);
      return;
    }
    await pb
        .collection('chat_reactions')
        .create(
          body: <String, dynamic>{
            'message': messageId,
            'student': me,
            'emoji': emoji,
          },
        );
  }

  Future<void> report(
    String id,
    String reason, {
    String kind = 'message',
  }) async {
    final pb = await _client();
    try {
      await pb
          .collection('chat_reports')
          .create(
            body: <String, dynamic>{
              kind: id,
              'reporter': _me?.id ?? '',
              'reason': reason.trim(),
            },
          );
    } on ClientException catch (error) {
      throw ChatException(
        _serverMessage(
          error.response['message'],
          'You have already reported this $kind.',
        ),
      );
    }
  }

  Future<void> block(String studentId) async {
    final pb = await _client();
    if (blocked.value.contains(studentId)) return;
    await pb
        .collection('chat_blocks')
        .create(
          body: <String, dynamic>{
            'blocker': _me?.id ?? '',
            'blocked': studentId,
          },
        );
    blocked.value = <String>{...blocked.value, studentId};
  }

  Future<void> unblock(String studentId) async {
    final pb = await _client();
    final me = _me?.id ?? '';
    try {
      final record = await pb
          .collection('chat_blocks')
          .getFirstListItem(
            pb.filter('blocker = {:me} && blocked = {:blocked}', {
              'me': me,
              'blocked': studentId,
            }),
          );
      await pb.collection('chat_blocks').delete(record.id);
    } on ClientException catch (error) {
      if (error.statusCode != 404) rethrow;
    }
    blocked.value = <String>{...blocked.value}..remove(studentId);
  }

  Future<List<ChatAuthor>> loadBlockedStudents() async {
    final pb = await _client();
    final me = _me?.id ?? '';
    final records = await pb
        .collection('chat_blocks')
        .getFullList(
          filter: pb.filter('blocker = {:me}', {'me': me}),
          expand: 'blocked',
        );
    final students = records.map((record) {
      final json = record.toJson();
      final expand = json['expand'];
      final student = expand is Map && expand['blocked'] is Map
          ? (expand['blocked'] as Map).cast<String, dynamic>()
          : <String, dynamic>{'id': json['blocked']};
      return ChatAuthor.fromJson(student);
    }).toList();
    blocked.value = {for (final student in students) student.id};
    return students;
  }

  Future<void> markAllRead() async {
    final counts = unread.value;
    await Future.wait(<Future<void>>[
      for (final room in rooms.value)
        if ((counts[room.id] ?? 0) > 0)
          markRead(
            room.id,
            DateTime.fromMillisecondsSinceEpoch(room.lastMessageAt),
          ),
    ]);
  }

  Future<void> markRead(String roomId, DateTime latest) async {
    final memberId = _memberIds[roomId];
    final read = _lastRead[roomId];
    if (memberId == null || (read != null && !latest.isAfter(read))) return;
    final pb = await _client();
    await pb
        .collection('chat_members')
        .update(
          memberId,
          body: <String, dynamic>{
            'lastReadAt': latest.toUtc().toIso8601String(),
          },
        );
    _lastRead[roomId] = latest;
    unread.value = <String, int>{...unread.value, roomId: 0};
  }

  List<Map<String, dynamic>> _cachedList(String key) {
    try {
      final decoded = jsonDecode(
        AppStorage.instance.getStringSync(key) ?? '[]',
      );
      return decoded is List
          ? decoded
                .whereType<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList()
          : const <Map<String, dynamic>>[];
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  List<ChatMaterial> cachedMaterials() => _cachedList(
    StorageKeys.chatMaterials,
  ).map(ChatMaterial.fromJson).toList();

  Future<List<ChatMaterial>> loadMaterials() async {
    final pb = await _client();
    final records = await pb
        .collection('chat_materials')
        .getFullList(sort: '-helpful,-created');
    final items = [for (final record in records) record.toJson()];
    unawaited(
      AppStorage.instance.setString(
        StorageKeys.chatMaterials,
        jsonEncode(items),
      ),
    );
    return items.map(ChatMaterial.fromJson).toList();
  }

  Map<String, String> cachedHelpfulVotes() {
    try {
      final decoded = jsonDecode(
        AppStorage.instance.getStringSync(StorageKeys.chatMaterialVotes) ??
            '{}',
      );
      return decoded is Map
          ? <String, String>{
              for (final entry in decoded.entries)
                '${entry.key}': '${entry.value}',
            }
          : const <String, String>{};
    } catch (_) {
      return const <String, String>{};
    }
  }

  Future<Map<String, String>> loadHelpfulVotes() async {
    final pb = await _client();
    final records = await pb.collection('chat_material_votes').getFullList();
    final votes = <String, String>{
      for (final record in records)
        record.getStringValue('material'): record.id,
    };
    unawaited(
      AppStorage.instance.setString(
        StorageKeys.chatMaterialVotes,
        jsonEncode(votes),
      ),
    );
    return votes;
  }

  Future<String?> setHelpful(String materialId, String? voteId) async {
    final pb = await _client();
    final votes = pb.collection('chat_material_votes');
    if (voteId != null) {
      await votes.delete(voteId);
      return null;
    }
    final record = await votes.create(
      body: <String, dynamic>{'material': materialId, 'student': _me?.id ?? ''},
    );
    return record.id;
  }

  String materialUrl(ChatMaterial material) =>
      '${ApiConfig.pocketBaseUrl}/api/chat/material/${material.id}';

  Future<Map<String, String>> authHeaders() async => <String, String>{
    'Authorization': (await _client()).authStore.token,
  };

  Future<void> loadFacultyRatings({bool force = false}) async {
    final loaded = _facultyLoadedAt;
    if (!force &&
        loaded != null &&
        DateTime.now().difference(loaded) < _preloadInterval) {
      return;
    }
    final pb = await _client();
    final minimum = settings.value.reviewMinimum;
    final records = await pb.collection('chat_faculty').getFullList();
    facultyRatings.value = <String, ChatFaculty>{
      for (final record in records)
        record.getStringValue('initial').toUpperCase(): ChatFaculty.fromJson(
          <String, dynamic>{...record.toJson(), 'minimum': minimum},
        ),
    };
    _facultyLoadedAt = DateTime.now();
  }

  Future<ChatFacultyReviews> loadReviews({
    String roomId = '',
    String initial = '',
  }) async {
    final pb = await _client();
    final result = await pb.send(
      '/api/chat/reviews',
      query: <String, dynamic>{
        if (roomId.isNotEmpty) 'room': roomId,
        if (initial.isNotEmpty) 'faculty': initial,
      },
    );
    return ChatFacultyReviews.fromJson(
      result is Map ? result.cast<String, dynamic>() : <String, dynamic>{},
    );
  }

  Future<void> saveReview(
    String roomId,
    Map<String, int> ratings,
    String comment,
  ) => _reviewAction('/api/chat/review', <String, dynamic>{
    'room': roomId,
    ...ratings,
    'comment': comment,
  });

  Future<void> reportReview(String reviewId) => _reviewAction(
    '/api/chat/review/report',
    <String, dynamic>{'review': reviewId},
  );

  static String draftKey(String roomId) => 'chat:$roomId';

  List<SwapPost> cachedSwaps() =>
      _cachedList(StorageKeys.swapPosts).map(SwapPost.fromJson).toList();

  Future<List<SwapPost>> loadSwaps() async {
    final pb = await _client();
    final records = await pb
        .collection('swap_posts')
        .getFullList(
          filter: pb.filter('status = "open" || student = {:me}', {
            'me': _me?.id ?? '',
          }),
          sort: '-updated',
        );
    final items = [for (final record in records) record.toJson()];
    unawaited(
      AppStorage.instance.setString(StorageKeys.swapPosts, jsonEncode(items)),
    );
    return items.map(SwapPost.fromJson).toList();
  }

  Future<void> postSwap(int sectionId, List<int> wants) => _postAction(
    '/api/swap/post',
    <String, dynamic>{'sectionId': sectionId, 'wants': wants},
    attest: true,
  );

  Future<void> closeSwap(String postId, {required bool done}) => _postAction(
    '/api/swap/close',
    <String, dynamic>{'post': postId, 'done': done},
  );

  Future<ChatRoom?> requestSwap(String postId) =>
      _openPostRoom('/api/swap/request', postId);

  List<LostFoundPost> cachedLostFound() => _cachedList(
    StorageKeys.lostFoundPosts,
  ).map(LostFoundPost.fromJson).toList();

  Future<List<LostFoundPost>> loadLostFound() async {
    final pb = await _client();
    final records = await pb
        .collection('lostfound_posts')
        .getFullList(
          filter: pb.filter('status = "open" || student = {:me}', {
            'me': _me?.id ?? '',
          }),
          sort: '-created',
          expand: 'student',
        );
    final posts = records
        .map((r) => LostFoundPost.fromJson(r.toJson()))
        .toList();
    unawaited(
      AppStorage.instance.setString(
        StorageKeys.lostFoundPosts,
        jsonEncode([for (final post in posts) post.toJson()]),
      ),
    );
    return posts;
  }

  Future<LostFoundPost> postLostFound({
    required bool found,
    required String category,
    required String title,
    required DateTime when,
    String details = '',
    String place = '',
    String nowAt = '',
    bool isPrivate = false,
    List<Uint8List> photos = const <Uint8List>[],
  }) async {
    final pb = await _client();
    final compressed = await Future.wait(photos.map(compressChatImage));
    try {
      final record = await pb
          .collection('lostfound_posts')
          .create(
            body: <String, dynamic>{
              'student': _me?.id ?? '',
              'type': found ? 'found' : 'lost',
              'category': category,
              'title': title,
              'detailsText': details,
              'place': place,
              'nowAt': nowAt,
              'private': isPrivate,
              'when': when.toUtc().toIso8601String(),
              'status': 'open',
            },
            files: [
              for (final photo in compressed)
                http.MultipartFile.fromBytes(
                  'photos',
                  photo,
                  filename: 'photo.jpg',
                ),
            ],
          );
      return LostFoundPost.fromJson(record.toJson());
    } on ClientException catch (error) {
      throw ChatException(
        _serverMessage(error.response['message'], 'Please try again.'),
      );
    }
  }

  Future<void> resolveLostFound(String postId) async {
    final pb = await _client();
    try {
      await pb
          .collection('lostfound_posts')
          .update(postId, body: <String, dynamic>{'status': 'resolved'});
    } on ClientException catch (error) {
      throw ChatException(
        _serverMessage(error.response['message'], 'Please try again.'),
      );
    }
  }

  Future<void> deleteLostFound(String postId) async {
    final pb = await _client();
    try {
      await pb.collection('lostfound_posts').delete(postId);
    } on ClientException catch (error) {
      throw ChatException(
        _serverMessage(error.response['message'], 'Please try again.'),
      );
    }
  }

  Future<ChatRoom?> messageLostFound(String postId) =>
      _openPostRoom('/api/lostfound/message', postId);

  Future<ChatRoom?> _openPostRoom(String path, String postId) async {
    final pb = await _client();
    final Object? result;
    try {
      result = await pb.send(
        path,
        method: 'POST',
        headers: await _attestHeaders(pb, path),
        body: <String, dynamic>{'post': postId},
      );
    } on ClientException catch (error) {
      throw ChatException(
        _serverMessage(error.response['message'], 'Please try again.'),
      );
    }
    final roomId = result is Map ? '${result['room'] ?? ''}' : '';
    final list = await loadRooms(force: true);
    unawaited(keepRoomsLive());
    return list.where((room) => room.id == roomId).firstOrNull;
  }

  String lostFoundPhotoKey(LostFoundPost post, String name) =>
      '${ApiConfig.pocketBaseUrl}/api/files/lostfound_posts/'
      '${post.id}/${Uri.encodeComponent(name)}';

  Future<String> lostFoundPhotoUrl(LostFoundPost post, String name) async =>
      _withFileToken(await _client(), lostFoundPhotoKey(post, name));

  Future<void> unsend(String messageId) =>
      _postAction('/api/chat/unsend', <String, dynamic>{'message': messageId});

  Future<void> _reviewAction(String path, Map<String, dynamic> body) async {
    await _postAction(path, body);
    _facultyLoadedAt = null;
  }

  Future<Map<String, String>> _attestHeaders(PocketBase pb, String path) =>
      AppAttest.instance.headers('POST', pb.buildURL(path).path);

  Future<void> _postAction(
    String path,
    Map<String, dynamic> body, {
    bool attest = false,
  }) async {
    final pb = await _client();
    try {
      await pb.send(
        path,
        method: 'POST',
        headers: attest
            ? await _attestHeaders(pb, path)
            : const <String, String>{},
        body: body,
      );
    } on ClientException catch (error) {
      throw ChatException(
        _serverMessage(error.response['message'], 'Please try again.'),
      );
    }
  }

  String fileKey(ChatMessage message, String name) =>
      imageKey(message, name, thumb: false);

  Future<String> fileUrl(ChatMessage message, String name) =>
      imageUrl(message, name, thumb: false);

  String imageKey(ChatMessage message, String name, {bool thumb = true}) {
    final base =
        '${ApiConfig.pocketBaseUrl}/api/files/chat_messages/'
        '${message.id}/${Uri.encodeComponent(name)}';
    return thumb ? '$base?thumb=320x0' : base;
  }

  Future<String> imageUrl(
    ChatMessage message,
    String name, {
    bool thumb = true,
  }) async {
    return _withFileToken(
      await _client(),
      imageKey(message, name, thumb: thumb),
    );
  }

  Future<String> _withFileToken(PocketBase pb, String key) async {
    final issued = _fileTokenAt;
    if (issued == null ||
        DateTime.now().difference(issued) > _fileTokenLifetime) {
      _fileTokenAt = DateTime.now();
      _fileToken = pb.files.getToken().catchError((Object error) {
        _fileTokenAt = null;
        throw error;
      });
    }
    final token = await _fileToken!;
    final separator = key.contains('?') ? '&' : '?';
    return '$key${separator}token=${Uri.encodeQueryComponent(token)}';
  }

  Future<ChatWatch> watchRoom(
    String roomId, {
    required void Function(ChatMessage message) onMessage,
    required void Function(ChatReaction reaction, bool added) onReaction,
    required void Function(ChatVote vote, bool removed) onVote,
  }) async {
    final epoch = _liveEpoch;
    final pb = await _client();
    final inRoom = <String, dynamic>{
      'filter': pb.filter('message.room = {:room}', {'room': roomId}),
    };
    return _subscribe(pb, epoch, [
      (
        'chat_messages/*',
        _records((event) {
          final record = event.record;
          if (event.action == 'create' && record != null) {
            onMessage(ChatMessage.fromJson(record.toJson()));
          }
        }),
        {
          'expand': _messageExpand,
          'filter': pb.filter('room = {:room}', {'room': roomId}),
        },
      ),
      (
        'chat_reactions/*',
        _records((event) {
          final record = event.record;
          if (record == null || event.action == 'update') return;
          onReaction(
            ChatReaction.fromJson(record.toJson()),
            event.action == 'create',
          );
        }),
        inRoom,
      ),
      (
        'chat_votes/*',
        _records((event) {
          final record = event.record;
          if (record == null) return;
          onVote(ChatVote.fromJson(record.toJson()), event.action == 'delete');
        }),
        inRoom,
      ),
    ]);
  }

  Future<void> reset() async {
    _generation++;
    final closing = pause();
    final pb = _pb;
    _pb = null;
    _resumed = false;
    final saved = await savedPushTopics();
    await Future.wait(<Future<Object?>>[
      for (final topic in saved)
        FCMService.instance.unsubscribeFromTopic(topic),
      closing,
    ]);
    _persistTimer?.cancel();
    _prefetchTimer?.cancel();
    _prefetchedAt.clear();
    await Future.wait(<Future<void>>[
      for (final key in <String>[
        StorageKeys.chatPushTopics,
        StorageKeys.chatRoomsSnapshot,
        StorageKeys.chatRecent,
        StorageKeys.chatSettings,
        StorageKeys.chatScheduled,
        StorageKeys.chatUsed,
        StorageKeys.chatSession,
        StorageKeys.lostFoundPosts,
        StorageKeys.swapPosts,
        StorageKeys.chatMaterials,
        StorageKeys.chatMaterialVotes,
      ])
        AppStorage.instance.remove(key),
    ]);
    pb?.authStore.clear();
    _me = null;
    _personalTopic = '';
    _sessionAt = null;
    _fileToken = null;
    _fileTokenAt = null;
    _memberIds.clear();
    _lastRead.clear();
    _cleared.clear();
    _peerNames.clear();
    _roomTopics.clear();
    _recent.clear();
    _previews.clear();
    _retryAt = null;
    _retryDelay = _retryMin;
    _roomsLoadedAt = null;
    activeRoomId = null;
    rooms.value = const <ChatRoom>[];
    unread.value = const <String, int>{};
    blocked.value = const <String>{};
    muted.value = const <String>{};
    settings.value = ChatSettings.initial;
    facultyRatings.value = const <String, ChatFaculty>{};
    _facultyLoadedAt = null;
    await TokenStorage.instance.write(key: PreConnectStorageKeys.chatToken);
  }
}
