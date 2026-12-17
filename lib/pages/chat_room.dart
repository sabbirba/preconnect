import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:image_picker/image_picker.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/model/chat.dart';
import 'package:file_selector/file_selector.dart';
import 'package:preconnect/model/custom_schedule.dart';
import 'package:preconnect/pages/custom_sections/schedules_shared.dart';
import 'package:preconnect/pages/faculty_reviews.dart';
import 'package:preconnect/pages/friend_sections/friend_header.dart';
import 'package:preconnect/pages/lost_found.dart';
import 'package:preconnect/pages/shared_materials.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:share_plus/share_plus.dart';
import 'package:preconnect/tools/cached_image.dart';
import 'package:preconnect/tools/drafts.dart';
import 'package:preconnect/tools/ramadan.dart';
import 'package:preconnect/tools/image_cache.dart';
import 'package:preconnect/tools/time_utils.dart';

Future<void> openChatRoom(BuildContext context, ChatRoom room) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => ChatRoomPage(room: room)));

Future<void> openPostChat(
  BuildContext context, {
  required ChatRoom? existing,
  required Future<ChatRoom?> Function() create,
  required String failure,
}) async {
  if (existing != null) return openChatRoom(context, existing);
  try {
    final room = await create();
    if (!context.mounted) return;
    if (room == null) {
      showAppBanner('Could not open the chat. Try again.');
    } else {
      await openChatRoom(context, room);
    }
  } on ChatException catch (error) {
    showAppBanner(error.message);
  } catch (_) {
    showAppBanner(failure);
  }
}

class ChatRoomPage extends StatefulWidget {
  const ChatRoomPage({super.key, required this.room});

  final ChatRoom room;

  @override
  State<ChatRoomPage> createState() => _ChatRoomPageState();
}

class _ChatRoomPageState extends State<ChatRoomPage> {
  final ChatService _chat = ChatService.instance;
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final Map<String, ChatAuthor> _mentionPicks = <String, ChatAuthor>{};

  late List<ChatMessage> _messages = _chat.recent(_room.id).messages;
  late List<ChatReaction> _reactions = _chat.recent(_room.id).reactions;
  Future<ChatWatch>? _watch;
  ChatMessage? _replyTo;
  List<Uint8List> _images = const <Uint8List>[];
  List<_StagedPdf> _pdfs = const <_StagedPdf>[];
  late bool _loading = !_chat.hasRecent(_room.id);
  bool _loadingOlder = false;
  bool _loadingNewer = false;
  bool _hasMore = true;
  bool _hasNewer = false;
  bool _revealing = false;
  bool _tracksSeen = false;
  bool _awayFromLatest = false;
  int _newBelow = 0;
  DateTime? _unreadSince;
  DateTime? _seenUpTo;
  String? _anchorId;
  String? _firstUnreadId;
  String? _focusId;
  final GlobalKey _focusKey = GlobalKey();
  final Key _olderKey = UniqueKey();
  List<ChatReaction>? _indexedReactions;
  Map<String, List<ChatReaction>> _reactionIndex = const {};
  List<ChatVote>? _indexedVotes;
  Map<String, List<ChatVote>> _voteIndex = const {};
  String? _error;
  Timer? _readTimer;
  Timer? _cooldownTimer;
  bool _coolingDown = false;
  String? _timeShownFor;
  List<ChatVote> _votes = const <ChatVote>[];
  late int _moderatedAt = _room.moderatedAt;

  ChatRoom get _room => widget.room;

  bool get _isPair =>
      _room.kind == ChatRoomKind.direct || _room.kind == ChatRoomKind.swap;

  late String _peer = _chat.cachedPeerName(_room.id);

  String get _peerLabel {
    if (!_isPair) return '';
    var name = _peer;
    if (name.isEmpty) {
      final me = _chat.me?.id;
      name =
          _messages
              .where(
                (m) =>
                    m.author.id.isNotEmpty &&
                    m.author.id != me &&
                    m.author.name.trim().isNotEmpty,
              )
              .firstOrNull
              ?.author
              .name ??
          '';
    }
    return name.trim().isEmpty ? '' : posterLabel(name, mine: false);
  }

  Future<void> _loadPeer() async {
    try {
      final name = await _chat.peerName(_room);
      if (mounted) setState(() => _peer = name.isEmpty ? _peer : name);
    } catch (_) {}
  }

  String _headerSubtitle() {
    if (_room.kind == ChatRoomKind.swap) {
      final course = _room.title.replaceFirst(RegExp(r'\s*Swap$'), '');
      return course.isEmpty ? 'Course Swap' : 'Course Swap • $course';
    }
    if (_room.kind == ChatRoomKind.direct) {
      var topic = _chat.cachedTopic(_room.id);
      if (topic.isEmpty) {
        final parts = _room.key.split(':');
        final post = parts.length == 3
            ? _chat.cachedLostFound().where((p) => p.id == parts[1]).firstOrNull
            : null;
        final type = _room.title.split(':').first.trim();
        topic = [
          if (type == 'Lost' || type == 'Found') type,
          ?post?.category.trim(),
        ].where((v) => v.isNotEmpty).join(' • ');
      }
      return topic;
    }
    final count =
        _chat.rooms.value
            .where((room) => room.id == _room.id)
            .firstOrNull
            ?.memberCount ??
        _room.memberCount;
    return countLabel(count, 'Student');
  }

  int get _sectionDash =>
      _room.kind == ChatRoomKind.section ? _room.title.lastIndexOf('-') : -1;

  String get _headerTitle {
    if (_isPair && _peerLabel.isNotEmpty) return _peerLabel;
    return _sectionDash > 0
        ? _room.title.substring(0, _sectionDash)
        : _room.title;
  }

  @override
  void initState() {
    super.initState();
    _chat.activeRoomId = _room.id;
    _unreadSince = _chat.lastReadAt(_room.id);
    _scroll.addListener(_onScroll);
    _chat.rooms.addListener(_onRoomsChanged);
    _chat.live.addListener(_onLiveChanged);
    Drafts.instance.bind(_input, ChatService.draftKey(_room.id));
    unawaited(_load());
    if (_isPair) unawaited(_loadPeer());
  }

  @override
  void dispose() {
    if (_chat.activeRoomId == _room.id) _chat.activeRoomId = null;
    _chat.rooms.removeListener(_onRoomsChanged);
    _chat.live.removeListener(_onLiveChanged);
    if (!_hasNewer) {
      _chat.remember(
        _room.id,
        _messages.where((m) => !m.isPending).toList(),
        _reactions,
      );
    }
    if (_readTimer?.isActive ?? false) _markSeenRead();
    _readTimer?.cancel();
    _cooldownTimer?.cancel();
    unawaited(_watch?.then((watch) => watch.cancel()));
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  void _onRoomsChanged() {
    final current = _chat.rooms.value.where((room) => room.id == _room.id);
    final moderatedAt = current.firstOrNull?.moderatedAt ?? 0;
    if (moderatedAt <= _moderatedAt || !mounted) return;
    _moderatedAt = moderatedAt;
    setState(() {
      _messages = _messages.where((m) => m.isPending).toList();
      _reactions = const <ChatReaction>[];
    });
    unawaited(_load());
  }

  void _onLiveChanged() {
    if (!_chat.live.value) {
      _watch = null;
    } else if (_watch == null && mounted) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    try {
      final watch = _watch ??= _chat.watchRoom(
        _room.id,
        onMessage: _onIncoming,
        onReaction: _onReaction,
        onVote: _onVote,
      );
      unawaited(
        watch.then(
          (_) {},
          onError: (Object _) {
            if (identical(_watch, watch)) _watch = null;
          },
        ),
      );
      final sent = _messages.where((m) => !m.isPending).toList();
      final after = sent.isEmpty ? null : sent.last;
      final messages = await _chat.loadMessages(_room.id, after: after);
      if (!mounted) return;
      final fullPage = messages.length >= ChatService.pageSize;
      setState(() {
        _messages = after != null && fullPage
            ? _merged(messages, _messages.where((m) => m.isPending).toList())
            : _merged(messages, _messages);
        if (after == null || fullPage) _hasMore = fullPage;
        _loading = false;
        _error = null;
      });
      _loadOlderIfAllHidden();
      if (_hasNewer) {
        unawaited(_chat.scheduleEvents(_messages));
      } else {
        _chat.remember(
          _room.id,
          _messages.where((m) => !m.isPending).toList(),
          _reactions,
        );
      }
      unawaited(_loadExtras(_messages));
      await _showFirstUnread();
    } on ChatException catch (error) {
      _loadFailed(error.message);
    } catch (_) {
      _loadFailed(
        _messages.isEmpty
            ? 'Could not load messages.'
            : 'Offline. Showing stored data.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _loadFailed(String message) {
    if (!mounted) return;
    if (_messages.isEmpty) {
      setState(() => _error = message);
      return;
    }
    showAppBanner(message);
  }

  Future<void> _loadExtras(List<ChatMessage> messages) async {
    final ids = {
      for (final message in messages)
        if (!message.isPending) message.id,
    };
    final (reactions, votes) = await (
      _chat.loadReactions(ids.toList()),
      _chat.loadVotes(_pollIds(messages)),
    ).all;
    if (!mounted) return;
    setState(() {
      _reactions = <ChatReaction>[
        ...reactions,
        ..._reactions.where((r) => !ids.contains(r.messageId)),
      ];
      _votes = <ChatVote>[
        ...votes,
        ..._votes.where((v) => !ids.contains(v.messageId)),
      ];
    });
  }

  bool _isUnread(ChatMessage message, DateTime since) =>
      !message.isPending &&
      message.author.id != _chat.me?.id &&
      message.created.isAfter(since);

  Future<void> _showFirstUnread() async {
    if (_tracksSeen) return;
    final since = _unreadSince;
    final loaded = since == null
        ? null
        : _messages.where((m) => _isUnread(m, since)).firstOrNull;
    if (since != null && loaded != null) {
      final reachesBack = !_hasMore || !_messages.first.created.isAfter(since);
      final first = reachesBack
          ? loaded
          : (await _chat.loadNewer(
              _room.id,
              since,
            )).where((m) => _isUnread(m, since)).firstOrNull;
      if (first != null && mounted) {
        if (!reachesBack) await _openAt(first, highlight: false);
        setState(() => _firstUnreadId = first.id);
        await _reveal(first.id, highlight: false);
      }
    }
    if (mounted) setState(() => _tracksSeen = true);
  }

  Future<void> _openAt(ChatMessage target, {bool highlight = true}) async {
    final (older, newer) = await (
      _chat.loadMessages(_room.id, before: target),
      _chat.loadNewer(_room.id, target.created, afterId: target.id),
    ).all;
    if (!mounted) return;
    final window = <ChatMessage>[...older, target, ...newer];
    final reachesLatest = newer.length < ChatService.pageSize;
    setState(() {
      _messages = _merged(
        window,
        reachesLatest ? _messages.where((m) => m.isPending).toList() : [],
      );
      _hasMore = older.length >= ChatService.pageSize;
      _hasNewer = !reachesLatest;
      _anchorId = reachesLatest ? null : window.last.id;
      _newBelow = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_loadExtras(window));
    if (highlight) await _reveal(target.id);
  }

  Future<void> _reveal(String id, {bool highlight = true}) async {
    setState(() {
      _focusId = id;
      _revealing = true;
    });
    await WidgetsBinding.instance.endOfFrame;
    for (var step = 0; step < 400 && mounted && _scroll.hasClients; step++) {
      final target = _focusKey.currentContext;
      if (target != null && target.mounted) {
        if (step > 0 || highlight) {
          await Scrollable.ensureVisible(
            target,
            alignment: 0.5,
            duration: const Duration(milliseconds: 200),
          );
        }
        break;
      }
      final position = _scroll.position;
      if (position.pixels >= position.maxScrollExtent) break;
      _scroll.jumpTo(
        math.min(
          position.pixels + position.viewportDimension,
          position.maxScrollExtent,
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return;
    setState(() {
      _revealing = false;
      if (!highlight) _focusId = null;
    });
    if (highlight) {
      Timer(const Duration(seconds: 2), () {
        if (mounted && _focusId == id) setState(() => _focusId = null);
      });
    }
  }

  Future<void> _showLatest() async {
    if (_hasNewer) {
      final latest = await _chat.loadMessages(_room.id);
      if (!mounted) return;
      setState(() {
        _messages = _merged(
          latest,
          _messages.where((m) => m.isPending).toList(),
        );
        _hasMore = latest.length >= ChatService.pageSize;
        _hasNewer = false;
        _anchorId = null;
      });
      unawaited(_loadExtras(latest));
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || !_scroll.hasClients) return;
    await _scroll.animateTo(
      _scroll.position.minScrollExtent,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
    if (!mounted) return;
    setState(() {
      _newBelow = 0;
      _awayFromLatest = false;
    });
  }

  Future<void> _loadNewer() async {
    final last = _messages.where((m) => !m.isPending).lastOrNull;
    if (last == null || _loadingNewer) return;
    setState(() => _loadingNewer = true);
    try {
      final newer = await _chat.loadNewer(
        _room.id,
        last.created,
        afterId: last.id,
      );
      if (!mounted) return;
      setState(() {
        _messages = _merged(newer, _messages);
        _hasNewer = newer.length >= ChatService.pageSize;
        if (!_hasNewer) _newBelow = 0;
      });
      unawaited(_loadExtras(newer));
    } catch (_) {
      showAppBanner('Could not load newer messages.');
    } finally {
      if (mounted) setState(() => _loadingNewer = false);
    }
  }

  bool get _isAtLatest =>
      !_hasNewer &&
      (!_scroll.hasClients ||
          _scroll.position.pixels - _scroll.position.minScrollExtent < 600);

  void _noteSeen(ChatMessage message) {
    if (!_tracksSeen || message.isPending) return;
    final seen = _seenUpTo;
    if (seen != null && !message.created.isAfter(seen)) return;
    _seenUpTo = message.created;
    _readTimer?.cancel();
    _readTimer = Timer(const Duration(seconds: 2), _markSeenRead);
  }

  void _markSeenRead() {
    final seen = _seenUpTo;
    if (seen != null) unawaited(_chat.markRead(_room.id, seen));
  }

  Map<String, List<ChatReaction>> get _reactionsByMessage {
    if (!identical(_indexedReactions, _reactions)) {
      _indexedReactions = _reactions;
      _reactionIndex = _groupByMessage(_reactions, (r) => r.messageId);
    }
    return _reactionIndex;
  }

  Map<String, List<ChatVote>> get _votesByMessage {
    if (!identical(_indexedVotes, _votes)) {
      _indexedVotes = _votes;
      _voteIndex = _groupByMessage(_votes, (v) => v.messageId);
    }
    return _voteIndex;
  }

  static Map<String, List<T>> _groupByMessage<T>(
    List<T> items,
    String Function(T item) messageId,
  ) {
    final grouped = <String, List<T>>{};
    for (final item in items) {
      (grouped[messageId(item)] ??= <T>[]).add(item);
    }
    return grouped;
  }

  List<ChatMessage> _merged(
    List<ChatMessage> fresh,
    List<ChatMessage> current,
  ) {
    final byId = <String, ChatMessage>{
      for (final message in current) message.id: message,
      for (final message in fresh) message.id: message,
    };
    final sentNonces = <String>{
      for (final message in byId.values)
        if (message.nonce.isNotEmpty && !message.isPending) message.nonce,
    };
    final result = byId.values.where((message) {
      final isTemp = message.isPending && message.nonce.isNotEmpty;
      return !(isTemp && sentNonces.contains(message.nonce));
    }).toList();
    result.sort((a, b) {
      final order = a.created.compareTo(b.created);
      return order != 0 ? order : a.id.compareTo(b.id);
    });
    return result;
  }

  void _upsert(ChatMessage message) {
    if (!mounted) return;
    final without = _messages
        .where(
          (m) =>
              m.id != message.id &&
              !(message.nonce.isNotEmpty && m.nonce == message.nonce),
        )
        .toList();
    setState(() => _messages = _merged(<ChatMessage>[message], without));
  }

  List<String> _pollIds(List<ChatMessage> messages) => [
    for (final message in messages)
      if (message.isPoll && !message.isPending) message.id,
  ];

  void _onVote(ChatVote vote, bool removed) {
    if (!mounted) return;
    setState(() {
      _votes = <ChatVote>[
        ..._votes.where(
          (v) =>
              v.id != vote.id &&
              !(v.messageId == vote.messageId && v.studentId == vote.studentId),
        ),
        if (!removed) vote,
      ];
    });
  }

  Future<void> _vote(ChatMessage message, int option) async {
    final me = _chat.me?.id ?? '';
    final current = _votes;
    final mine = current
        .where((v) => v.messageId == message.id && v.studentId == me)
        .firstOrNull;
    _onVote(
      ChatVote(
        id: mine?.id ?? '',
        messageId: message.id,
        studentId: me,
        option: option,
      ),
      mine?.option == option,
    );
    try {
      await _chat.vote(message.id, option, current);
    } catch (_) {
      if (!mounted) return;
      setState(() => _votes = current);
      showAppBanner('Could not save your vote.');
    }
  }

  void _onIncoming(ChatMessage message) {
    if (!mounted) return;
    final follow = _anchorId != null && _isAtLatest;
    if (!_isAtLatest) setState(() => _newBelow++);
    if (_hasNewer) return;
    _upsert(message);
    unawaited(_chat.scheduleEvents(<ChatMessage>[message]));
    if (follow) unawaited(_showLatest());
  }

  void _loadOlderIfAllHidden() {
    final blocked = _chat.blocked.value;
    if (_hasMore && _messages.every((m) => blocked.contains(m.author.id))) {
      unawaited(_loadOlder());
    }
  }

  void _onReaction(ChatReaction reaction, bool added) {
    if (!mounted) return;
    setState(() {
      _reactions = <ChatReaction>[
        ..._reactions.where((r) => r.id != reaction.id),
        if (added) reaction,
      ];
    });
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final away = !_isAtLatest;
    if (away != _awayFromLatest || (!away && _newBelow > 0)) {
      setState(() {
        _awayFromLatest = away;
        if (!away) _newBelow = 0;
      });
    }
    if (_revealing) return;
    if (_hasMore &&
        !_loadingOlder &&
        position.pixels >= position.maxScrollExtent - 200) {
      unawaited(_loadOlder());
    }
    if (_hasNewer &&
        !_loadingNewer &&
        position.pixels <= position.minScrollExtent + 200) {
      unawaited(_loadNewer());
    }
  }

  Future<void> _loadOlder() async {
    if (_messages.isEmpty || _loadingOlder) return;
    setState(() => _loadingOlder = true);
    try {
      final older = await _chat.loadMessages(_room.id, before: _messages.first);
      if (!mounted) return;
      setState(() {
        _messages = <ChatMessage>[...older, ..._messages];
        _hasMore = older.length >= ChatService.pageSize;
        _loadingOlder = false;
      });
      unawaited(_loadExtras(older));
      _loadOlderIfAllHidden();
    } catch (_) {
      showAppBanner('Could not load older messages.');
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _addPhotos(ImageSource source) async {
    final picked = await pickPhotos(
      source,
      limit: _chat.settings.value.maxPhotos - _images.length,
    );
    if (picked.isNotEmpty && mounted) {
      setState(() => _images = <Uint8List>[..._images, ...picked]);
    }
  }

  List<String> _mentionIds(String text) => _mentionPicks.entries
      .where((entry) => text.contains('@${entry.value.name}'))
      .map((entry) => entry.key)
      .toList();

  bool _canSend(TextEditingValue value) =>
      !_coolingDown &&
      _room.active &&
      (value.text.trim().isNotEmpty || _images.isNotEmpty || _pdfs.isNotEmpty);

  void _startCooldown() {
    if (_room.slowSeconds <= 0 || !mounted) return;
    _cooldownTimer?.cancel();
    setState(() => _coolingDown = true);
    _cooldownTimer = Timer(Duration(seconds: _room.slowSeconds), () {
      if (mounted) setState(() => _coolingDown = false);
    });
  }

  void _send() {
    if (!_canSend(_input.value)) return;
    final text = _input.text.trim();
    final mentions = _mentionIds(text);
    if (_pdfs.isEmpty) {
      _post(text, images: _images, mentions: mentions);
      return;
    }
    _post(
      text,
      mentions: mentions,
      fileNames: [for (final pdf in _pdfs) pdf.name],
      files: [for (final pdf in _pdfs) pdf.bytes],
    );
  }

  void _post(
    String text, {
    List<Uint8List> images = const <Uint8List>[],
    List<String> mentions = const <String>[],
    List<String> pollOptions = const <String>[],
    ChatEvent? event,
    List<String> fileNames = const <String>[],
    List<Uint8List> files = const <Uint8List>[],
  }) {
    final me = _chat.me;
    if (me == null) return;
    final replyTo = _replyTo;
    final nonce = '${me.id}-${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = ChatMessage(
      id: nonce,
      roomId: _room.id,
      author: me,
      text: text,
      images: const <String>[],
      created: DateTime.now(),
      replyToId: replyTo?.id ?? '',
      replyAuthorName: replyTo?.author.name ?? '',
      replyText: replyTo == null
          ? ''
          : (replyTo.text.isEmpty ? 'Photo' : replyTo.text),
      mentions: mentions,
      nonce: nonce,
      status: ChatMessageStatus.sending,
      localImages: images,
      pollOptions: pollOptions,
      event: event,
      fileNames: fileNames,
      fileTitles: fileNames,
      localFiles: files,
    );
    _input.clear();
    _mentionPicks.clear();
    if (_hasNewer) unawaited(_showLatest());
    setState(() {
      _messages = <ChatMessage>[..._messages, optimistic];
      _images = const <Uint8List>[];
      _pdfs = const <_StagedPdf>[];
      _replyTo = null;
    });
    _startCooldown();
    _deliver(optimistic);
  }

  void _deliver(ChatMessage pending) {
    if (_scroll.hasClients && !_hasNewer) {
      _scroll.jumpTo(_scroll.position.minScrollExtent);
    }
    unawaited(
      _chat
          .send(
            _room,
            text: pending.text,
            images: pending.localImages,
            replyToId: pending.replyToId,
            mentions: pending.mentions,
            pollOptions: pending.pollOptions,
            event: pending.event,
            pdfNames: pending.fileNames,
            pdfs: pending.localFiles,
            nonce: pending.nonce,
          )
          .then(
            (sent) {
              _upsert(sent);
              _noteSeen(sent);
            },
            onError: (Object error) {
              _upsert(pending.copyWith(status: ChatMessageStatus.failed));
              if (error is ChatCooldownException || !mounted) return;
              showAppBanner(switch (error) {
                ChatException(:final message) => message,
                FormatException(:final message) => message,
                _ => 'Could not send the message.',
              });
            },
          ),
    );
  }

  void _retry(ChatMessage message) {
    if (message.status != ChatMessageStatus.failed) return;
    final retried = message.copyWith(status: ChatMessageStatus.sending);
    setState(
      () => _messages = <ChatMessage>[
        ..._messages.where((m) => m.id != message.id),
        retried,
      ],
    );
    _deliver(retried);
  }

  void _mention(ChatAuthor author) {
    _mentionPicks[author.id] = author;
    final text = _input.text;
    final prefix = text.isEmpty || text.endsWith(' ') ? '' : ' ';
    _input.text = '$text$prefix@${author.name} ';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
  }

  Future<void> _showActions(ChatMessage message) async {
    final me = _chat.me?.id;
    final isMine = message.author.id == me;
    await showAppBottomSheet<void>(
      context,
      title: 'Message',
      draggable: false,
      isScrollControlled: false,
      builder: (sheetContext, textPrimary, textSecondary) {
        Widget action(IconData icon, String label, VoidCallback onTap) {
          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                Navigator.of(sheetContext).pop();
                onTap();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(icon, size: 22, color: AppPalette.primary),
                    const Gap(6),
                    Text(
                      label,
                      style: TextStyle(fontSize: 12, color: textPrimary),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isMine)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final emoji in ChatService.reactionEmojis)
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(_toggleReaction(message, emoji));
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 26),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Row(
              children: [
                if (_room.active)
                  action(Icons.reply_rounded, 'Reply', () {
                    setState(() => _replyTo = message);
                  }),
                if (_room.active && !isMine)
                  action(Icons.alternate_email_rounded, 'Mention', () {
                    _mention(message.author);
                  }),
                if (message.text.isNotEmpty)
                  action(Icons.copy_rounded, 'Copy', () {
                    unawaited(
                      Clipboard.setData(ClipboardData(text: message.text)),
                    );
                    showAppBanner('Copied.');
                  }),
                if (!isMine)
                  action(Icons.flag_outlined, 'Report', () {
                    unawaited(_report(message));
                  }),
                if (isMine && _chat.settings.value.unsendEnabled)
                  action(Icons.delete_outline_rounded, 'Unsend', () {
                    unawaited(_confirmUnsend(message));
                  }),
                if (_canPin && message.text.isNotEmpty)
                  action(Icons.push_pin_outlined, 'Pin', () {
                    final event = message.event;
                    unawaited(
                      _setPin(
                        event == null
                            ? message.text
                            : '${message.text} • ${eventWhen(event)}',
                      ),
                    );
                  }),
                if (!isMine)
                  action(Icons.block_rounded, 'Block', () {
                    unawaited(_block(message.author));
                  }),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _toggleReaction(ChatMessage message, String emoji) async {
    try {
      await _chat.toggleReaction(message.id, emoji, _reactions);
    } catch (_) {
      showAppBanner('Could not save the reaction.');
    }
  }

  Future<void> _report(ChatMessage message) async {
    await showAppBottomSheet<void>(
      context,
      title: 'Report Message',
      draggable: false,
      isScrollControlled: true,
      fitContent: true,
      builder: (sheetContext, textPrimary, textSecondary) => _ReportSheet(
        draftKey: 'report:${message.id}',
        onSubmit: (reason) async {
          Navigator.of(sheetContext).pop();
          try {
            await _chat.report(message.id, reason);
            if (mounted) {
              showAppBanner('Reported to the moderators.');
            }
          } on ChatException catch (error) {
            showAppBanner(error.message);
          } catch (_) {
            showAppBanner('Could not send the report.');
          }
        },
      ),
    );
  }

  Future<void> _block(ChatAuthor author) async {
    await showAppConfirmationWithActionDialog(
      context,
      icon: Icons.block_rounded,
      title: 'Block Student?',
      message: 'You will no longer see messages from ${author.name}.',
      confirmLabel: 'Block',
      confirmColor: AppPalette.danger,
      onConfirm: () async {
        await _chat.block(author.id);
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _deleteChat() async {
    final deleted = await confirmDeleteChat(context, _room);
    if (deleted && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: _headerTitle,
      underHeader: true,
      subtitle: _headerSubtitle(),
      icon: Icons.chat_bubble_outline_rounded,
      actions: [
        HeaderActionButton(
          tooltip: 'Search Messages',
          icon: Icons.search_rounded,
          onTap: _openSearch,
        ),
        if (_isPair)
          HeaderActionButton(
            tooltip: 'Delete Chat',
            icon: Icons.delete_outline_rounded,
            onTap: _deleteChat,
          ),
        if (_room.kind == ChatRoomKind.section &&
            _chat.settings.value.reviewsEnabled)
          ValueListenableBuilder<List<ChatRoom>>(
            valueListenable: _chat.rooms,
            builder: (context, rooms, _) {
              final room =
                  rooms.where((room) => room.id == _room.id).firstOrNull ??
                  _room;
              if (room.facultyInitial.isEmpty) return const SizedBox.shrink();
              return HeaderActionButton(
                tooltip: 'Faculty Reviews',
                icon: Icons.star_outline_rounded,
                onTap: () => showFacultyReviews(
                  context,
                  initial: room.facultyInitial,
                  name: room.facultyName,
                  roomId: room.id,
                  canReview: room.active,
                ),
              );
            },
          ),
        if (_room.kind == ChatRoomKind.section && _room.active)
          ValueListenableBuilder<Set<String>>(
            valueListenable: _chat.muted,
            builder: (context, muted, _) {
              final isMuted = muted.contains(_room.id);
              return HeaderActionButton(
                tooltip: isMuted ? 'Unmute' : 'Mute',
                icon: isMuted
                    ? Icons.notifications_off_outlined
                    : Icons.notifications_none_rounded,
                onTap: () => _toggleMute(!isMuted),
              );
            },
          ),
      ],
      body: Column(
        children: [
          Expanded(
            child: ValueListenableBuilder<List<ChatRoom>>(
              valueListenable: _chat.rooms,
              builder: (context, rooms, messages) {
                final pinned =
                    rooms
                        .where((room) => room.id == _room.id)
                        .firstOrNull
                        ?.pinned ??
                    _room.pinned;
                if (pinned.isEmpty) return messages!;
                return Column(
                  children: [
                    Gap(AppTopInset.of(context)),
                    _PinnedNote(
                      text: pinned,
                      onUnpin: _canPin ? _confirmUnpin : null,
                    ),
                    Expanded(child: AppTopInset(value: 0, child: messages!)),
                  ],
                );
              },
              child: _buildMessages(),
            ),
          ),
          if (_room.active) _buildComposer() else const _ReadOnlyNotice(),
        ],
      ),
    );
  }

  bool get _canPin => _room.kind == ChatRoomKind.section && _room.active;

  bool get _canPoll =>
      _room.kind != ChatRoomKind.direct &&
      _room.kind != ChatRoomKind.swap &&
      _room.memberCount > 2;

  bool get _canShareEvents => _canPin;

  Future<void> _setPin(String text) async {
    final trimmed = text.length > ChatService.pinMaxLength;
    try {
      await _chat.pin(
        _room.id,
        trimmed ? text.substring(0, ChatService.pinMaxLength) : text,
      );
      if (mounted) {
        showAppBanner(
          text.isEmpty
              ? 'Unpinned.'
              : trimmed
              ? 'Pinned the first ${ChatService.pinMaxLength} characters.'
              : 'Pinned.',
        );
      }
    } on ChatException catch (error) {
      showAppBanner(error.message);
    } catch (_) {
      showAppBanner('Could not update the pin.');
    }
  }

  Future<void> _confirmUnsend(ChatMessage message) {
    return showAppConfirmationWithActionDialog(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Unsend Message?',
      message: 'Remove this message for everyone in the room?',
      confirmLabel: 'Unsend',
      confirmColor: AppPalette.danger,
      onConfirm: () => _unsend(message),
    );
  }

  Future<void> _unsend(ChatMessage message) async {
    final before = _messages;
    setState(
      () => _messages = _messages.where((m) => m.id != message.id).toList(),
    );
    try {
      await _chat.unsend(message.id);
    } catch (error) {
      if (!mounted) return;
      setState(() => _messages = before);
      showAppBanner(
        error is ChatException
            ? error.message
            : 'Could not unsend the message.',
      );
    }
  }

  Future<void> _confirmUnpin() {
    return showAppConfirmationWithActionDialog(
      context,
      icon: Icons.push_pin_outlined,
      title: 'Unpin Message?',
      message: 'Remove the pinned message for everyone in this section?',
      confirmLabel: 'Unpin',
      confirmColor: AppPalette.danger,
      onConfirm: () => _setPin(''),
    );
  }

  Future<void> _showAttachMenu() {
    final settings = _chat.settings.value;
    final photosFull = _images.length >= settings.maxPhotos;
    final attached = _images.isNotEmpty || _pdfs.isNotEmpty;
    return showAppBottomSheet<void>(
      context,
      title: 'Share',
      draggable: false,
      isScrollControlled: false,
      builder: (sheetContext, textPrimary, textSecondary) {
        void pick(VoidCallback action) {
          Navigator.of(sheetContext).pop();
          action();
        }

        final options = <Widget>[
          for (final (source, icon, label) in photoSources)
            _AttachOption(
              icon: icon,
              label: label,
              onTap: photosFull || _pdfs.isNotEmpty
                  ? null
                  : () => pick(() => _addPhotos(source)),
            ),
          if (settings.pdfsEnabled)
            _AttachOption(
              icon: Icons.picture_as_pdf_outlined,
              label: 'PDF',
              onTap:
                  _images.isEmpty &&
                      _pdfs.length < _chat.settings.value.maxFiles
                  ? () => pick(_pickPdf)
                  : null,
            ),
          if (settings.pollsEnabled && _canPoll)
            _AttachOption(
              icon: Icons.poll_outlined,
              label: 'Poll',
              onTap: attached ? null : () => pick(_createPoll),
            ),
          if (_canShareEvents)
            for (final kind in ChatEvent.kinds)
              _AttachOption(
                icon: _eventIcon(kind),
                label: personalSchedulesKindLabel(kind),
                onTap: attached ? null : () => pick(() => _createEvent(kind)),
              ),
        ];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceEvenly,
              runSpacing: 12,
              children: options,
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickPdf() async {
    final picked = await openFiles(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(
          label: 'PDF',
          extensions: <String>['pdf'],
          mimeTypes: <String>['application/pdf'],
          uniformTypeIdentifiers: <String>['com.adobe.pdf'],
        ),
      ],
    );
    if (picked.isEmpty || !mounted) return;
    final room = _chat.settings.value.maxFiles - _pdfs.length;
    final chosen = picked.take(room).toList();
    final contents = await Future.wait(
      chosen.map((file) => file.readAsBytes()),
    );
    if (!mounted) return;
    final staged = <_StagedPdf>[];
    for (var i = 0; i < chosen.length; i++) {
      if (contents[i].length > _chat.settings.value.maxFileBytes ||
          fileKindOf(contents[i]) != FileKind.pdf) {
        continue;
      }
      final name = chosen[i].name.toLowerCase().endsWith('.pdf')
          ? chosen[i].name
          : '${chosen[i].name}.pdf';
      staged.add((
        name: name.replaceAll(RegExp(r'[^A-Za-z0-9._ ()-]'), '_'),
        bytes: contents[i],
      ));
    }
    if (staged.length < picked.length) {
      showAppBanner(
        'Only PDFs can be sent, up to ${_chat.settings.value.maxFiles} '
        'at once and ${_chat.settings.value.maxFileMB} MB each.',
      );
    }
    if (staged.isEmpty) return;
    setState(() => _pdfs = <_StagedPdf>[..._pdfs, ...staged]);
  }

  Future<DateTime> _nextClassStart() async {
    final title = _room.title.trim();
    final dash = title.indexOf('-');
    final isRamadan = await RamadanTiming.isRamadan().timeout(
      const Duration(milliseconds: 400),
      onTimeout: () => false,
    );
    final next = personalSchedulesNextClassStart(
      ScheduleService().getStudentSectionsSync() ?? const [],
      courseCode: dash > 0 ? title.substring(0, dash) : title,
      sectionName: dash > 0 ? title.substring(dash + 1) : '',
      isRamadan: isRamadan,
    );
    if (next != null) return next;
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    return DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 9);
  }

  Future<void> _createEvent(String kind) async {
    final initialAt = await _nextClassStart();
    if (!mounted) return;
    return showAppBottomSheet<void>(
      context,
      title: 'Share ${personalSchedulesKindLabel(kind)}',
      draggable: false,
      isScrollControlled: true,
      fitContent: true,
      builder: (sheetContext, textPrimary, textSecondary) => _EventSheet(
        kind: kind,
        initialAt: initialAt,
        draftKey: 'event:${_room.id}:$kind',
        onShare: (event) {
          Navigator.of(sheetContext).pop();
          _startCooldown();
          _post(event.title, event: event);
        },
      ),
    );
  }

  Future<void> _createPoll() {
    return showAppBottomSheet<void>(
      context,
      title: 'New Poll',
      draggable: false,
      isScrollControlled: true,
      fitContent: true,
      builder: (sheetContext, textPrimary, textSecondary) => _PollSheet(
        draftKey: 'poll:${_room.id}',
        onCreate: (question, options) {
          Navigator.of(sheetContext).pop();
          _startCooldown();
          _post(question, pollOptions: options);
        },
      ),
    );
  }

  Future<void> _openSearch() async {
    final picked = await showAppBottomSheet<ChatMessage>(
      context,
      title: 'Search Messages',
      builder: (sheetContext, textPrimary, textSecondary) => _SearchSheet(
        roomId: _room.id,
        onPick: (message) => Navigator.of(sheetContext).pop(message),
      ),
    );
    if (picked != null && mounted) await _openAt(picked);
  }

  Future<void> _toggleMute(bool value) async {
    try {
      await _chat.setMuted(_room.id, value);
    } catch (_) {
      showAppBanner('Could not update notifications.');
    }
  }

  Widget _buildMessages() {
    if (_loading) return const AppLoading();
    if (_error != null) {
      return AppErrorState(
        title: 'Chat Unavailable',
        message: _error!,
        onRetry: () {
          setState(() => _loading = true);
          unawaited(_load());
        },
      );
    }
    return ValueListenableBuilder<Set<String>>(
      valueListenable: _chat.blocked,
      builder: (context, blocked, _) {
        final visible = _messages
            .where((m) => !blocked.contains(m.author.id))
            .toList();
        if (visible.isEmpty) {
          return const AppEmptyState(
            message: 'No messages yet.',
            icon: Icons.chat_bubble_outline_rounded,
          );
        }
        final anchor = _anchorId == null
            ? -1
            : visible.indexWhere((m) => m.id == _anchorId);
        final split = anchor < 0 ? visible.length : anchor + 1;
        final newerCount = visible.length - split;
        final list = CustomScrollView(
          controller: _scroll,
          reverse: true,
          center: _olderKey,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              sliver: SliverList.builder(
                itemCount: newerCount + (_loadingNewer ? 1 : 0),
                itemBuilder: (context, index) => index == newerCount
                    ? const AppLoading()
                    : _buildItem(visible, split + index),
              ),
            ),
            SliverPadding(
              key: _olderKey,
              padding: EdgeInsets.fromLTRB(
                12,
                AppTopInset.of(context) + 8,
                12,
                0,
              ),
              sliver: SliverList.builder(
                itemCount: split + (_loadingOlder ? 1 : 0),
                itemBuilder: (context, index) => index == split
                    ? const AppLoading()
                    : _buildItem(visible, split - 1 - index),
              ),
            ),
          ],
        );
        return Stack(
          children: [
            list,
            if (_awayFromLatest || _hasNewer)
              Positioned(
                right: 14,
                bottom: 10,
                child: _JumpToLatest(count: _newBelow, onTap: _showLatest),
              ),
          ],
        );
      },
    );
  }

  Widget _buildItem(List<ChatMessage> visible, int index) {
    final message = visible[index];
    _noteSeen(message);
    final me = _chat.me?.id ?? '';
    final previous = index > 0 ? visible[index - 1] : null;
    final next = index + 1 < visible.length ? visible[index + 1] : null;
    final newDay =
        previous == null ||
        !DateUtils.isSameDay(previous.created, message.created);
    final grouped = previous != null && _sameGroup(previous, message);
    final isFocus = message.id == _focusId;
    Widget bubble = _MessageBubble(
      message: message,
      isMine: message.author.id == me,
      showAuthor: !grouped,
      showTime: next == null || !_sameGroup(message, next),
      showFullTime: _timeShownFor == message.id,
      onTap: () => setState(
        () => _timeShownFor = _timeShownFor == message.id ? null : message.id,
      ),
      reactions: _reactionsByMessage[message.id] ?? const <ChatReaction>[],
      myId: me,
      votes: _votesByMessage[message.id] ?? const <ChatVote>[],
      onVote: (option) => _vote(message, option),
      onLongPress: message.isPending ? null : () => _showActions(message),
      onReact: (emoji) => _toggleReaction(message, emoji),
      onRetry: () => _retry(message),
    );
    if (isFocus) {
      bubble = AnimatedContainer(
        key: _focusKey,
        duration: const Duration(milliseconds: 300),
        decoration: BoxDecoration(
          color: AppPalette.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: bubble,
      );
    }
    final isFirstUnread = message.id == _firstUnreadId;
    if (!newDay && !isFirstUnread) return bubble;
    return Column(
      children: [
        if (newDay) _ListLabel(label: _dayLabel(message.created)),
        if (isFirstUnread)
          const _ListLabel(label: 'New Messages', color: AppPalette.primary),
        bubble,
      ],
    );
  }

  bool _sameGroup(ChatMessage earlier, ChatMessage later) =>
      earlier.author.id == later.author.id &&
      DateUtils.isSameDay(earlier.created, later.created) &&
      later.created.difference(earlier.created).inMinutes < 5;

  Widget _buildComposer() {
    final textSecondary = AppPalette.textSecondary(context);
    return TextFieldTapRegion(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          4,
          12,
          MediaQuery.viewInsetsOf(context).bottom > 0
              ? 8
              : AppGlass.sheetBottom(context),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_replyTo != null)
              _ComposerBanner(
                icon: Icons.reply_rounded,
                label:
                    'Replying to ${_replyTo!.author.name}: ${_replyTo!.text.isEmpty ? 'Photo' : _replyTo!.text}',
                onClear: () => setState(() => _replyTo = null),
              ),
            if (_images.isNotEmpty)
              AttachedPhotos(
                images: _images,
                onRemove: (index) => setState(
                  () => _images = <Uint8List>[..._images]..removeAt(index),
                ),
              ),
            if (_pdfs.isNotEmpty)
              _AttachedFiles(
                files: _pdfs,
                onRemove: (index) => setState(
                  () => _pdfs = <_StagedPdf>[..._pdfs]..removeAt(index),
                ),
              ),
            Row(
              children: [
                AppGlassIconButton(
                  icon: Icons.add_rounded,
                  tooltip: 'Share',
                  size: 40,
                  onTap: _coolingDown ? null : _showAttachMenu,
                ),
                const Gap(8),
                Expanded(
                  child: CallbackShortcuts(
                    bindings: <ShortcutActivator, VoidCallback>{
                      const SingleActivator(LogicalKeyboardKey.enter): _send,
                    },
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: _chat.settings.value.maxTextLength,
                      textCapitalization: TextCapitalization.sentences,
                      spellCheckConfiguration: appSpellCheck,
                      decoration: appInputDecoration(
                        context,
                        hintText: 'Message',
                        borderRadius: 22,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (context, value, _) {
                    final canSend = _canSend(value);
                    return Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: AppGlassIconButton(
                        icon: Icons.send_rounded,
                        tooltip: 'Send',
                        size: 40,
                        color: canSend ? AppPalette.primary : textSecondary,
                        onTap: canSend ? _send : null,
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.draftKey, required this.onSubmit});

  final String draftKey;
  final Future<void> Function(String reason) onSubmit;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final TextEditingController _reason = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Drafts.instance.bind(_reason, widget.draftKey);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    final minLength = ChatService.instance.settings.value.reportReasonMin;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + 12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Tell the moderators what is wrong. Be specific — at least '
              '$minLength characters.',
              style: TextStyle(fontSize: 13, color: textSecondary),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _reason,
            builder: (context, value, _) {
              final enough = value.text.trim().length >= minLength;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _reason,
                    minLines: 4,
                    maxLines: 8,
                    maxLength: 500,
                    textCapitalization: TextCapitalization.sentences,
                    spellCheckConfiguration: appSpellCheck,
                    decoration: appInputDecoration(context, hintText: 'Reason'),
                  ),
                  const Gap(12),
                  AppActionButton.filled(
                    label: 'Report',
                    backgroundColor: AppPalette.danger,
                    onPressed: (!enough || _busy)
                        ? null
                        : () async {
                            setState(() => _busy = true);
                            final reason = _reason.text.trim();
                            Drafts.instance.clear(widget.draftKey);
                            await widget.onSubmit(reason);
                          },
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

String _dayLabel(DateTime day) => formatRelativeDayLabel(
  day,
  includeYesterday: true,
  fallback: AppTime.formatLongDate,
);

class _ListLabel extends StatelessWidget {
  const _ListLabel({required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Center(
        child: DecoratedBox(
          decoration: AppGlass.decorate(
            context,
            BoxDecoration(
              color: AppPalette.card(context),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppGlass.rim(context), width: 0.5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color ?? AppPalette.textSecondary(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.roomId, required this.onPick});

  final String roomId;
  final ValueChanged<ChatMessage> onPick;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  static const int _minLength = 2;

  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  List<ChatMessage> _results = const <ChatMessage>[];
  String _searched = '';
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _query.addListener(_onChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged() {
    _debounce?.cancel();
    final text = _query.text.trim();
    setState(() {
      if (text.length < _minLength) {
        _results = const <ChatMessage>[];
        _searched = '';
      }
    });
    if (text.length < _minLength || text == _searched) return;
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_search(text)),
    );
  }

  Future<void> _search(String text) async {
    setState(() => _searching = true);
    try {
      final found = await ChatService.instance.searchMessages(
        widget.roomId,
        text,
      );
      if (!mounted || _query.text.trim() != text) return;
      setState(() {
        _results = found.reversed.toList();
        _searched = text;
      });
    } catch (_) {
      showAppBanner('Could not search right now.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    return ListView(
      controller: bottomSheetScrollController(context),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        AppSearchField(
          controller: _query,
          query: _query.text,
          hintText: 'Search',
          autofocus: true,
        ),
        const Gap(12),
        if (_searching)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(child: AppSpinner(size: 22, strokeWidth: 2.4)),
          )
        else if (_searched.isNotEmpty && _results.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text(
                'No messages found.',
                style: TextStyle(color: textSecondary),
              ),
            ),
          ),
        for (final message in _results)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => widget.onPick(message),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FriendAvatar(
                    name: message.author.name,
                    photoUrl: message.author.photo,
                    size: 36,
                    radius: 18,
                  ),
                  const Gap(10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                message.author.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              _dayLabel(message.created),
                              style: TextStyle(
                                fontSize: 12,
                                color: textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const Gap(2),
                        Text(
                          message.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: textPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _JumpToLatest extends StatelessWidget {
  const _JumpToLatest({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: AppGlass.enabled
              ? AppGlass.solid(context)
              : Theme.of(context).colorScheme.surface,
          elevation: 0,
          shape: AppGlass.enabled
              ? CircleBorder(side: BorderSide(color: AppGlass.rim(context)))
              : const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: const SizedBox.square(
              dimension: HeaderActionButton.size,
              child: AppIcon(
                Icons.keyboard_arrow_down_rounded,
                size: HeaderActionButton.iconSize,
                color: AppPalette.primary,
              ),
            ),
          ),
        ),
        if (count > 0)
          Positioned(top: -4, right: -4, child: UnreadCountPill(count: count)),
      ],
    );
  }
}

class _ComposerBanner extends StatelessWidget {
  const _ComposerBanner({
    required this.icon,
    required this.label,
    required this.onClear,
  });

  final IconData icon;
  final String label;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    return Row(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppIcon(icon, size: 16, color: AppPalette.primary),
        ),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
        ),
        IconButton(
          tooltip: 'Remove',
          visualDensity: VisualDensity.compact,
          onPressed: onClear,
          icon: AppIcon(Icons.close_rounded, size: 18, color: textSecondary),
        ),
      ],
    );
  }
}

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({
    required this.urls,
    required this.thumbs,
    required this.urlKeys,
    required this.thumbKeys,
    required this.page,
  });

  final List<String> urls;
  final List<String> thumbs;
  final List<String> urlKeys;
  final List<String> thumbKeys;
  final ValueNotifier<int> page;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _pages = PageController(
    initialPage: widget.page.value,
  );

  static const double _thumbSize = 52;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: widget.urls.length,
            onPageChanged: (index) => widget.page.value = index,
            itemBuilder: (context, index) => InteractiveViewer(
              child: Center(
                child: CachedImage(
                  url: widget.urls[index],
                  cacheKey: widget.urlKeys[index],
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ),
        if (widget.urls.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SizedBox(
              height: _thumbSize,
              child: ValueListenableBuilder<int>(
                valueListenable: widget.page,
                builder: (context, current, _) => Center(
                  child: ListView.separated(
                    shrinkWrap: true,
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.thumbs.length,
                    separatorBuilder: (_, _) => const Gap(8),
                    itemBuilder: (context, index) => GestureDetector(
                      onTap: () => _pages.animateToPage(
                        index,
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOutCubic,
                      ),
                      child: Container(
                        width: _thumbSize,
                        height: _thumbSize,
                        foregroundDecoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: index == current
                                ? AppPalette.primary
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Opacity(
                            opacity: index == current ? 1 : 0.55,
                            child: CachedImage(
                              url: widget.thumbs[index],
                              cacheKey: widget.thumbKeys[index],
                              fit: BoxFit.cover,
                              width: _thumbSize,
                              height: _thumbSize,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

List<(ImageSource, IconData, String)> get photoSources => [
  if (ImagePicker().supportsImageSource(ImageSource.camera))
    (ImageSource.camera, Icons.photo_camera_outlined, 'Camera'),
  (ImageSource.gallery, Icons.photo_library_outlined, 'Photos'),
];

Future<List<Uint8List>> pickPhotos(
  ImageSource source, {
  required int limit,
}) async {
  if (limit <= 0) return const [];
  final picker = ImagePicker();
  try {
    final files = source == ImageSource.camera
        ? [?await picker.pickImage(source: source)]
        : await picker.pickMultiImage(limit: limit > 1 ? limit : 2);
    return await Future.wait(
      files.take(limit).map((file) => file.readAsBytes()),
    );
  } on PlatformException catch (error) {
    showAppBanner(
      error.code.contains('denied')
          ? 'Allow ${source == ImageSource.camera ? 'camera' : 'photo'} access in Settings.'
          : 'Could not add the photo.',
    );
    return const [];
  }
}

class AttachedPhotos extends StatelessWidget {
  const AttachedPhotos({
    super.key,
    required this.images,
    required this.onRemove,
    this.padding = const EdgeInsets.fromLTRB(12, 10, 12, 6),
  });

  final List<Uint8List> images;
  final ValueChanged<int> onRemove;
  final EdgeInsets padding;

  static const double _size = 56;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final card = AppPalette.card(context);
    return Padding(
      padding: padding,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var index = 0; index < images.length; index++)
              Stack(
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.memory(
                      images[index],
                      width: _size,
                      height: _size,
                      fit: BoxFit.cover,
                      cacheWidth: (_size * 3).round(),
                    ),
                  ),
                  Positioned(
                    top: -6,
                    right: -6,
                    child: Semantics(
                      button: true,
                      label: 'Remove Photo',
                      child: GestureDetector(
                        onTap: () => onRemove(index),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: textPrimary,
                            shape: BoxShape.circle,
                            border: Border.all(color: card, width: 1.5),
                          ),
                          child: AppIcon(
                            Icons.close_rounded,
                            size: 13,
                            color: card,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

typedef _StagedPdf = ({String name, Uint8List bytes});

class _AttachedFiles extends StatelessWidget {
  const _AttachedFiles({required this.files, required this.onRemove});

  final List<_StagedPdf> files;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: files.length,
          separatorBuilder: (context, index) => const Gap(8),
          itemBuilder: (context, index) => Container(
            padding: const EdgeInsets.only(left: 10),
            decoration: AppGlass.decorate(
              context,
              BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: textSecondary.withValues(alpha: 0.3)),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppIcon(
                  Icons.picture_as_pdf_outlined,
                  size: 16,
                  color: AppPalette.primary,
                ),
                const Gap(6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    files[index].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppPalette.textPrimary(context),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove PDF',
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  onPressed: () => onRemove(index),
                  icon: AppIcon(Icons.close_rounded, color: textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadOnlyNotice extends StatelessWidget {
  const _ReadOnlyNotice();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 6, 14, AppGlass.sheetBottom(context)),
      child: Text(
        'This room is from a past semester and is read-only.',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          color: AppPalette.textSecondary(context),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.isMine,
    required this.showAuthor,
    required this.showTime,
    required this.showFullTime,
    required this.onTap,
    required this.reactions,
    required this.votes,
    required this.onVote,
    required this.myId,
    required this.onLongPress,
    required this.onReact,
    required this.onRetry,
  });

  final ChatMessage message;
  final bool isMine;
  final bool showAuthor;
  final bool showTime;
  final bool showFullTime;
  final VoidCallback onTap;
  final List<ChatReaction> reactions;
  final List<ChatVote> votes;
  final ValueChanged<int> onVote;
  final String myId;
  final VoidCallback? onLongPress;
  final void Function(String emoji) onReact;
  final VoidCallback onRetry;

  static const double _avatarSize = 32;
  static const double _inset = 12;
  static const EdgeInsets _metaPadding = EdgeInsets.fromLTRB(
    _inset,
    3,
    _inset,
    0,
  );

  Widget _fileCards({bool framed = true}) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < message.fileNames.length; i++) ...[
        if (i > 0) const Gap(4),
        _FileCard(
          message: message,
          name: message.fileNames[i],
          title: message.fileTitle(i),
          bytes: i < message.localFiles.length
              ? message.localFiles[i].length
              : null,
          framed: framed,
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final borderColor = isMine
        ? AppPalette.primary.withValues(alpha: 0.5)
        : textSecondary.withValues(alpha: 0.3);
    final counts = <String, int>{};
    for (final reaction in reactions) {
      counts[reaction.emoji] = (counts[reaction.emoji] ?? 0) + 1;
    }
    final mine = reactions
        .where((r) => r.studentId == myId)
        .map((r) => r.emoji)
        .toSet();
    final hasReply =
        message.replyToId.isNotEmpty && message.replyText.isNotEmpty;
    final filesOnly = message.hasFile && !hasReply && message.text.isEmpty;
    final hasText =
        !filesOnly && (hasReply || message.text.isNotEmpty || message.hasFile);
    final bubble = GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: isMine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (message.hasImage) _ChatPhotos(message: message),
          if (message.hasImage && hasText) const Gap(4),
          if (filesOnly) _fileCards(),
          if (hasText)
            Container(
              constraints: BoxConstraints(maxWidth: _bubbleMaxWidth(context)),
              padding: const EdgeInsets.symmetric(
                horizontal: _inset,
                vertical: 8,
              ),
              decoration: AppGlass.decorate(
                context,
                BoxDecoration(
                  borderRadius: BorderRadius.circular(_ChatPhotos.radius),
                  border: Border.all(color: borderColor),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hasReply)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.only(left: 8),
                      decoration: const BoxDecoration(
                        border: Border(
                          left: BorderSide(color: AppPalette.primary, width: 2),
                        ),
                      ),
                      child: Text(
                        '${message.replyAuthorName}: ${message.replyText}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ),
                  if (message.hasFile) _fileCards(framed: false),
                  if (message.hasFile && message.text.isNotEmpty) const Gap(8),
                  if (message.event != null)
                    _EventCard(
                      event: message.event!,
                      enabled: !message.isPending,
                    )
                  else if (message.isPoll)
                    _PollCard(
                      message: message,
                      votes: votes,
                      myId: myId,
                      onVote: message.isPending ? null : onVote,
                    )
                  else if (message.text.isNotEmpty)
                    _LinkText(
                      text: message.text,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        color: textPrimary,
                      ),
                    ),
                  if (message.preview != null)
                    _LinkPreviewCard(preview: message.preview!),
                ],
              ),
            ),
        ],
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: showAuthor ? 10 : 2),
      child: Row(
        mainAxisAlignment: isMine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isMine)
            SizedBox(
              width: _avatarSize + 8,
              child: showAuthor
                  ? Align(
                      alignment: Alignment.topLeft,
                      child: FriendAvatar(
                        name: message.author.name,
                        photoUrl: message.author.photo,
                        size: _avatarSize,
                        radius: _avatarSize / 2,
                      ),
                    )
                  : null,
            ),
          Flexible(
            child: Column(
              crossAxisAlignment: isMine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (showAuthor && !isMine)
                  Padding(
                    padding: const EdgeInsets.only(left: _inset, bottom: 3),
                    child: Text(
                      message.author.name,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: textSecondary,
                      ),
                    ),
                  ),
                bubble,
                if (counts.isNotEmpty ||
                    showTime ||
                    showFullTime ||
                    (isMine && message.isPending))
                  Padding(
                    padding: _metaPadding,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      alignment: isMine
                          ? WrapAlignment.end
                          : WrapAlignment.start,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final entry in counts.entries)
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: isMine ? null : () => onReact(entry.key),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: AppGlass.decorate(
                                context,
                                BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  color: AppPalette.card(context),
                                  border: Border.all(
                                    color: mine.contains(entry.key)
                                        ? AppPalette.primary
                                        : textSecondary.withValues(alpha: 0.2),
                                  ),
                                ),
                              ),
                              child: Text(
                                '${entry.key} ${entry.value}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: textPrimary,
                                ),
                              ),
                            ),
                          ),
                        if (showTime || showFullTime)
                          Text(
                            showFullTime
                                ? '${AppTime.formatLongDate(message.created.toLocal())} • ${AppTime.formatDateTime(message.created)}'
                                : AppTime.formatDateTime(message.created),
                            style: TextStyle(
                              fontSize: 10,
                              color: textSecondary,
                            ),
                          ),
                        if (isMine &&
                            message.status == ChatMessageStatus.sending)
                          AppIcon(
                            Icons.schedule_rounded,
                            size: 12,
                            color: textSecondary,
                          ),
                        if (isMine &&
                            message.status == ChatMessageStatus.failed)
                          InkWell(
                            onTap: onRetry,
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppIcon(
                                  Icons.error_outline_rounded,
                                  size: 12,
                                  color: AppPalette.danger,
                                ),
                                Gap(4),
                                Text(
                                  'Not Sent • Tap to Retry',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppPalette.danger,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatPhotos extends StatelessWidget {
  const _ChatPhotos({required this.message});

  final ChatMessage message;

  static const double _gap = 4;
  static const double radius = 16;

  @override
  Widget build(BuildContext context) {
    final local = message.isPending && message.localImages.isNotEmpty;
    final count = local ? message.localImages.length : message.images.length;
    final width = _bubbleMaxWidth(context);
    final size = count == 1 ? width : (width - _gap) / 2;
    return SizedBox(
      width: width,
      child: Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [
          if (local)
            for (final bytes in message.localImages)
              _LocalImage(bytes: bytes, size: size)
          else
            for (final name in message.images)
              _ChatImage(message: message, name: name, size: size),
        ],
      ),
    );
  }
}

class _LocalImage extends StatelessWidget {
  const _LocalImage({required this.bytes, required this.size});

  final Uint8List bytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(_ChatPhotos.radius),
      child: Opacity(
        opacity: 0.7,
        child: Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
        ),
      ),
    );
  }
}

class _ChatImage extends StatefulWidget {
  const _ChatImage({
    required this.message,
    required this.name,
    required this.size,
  });

  final ChatMessage message;
  final String name;
  final double size;

  @override
  State<_ChatImage> createState() => _ChatImageState();
}

class _ChatImageState extends State<_ChatImage> {
  late final Future<String> _thumb = ChatService.instance.imageUrl(
    widget.message,
    widget.name,
  );
  late final String _thumbKey = ChatService.instance.imageKey(
    widget.message,
    widget.name,
  );

  Future<void> _openFull() async {
    final message = widget.message;
    final chat = ChatService.instance;
    final (urls, thumbs) = await (
      Future.wait(
        message.images.map(
          (name) => chat.imageUrl(message, name, thumb: false),
        ),
      ),
      Future.wait(message.images.map((name) => chat.imageUrl(message, name))),
    ).all;
    final urlKeys = <String>[
      for (final name in message.images)
        chat.imageKey(message, name, thumb: false),
    ];
    final thumbKeys = <String>[
      for (final name in message.images) chat.imageKey(message, name),
    ];
    if (!mounted) return;
    final page = ValueNotifier<int>(message.images.indexOf(widget.name));
    final title = ValueNotifier<String>('');
    void updateTitle() => title.value = urls.length == 1
        ? 'Photo'
        : 'Photo ${page.value + 1} of ${urls.length}';
    updateTitle();
    page.addListener(updateTitle);
    await showAppBottomSheet<void>(
      context,
      title: 'Photo',
      liveTitle: title,
      initialChildSize: 0.9,
      draggable: false,
      actions: [
        Builder(
          builder: (buttonContext) => AppSheetIconButton(
            tooltip: 'Save',
            icon: Icons.adaptive.share,
            onPressed: () => _save(
              buttonContext,
              urls[page.value],
              urlKeys[page.value],
              message.images[page.value],
            ),
          ),
        ),
      ],
      builder: (sheetContext, textPrimary, textSecondary) => _PhotoViewer(
        urls: urls,
        thumbs: thumbs,
        urlKeys: urlKeys,
        thumbKeys: thumbKeys,
        page: page,
      ),
    );
    page.dispose();
    title.dispose();
  }

  Future<void> _save(
    BuildContext buttonContext,
    String url,
    String cacheKey,
    String name,
  ) async {
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      final file = await AppImageCache.instance.getSingleFile(
        url,
        key: cacheKey,
      );
      final bytes = await file.readAsBytes();
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'image/jpeg', name: name)],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (buttonContext.mounted) {
        showAppBanner('Could not save the photo.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _thumb,
      builder: (context, snapshot) {
        final url = snapshot.data;
        return GestureDetector(
          onTap: url == null ? null : _openFull,
          child: Container(
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_ChatPhotos.radius),
              border: Border.all(
                color: AppPalette.textSecondary(context).withValues(alpha: 0.3),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_ChatPhotos.radius),
              child: SizedBox(
                width: widget.size,
                height: widget.size,
                child: url == null
                    ? const Center(child: AppSpinner(size: 20))
                    : CachedImage(
                        url: url,
                        cacheKey: _thumbKey,
                        fit: BoxFit.cover,
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PinnedNote extends StatelessWidget {
  const _PinnedNote({required this.text, required this.onUnpin});

  final String text;
  final VoidCallback? onUnpin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: AppCard(
        padding: EdgeInsets.fromLTRB(14, 10, onUnpin == null ? 14 : 4, 10),
        child: Row(
          children: [
            Expanded(
              child: _LinkText(
                text: text,
                maxLines: 3,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: AppPalette.textPrimary(context),
                ),
              ),
            ),
            if (onUnpin != null)
              IconButton(
                tooltip: 'Unpin',
                visualDensity: VisualDensity.compact,
                onPressed: onUnpin,
                icon: AppIcon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppPalette.textSecondary(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String eventWhen(ChatEvent event) =>
    '${AppTime.formatDayMonth(event.at)} • ${AppTime.formatDateTime(event.at)}';

IconData _eventIcon(String kind) => switch (kind) {
  'quiz' => Icons.quiz_outlined,
  'assignment' => Icons.assignment_outlined,
  _ => Icons.alarm_rounded,
};

class _AttachOption extends StatelessWidget {
  const _AttachOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = enabled
        ? AppPalette.primary
        : AppPalette.textSecondary(context);
    return SizedBox(
      width: 84,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              SizedBox(
                width: 52,
                height: 52,
                child: AppIcon(icon, color: color, size: 24),
              ),
              const Gap(6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: enabled
                      ? AppPalette.textPrimary(context)
                      : AppPalette.textSecondary(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventSheet extends StatefulWidget {
  const _EventSheet({
    required this.kind,
    required this.initialAt,
    required this.draftKey,
    required this.onShare,
  });

  final String kind;
  final DateTime initialAt;
  final String draftKey;
  final ValueChanged<ChatEvent> onShare;

  @override
  State<_EventSheet> createState() => _EventSheetState();
}

class _EventSheetState extends State<_EventSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _notes = TextEditingController();
  late DateTime _at = widget.initialAt;

  @override
  void initState() {
    super.initState();
    Drafts.instance.bind(_title, '${widget.draftKey}:title');
    Drafts.instance.bind(_notes, '${widget.draftKey}:notes');
  }

  void _share(String title) {
    Drafts.instance.clear('${widget.draftKey}:title');
    Drafts.instance.clear('${widget.draftKey}:notes');
    widget.onShare(
      ChatEvent(
        kind: widget.kind,
        title: title,
        at: _at,
        notes: _notes.text.trim(),
      ),
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showAppDatePicker(
      context,
      initialDate: _at,
      dayCount: 366,
    );
    if (picked == null || !mounted) return;
    setState(
      () => _at = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _at.hour,
        _at.minute,
      ),
    );
  }

  Future<void> _pickTime() async {
    final picked = await showAppTimePicker(
      context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _at = DateTime(
        _at.year,
        _at.month,
        _at.day,
        picked.hour,
        picked.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = personalSchedulesKindLabel(widget.kind);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + 12,
      ),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _title,
        builder: (context, value, _) {
          final upcoming = _at.isAfter(DateTime.now());
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _title,
                maxLength: 120,
                textCapitalization: TextCapitalization.sentences,
                spellCheckConfiguration: appSpellCheck,
                decoration: appInputDecoration(
                  context,
                  hintText: '$label Title',
                ),
              ),
              const Gap(10),
              TextField(
                controller: _notes,
                minLines: 2,
                maxLines: 4,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                spellCheckConfiguration: appSpellCheck,
                decoration: appInputDecoration(
                  context,
                  hintText: 'Notes (Optional)',
                ),
              ),
              const Gap(10),
              Row(
                children: [
                  Expanded(
                    child: AppActionButton(
                      label: AppTime.formatDayMonth(_at),
                      icon: Icons.event_outlined,
                      onPressed: _pickDate,
                    ),
                  ),
                  const Gap(10),
                  Expanded(
                    child: AppActionButton(
                      label: AppTime.formatDateTime(_at),
                      icon: Icons.schedule_rounded,
                      onPressed: _pickTime,
                    ),
                  ),
                ],
              ),
              if (!upcoming)
                const Padding(
                  padding: EdgeInsets.only(top: 8, left: 4),
                  child: Text(
                    'Pick a time that has not passed yet.',
                    style: TextStyle(fontSize: 12, color: AppPalette.danger),
                  ),
                ),
              const Gap(16),
              AppActionButton.filled(
                label: 'Share $label',
                onPressed: value.text.trim().isEmpty || !upcoming
                    ? null
                    : () => _share(value.text.trim()),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EventCard extends StatefulWidget {
  const _EventCard({required this.event, required this.enabled});

  final ChatEvent event;
  final bool enabled;

  @override
  State<_EventCard> createState() => _EventCardState();
}

class _EventCardState extends State<_EventCard> {
  final ChatService _chat = ChatService.instance;
  bool _added = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _chat.scheduledVersion.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    _chat.scheduledVersion.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    unawaited(
      _chat.scheduledItem(widget.event).then((item) {
        if (mounted) setState(() => _added = item != null);
      }),
    );
  }

  Future<void> _toggle() async {
    setState(() => _saving = true);
    final label = personalSchedulesKindLabel(widget.event.kind);
    try {
      if (_added) {
        await _chat.removeFromSchedule(widget.event);
      } else {
        await _chat.addToSchedule(widget.event);
      }
      if (mounted) {
        showAppBanner(
          _added
              ? '$label removed from your schedule.'
              : '$label added to your schedule.',
        );
      }
    } catch (_) {
      showAppBanner('Could not update your schedule.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final textSecondary = AppPalette.textSecondary(context);
    return SizedBox(
      width: _cardWidth(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            event.title,
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: AppPalette.textPrimary(context),
            ),
          ),
          const Gap(2),
          Text(
            '${personalSchedulesKindLabel(event.kind)} • ${eventWhen(event)}',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
          if (event.notes.isNotEmpty) ...[
            const Gap(6),
            _LinkText(
              text: event.notes,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: AppPalette.textPrimary(context),
              ),
            ),
          ],
          const Gap(10),
          SizedBox(
            width: double.infinity,
            child: AppActionButton(
              label: _added ? 'Remove from Schedule' : 'Add to Schedule',
              icon: _added
                  ? Icons.event_busy_outlined
                  : Icons.event_available_outlined,
              onPressed: !widget.enabled || _saving ? null : _toggle,
            ),
          ),
        ],
      ),
    );
  }
}

double _cardWidth(BuildContext context) =>
    _bubbleMaxWidth(context) - _MessageBubble._inset * 2;

double _bubbleMaxWidth(BuildContext context) =>
    math.min(MediaQuery.sizeOf(context).width * 0.78, 340);

class _FileCard extends StatefulWidget {
  const _FileCard({
    required this.message,
    required this.name,
    required this.title,
    required this.bytes,
    required this.framed,
  });

  final ChatMessage message;
  final String name;
  final String title;
  final int? bytes;
  final bool framed;

  @override
  State<_FileCard> createState() => _FileCardState();
}

class _FileCardState extends State<_FileCard> {
  bool _opening = false;

  Future<void> _open() async {
    final message = widget.message;
    final chat = ChatService.instance;
    setState(() => _opening = true);
    final url = await chat.fileUrl(message, widget.name);
    if (!mounted) return;
    await openCachedPdf(
      context,
      url: url,
      cacheKey: chat.fileKey(message, widget.name),
      fileName: widget.title,
    );
    if (mounted) setState(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final pending = message.isPending;
    final textSecondary = AppPalette.textSecondary(context);
    final size = widget.bytes;
    return InkWell(
      borderRadius: BorderRadius.circular(_ChatPhotos.radius - 4),
      onTap: pending || _opening ? null : _open,
      child: Container(
        width: _cardWidth(context),
        padding: widget.framed
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
            : EdgeInsets.zero,
        decoration: widget.framed
            ? AppGlass.decorate(
                context,
                BoxDecoration(
                  borderRadius: BorderRadius.circular(_ChatPhotos.radius - 4),
                  border: Border.all(
                    color: textSecondary.withValues(alpha: 0.25),
                  ),
                ),
              )
            : null,
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              child: const AppIcon(
                Icons.picture_as_pdf_outlined,
                size: 20,
                color: AppPalette.primary,
              ),
            ),
            const Gap(10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.textPrimary(context),
                    ),
                  ),
                  if (size != null) ...[
                    const Gap(2),
                    Text(
                      formatFileSize(size),
                      style: TextStyle(fontSize: 11, color: textSecondary),
                    ),
                  ],
                ],
              ),
            ),
            if (_opening || pending)
              const Padding(
                padding: EdgeInsets.only(left: 8),
                child: AppSpinner(size: 18),
              ),
          ],
        ),
      ),
    );
  }
}

class _LinkText extends StatefulWidget {
  const _LinkText({required this.text, required this.style, this.maxLines});

  final String text;
  final TextStyle style;
  final int? maxLines;

  @override
  State<_LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<_LinkText> {
  static final RegExp _link = RegExp(
    r'https?://[^\s<>"]+',
    caseSensitive: false,
  );
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  void _clearRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final spans = <TextSpan>[];
    var start = 0;
    for (final match in _link.allMatches(widget.text)) {
      final url = match.group(0)!.replaceAll(RegExp(r'[.,!?)]+$'), '');
      final end = match.start + url.length;
      if (match.start > start) {
        spans.add(TextSpan(text: widget.text.substring(start, match.start)));
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => openExternalUrl(url);
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: url,
          recognizer: recognizer,
          style: const TextStyle(color: AppPalette.primary),
        ),
      );
      start = end;
    }
    if (start < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(start)));
    }
    return Text.rich(
      TextSpan(style: widget.style, children: spans),
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

class _LinkPreviewCard extends StatelessWidget {
  const _LinkPreviewCard({required this.preview});

  final ChatLinkPreview preview;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: GestureDetector(
        onTap: () => openExternalUrl(preview.url),
        child: Container(
          width: _cardWidth(context),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_ChatPhotos.radius - 4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (preview.image.isNotEmpty)
                CachedImage(
                  url: preview.image,
                  width: _cardWidth(context),
                  height: _cardWidth(context) * 0.52,
                  fit: BoxFit.cover,
                  placeholder: SizedBox(height: _cardWidth(context) * 0.52),
                  error: const SizedBox.shrink(),
                ),
              Padding(
                padding: EdgeInsets.only(top: preview.image.isNotEmpty ? 8 : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preview.host,
                      style: TextStyle(fontSize: 11, color: textSecondary),
                    ),
                    const Gap(2),
                    Text(
                      preview.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.textPrimary(context),
                      ),
                    ),
                    if (preview.description.isNotEmpty) ...[
                      const Gap(2),
                      Text(
                        preview.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PollCard extends StatelessWidget {
  const _PollCard({
    required this.message,
    required this.votes,
    required this.myId,
    required this.onVote,
  });

  final ChatMessage message;
  final List<ChatVote> votes;
  final String myId;
  final ValueChanged<int>? onVote;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final counts = List<int>.filled(message.pollOptions.length, 0);
    for (final vote in votes) {
      if (vote.option >= 0 && vote.option < counts.length) {
        counts[vote.option]++;
      }
    }
    final mine = votes.where((v) => v.studentId == myId).firstOrNull?.option;
    final total = votes.length;
    return SizedBox(
      width: _cardWidth(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message.text,
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: textPrimary,
            ),
          ),
          const Gap(8),
          for (var index = 0; index < counts.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _PollOption(
                label: message.pollOptions[index],
                share: total == 0 ? 0 : counts[index] / total,
                selected: mine == index,
                onTap: onVote == null ? null : () => onVote!(index),
              ),
            ),
          Text(
            '${countLabel(total, 'Vote')}'
            '${mine != null && onVote != null ? ' • Tap your choice again to remove it' : ''}',
            style: TextStyle(fontSize: 11, color: textSecondary),
          ),
        ],
      ),
    );
  }
}

class _PollOption extends StatelessWidget {
  const _PollOption({
    required this.label,
    required this.share,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final double share;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    final radius = BorderRadius.circular(10);
    return InkWell(
      borderRadius: radius,
      onTap: onTap,
      child: Container(
        height: 36,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: radius),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: selected
                ? AppPalette.primary
                : textSecondary.withValues(alpha: 0.25),
          ),
        ),
        child: Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            FractionallySizedBox(
              widthFactor: share,
              heightFactor: 1,
              child: ColoredBox(
                color: AppPalette.primary.withValues(alpha: 0.16),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  if (selected)
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: AppIcon(
                        Icons.check_circle_rounded,
                        size: 14,
                        color: AppPalette.primary,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppPalette.textPrimary(context),
                      ),
                    ),
                  ),
                  Text(
                    '${(share * 100).round()}%',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PollSheet extends StatefulWidget {
  const _PollSheet({required this.draftKey, required this.onCreate});

  final String draftKey;
  final void Function(String question, List<String> options) onCreate;

  @override
  State<_PollSheet> createState() => _PollSheetState();
}

class _PollSheetState extends State<_PollSheet> {
  static const int _minOptions = 2;
  int get _maxOptions => ChatService.instance.settings.value.pollMaxOptions;
  final TextEditingController _question = TextEditingController();
  final List<TextEditingController> _options = <TextEditingController>[];

  @override
  void initState() {
    super.initState();
    final (question, options) = _restoredDraft();
    _question.text = question;
    for (final option in options) {
      _options.add(_optionController(option));
    }
    while (_options.length < _minOptions) {
      _options.add(_optionController(''));
    }
    _question.addListener(_saveDraft);
  }

  (String, List<String>) _restoredDraft() {
    final raw = Drafts.instance.read(widget.draftKey);
    if (raw.isEmpty) return ('', const <String>[]);
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return ('', const <String>[]);
      final options = data['options'];
      return (
        '${data['question'] ?? ''}',
        options is List
            ? options.take(_maxOptions).map((option) => '$option').toList()
            : const <String>[],
      );
    } on FormatException {
      return ('', const <String>[]);
    }
  }

  TextEditingController _optionController(String text) =>
      TextEditingController(text: text)..addListener(_saveDraft);

  void _saveDraft() {
    final empty =
        _question.text.trim().isEmpty &&
        _options.every((option) => option.text.trim().isEmpty);
    Drafts.instance.write(
      widget.draftKey,
      empty
          ? ''
          : jsonEncode(<String, Object>{
              'question': _question.text,
              'options': [for (final option in _options) option.text],
            }),
    );
  }

  void _addOption() {
    setState(() => _options.add(_optionController('')));
    _saveDraft();
  }

  @override
  void dispose() {
    _question.dispose();
    for (final option in _options) {
      option.dispose();
    }
    super.dispose();
  }

  List<String> get _filled => _options
      .map((option) => option.text.trim())
      .where((text) => text.isNotEmpty)
      .toList();

  void _removeOption(int index) {
    final removed = _options[index];
    setState(() => _options.removeAt(index));
    _saveDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
  }

  bool get _duplicate => _filled.toSet().length != _filled.length;

  bool get _ready =>
      _question.text.trim().isNotEmpty &&
      _filled.length >= _minOptions &&
      !_duplicate;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + 12,
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([_question, ..._options]),
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _question,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              spellCheckConfiguration: appSpellCheck,
              decoration: appInputDecoration(context, hintText: 'Question'),
            ),
            const Gap(10),
            for (var index = 0; index < _options.length; index++) ...[
              TextField(
                key: ObjectKey(_options[index]),
                controller: _options[index],
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                spellCheckConfiguration: appSpellCheck,
                decoration: appInputDecoration(
                  context,
                  hintText: 'Option ${index + 1}',
                  suffixIcon: _options.length > _minOptions
                      ? IconButton(
                          tooltip: 'Remove Option',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _removeOption(index),
                          icon: AppIcon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppPalette.textSecondary(context),
                          ),
                        )
                      : null,
                ),
              ),
              const Gap(8),
            ],
            if (_duplicate)
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 4),
                child: Text(
                  'Each option must be different.',
                  style: TextStyle(fontSize: 12, color: AppPalette.danger),
                ),
              ),
            if (_options.length < _maxOptions)
              Align(
                alignment: Alignment.centerLeft,
                child: AppActionButton(
                  onPressed: _addOption,
                  icon: Icons.add_rounded,
                  label: 'Add Option',
                ),
              ),
            const Gap(8),
            AppActionButton.filled(
              label: 'Create Poll',
              onPressed: _ready
                  ? () {
                      Drafts.instance.clear(widget.draftKey);
                      widget.onCreate(_question.text.trim(), _filled);
                    }
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> confirmDeleteChat(BuildContext context, ChatRoom room) {
  return showAppConfirmationWithActionDialog(
    context,
    icon: Icons.delete_outline_rounded,
    title: 'Delete Chat?',
    message:
        'Delete "${room.title}"? Your messages and files are removed from '
        'the server for everyone, and the chat is hidden for you until a '
        'new message arrives.',
    confirmLabel: 'Delete',
    confirmColor: AppPalette.danger,
    onConfirm: () async {
      try {
        await ChatService.instance.clearChat(room.id);
      } catch (_) {
        showAppBanner('Could not delete. Try again.');
        rethrow;
      }
    },
  );
}
