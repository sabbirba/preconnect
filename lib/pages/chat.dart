import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/model/chat.dart';
import 'package:preconnect/pages/chat_room.dart';
import 'package:preconnect/pages/lost_found.dart';
import 'package:preconnect/model/custom_schedule.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/drafts.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/time_utils.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, this.openRoomId});

  final String? openRoomId;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final ChatService _chat = ChatService.instance;
  bool _loading = false;
  String? _error;
  late String _pendingRoom = widget.openRoomId ?? '';

  @override
  void initState() {
    super.initState();
    unawaited(ChatService.markUsed());
    _chat.live.addListener(_onLiveChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    _chat.live.removeListener(_onLiveChanged);
    super.dispose();
  }

  void _onLiveChanged() {
    if (_chat.live.value && _error != null && mounted) unawaited(_load());
  }

  void _loadFailed(String message) {
    if (!mounted) return;
    if (_chat.rooms.value.isEmpty) {
      setState(() => _error = message);
      return;
    }
    showAppBanner(message);
  }

  void _openPending(List<ChatRoom> rooms) {
    if (_pendingRoom.isEmpty || !mounted) return;
    final match = rooms.where((room) => room.id == _pendingRoom).firstOrNull;
    if (match == null) return;
    _pendingRoom = '';
    unawaited(openChatRoom(context, match));
  }

  Future<void> _load({bool force = false}) async {
    _chat.restoreCache();
    setState(() {
      _loading = _chat.rooms.value.isEmpty;
      _error = null;
    });
    final cached = _chat.rooms.value;
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPending(cached));
    try {
      var rooms = await _chat.loadRooms(force: force);
      if (_pendingRoom.isNotEmpty &&
          !rooms.any((room) => room.id == _pendingRoom)) {
        rooms = await _chat.loadRooms(force: true);
      }
      if (mounted) setState(() => _loading = false);
      _openPending(rooms);
      unawaited(_chat.prefetchMessages());
      await _chat.keepRoomsLive();
    } on ChatException catch (error) {
      _loadFailed(error.message);
    } catch (_) {
      _loadFailed(
        _chat.rooms.value.isEmpty
            ? 'Chat is unavailable. Check your connection.'
            : 'Offline. Showing stored data.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openLostFound() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const LostFoundPage()));
    if (mounted) setState(() {});
  }

  Future<void> _reload() => _load(force: true);

  bool _canDelete(ChatRoom room) =>
      room.kind == ChatRoomKind.direct || room.kind == ChatRoomKind.swap;

  List<AppMenuItem> _roomMenu(
    ChatRoom room, {
    required bool muted,
    required int unread,
  }) => [
    AppMenuItem(
      label: 'Open',
      icon: Icons.chat_bubble_outline_rounded,
      onSelected: () => openChatRoom(context, room),
    ),
    if (unread > 0)
      AppMenuItem(
        label: 'Mark as Read',
        icon: Icons.done_all_rounded,
        onSelected: () => _markRead(room),
      ),
    if (room.kind == ChatRoomKind.section && room.active)
      AppMenuItem(
        label: muted ? 'Unmute' : 'Mute',
        icon: muted
            ? Icons.notifications_none_rounded
            : Icons.notifications_off_outlined,
        onSelected: () => _setMuted(room, !muted),
      ),
    if (_canDelete(room))
      AppMenuItem(
        label: 'Delete',
        icon: Icons.delete_outline_rounded,
        destructive: true,
        onSelected: () => confirmDeleteChat(context, room),
      ),
  ];

  Future<void> _markRead(ChatRoom room) async {
    try {
      await _chat.markRead(
        room.id,
        DateTime.fromMillisecondsSinceEpoch(room.lastMessageAt),
      );
    } catch (_) {
      showAppBanner('Could not mark chats as read.');
    }
  }

  Future<void> _setMuted(ChatRoom room, bool value) async {
    try {
      await _chat.setMuted(room.id, value);
    } catch (_) {
      showAppBanner('Could not update notifications.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final semester = titleCaseWords(
      AppStorage.instance.getStringSync(StorageKeys.currentSemester) ?? '',
    );
    return AppPageScaffold(
      title: 'Chat',
      underHeader: true,
      subtitle: semester.isEmpty ? 'Lounge' : semester,
      icon: Icons.chat_bubble_outline_rounded,
      actions: [
        ValueListenableBuilder<Map<String, int>>(
          valueListenable: _chat.unread,
          builder: (context, unread, _) => HeaderActionButton(
            tooltip: 'Mark All as Read',
            icon: Icons.done_all_rounded,
            onTap: unread.values.any((count) => count > 0)
                ? _markAllRead
                : null,
          ),
        ),
        HeaderActionButton(
          tooltip: 'Blocked Students',
          icon: Icons.block_rounded,
          onTap: _openBlocked,
        ),
        HeaderActionButton(
          tooltip: 'Chat Rules',
          icon: Icons.info_outline_rounded,
          onTap: _showRules,
        ),
      ],
      body: _buildRooms(),
    );
  }

  Future<void> _showRules() {
    return showAppBottomSheet<void>(
      context,
      title: 'Chat Rules',
      draggable: false,
      isScrollControlled: false,
      builder: (sheetContext, textPrimary, textSecondary) =>
          _RuleList(rules: _chat.settings.value.rules),
    );
  }

  Future<void> _openBlocked() {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const _BlockedStudentsPage()),
    );
  }

  Future<void> _markAllRead() async {
    try {
      await _chat.markAllRead();
    } catch (_) {
      showAppBanner('Could not mark chats as read.');
    }
  }

  Widget _buildRooms() {
    if (_loading) return const AppLoading();
    if (_error != null) {
      return AppErrorState(
        title: 'Chat Unavailable',
        message: _error!,
        onRetry: _reload,
      );
    }
    return ValueListenableBuilder<List<ChatRoom>>(
      valueListenable: _chat.rooms,
      builder: (context, rooms, _) {
        return ListenableBuilder(
          listenable: Listenable.merge([
            _chat.unread,
            _chat.muted,
            _chat.blocked,
            _chat.recentVersion,
            Drafts.instance.version,
          ]),
          builder: (context, _) {
            final unread = _chat.unread.value;
            final muted = _chat.muted.value;
            List<ChatRoom> byActivity(bool Function(ChatRoom) test) =>
                rooms.where(test).toList()
                  ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
            final groups = <(String, List<ChatRoom>)>[
              ('', byActivity((r) => r.kind == ChatRoomKind.lounge)),
              (
                'Messages',
                byActivity(
                  (r) =>
                      r.active &&
                      r.kind == ChatRoomKind.direct &&
                      !_chat.isCleared(r),
                ),
              ),
              (
                'Swaps',
                byActivity(
                  (r) =>
                      r.active &&
                      r.kind == ChatRoomKind.swap &&
                      !_chat.isCleared(r),
                ),
              ),
              (
                'Courses',
                byActivity((r) => r.active && r.kind == ChatRoomKind.course),
              ),
              (
                'Sections',
                byActivity((r) => r.active && r.kind == ChatRoomKind.section),
              ),
              (
                'Past Semesters',
                byActivity(
                  (r) =>
                      !r.active &&
                      r.kind != ChatRoomKind.lounge &&
                      r.kind != ChatRoomKind.direct,
                ),
              ),
            ];
            return AppRefreshList(
              onRefresh: _reload,
              padding: kCardListPadding,
              children: [
                for (final (label, list) in groups)
                  if (list.isNotEmpty) ...[
                    if (label.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
                        child: AppSectionTitle(title: label),
                      ),
                    for (final room in list) ...[
                      AppSwipeDelete(
                        key: ValueKey('chat-${room.id}'),
                        enabled: _canDelete(room),
                        onDelete: () => confirmDeleteChat(context, room),
                        child: AppHoldMenu(
                          items: (_) => _roomMenu(
                            room,
                            muted: muted.contains(room.id),
                            unread: unread[room.id] ?? 0,
                          ),
                          child: _RoomTile(
                            room: room,
                            subtitle: _roomSubtitle(room),
                            muted: muted.contains(room.id),
                            unread: unread[room.id] ?? 0,
                            onTap: () => openChatRoom(context, room),
                          ),
                        ),
                      ),
                      const Gap(12),
                    ],
                    if (label.isEmpty) ...[
                      _LostFoundTile(onTap: _openLostFound),
                      const Gap(12),
                    ],
                  ],
              ],
            );
          },
        );
      },
    );
  }
}

String _roomSubtitle(ChatRoom room) {
  final draft = Drafts.instance.read(ChatService.draftKey(room.id)).trim();
  if (draft.isNotEmpty) return 'Draft: ${draft.replaceAll('\n', ' ')}';
  final chat = ChatService.instance;
  String sender(String id, String name) => id == chat.me?.id
      ? 'You'
      : name
            .split(' ')
            .firstWhere(
              (part) => part.length > 1 && !part.endsWith('.'),
              orElse: () => name,
            );
  final live = chat.preview(room.id);
  if (live != null) return '${sender(live.author, live.name)}: ${live.text}';
  final blocked = chat.blocked.value;
  final visible = chat
      .recent(room.id)
      .messages
      .where((message) => !blocked.contains(message.author.id));
  if (visible.isEmpty) {
    if (!room.active) return 'Read Only';
    return room.lastMessageAt > 0 ? ' ' : 'No messages yet';
  }
  final last = visible.last;
  final event = last.event;
  final body = event != null
      ? '${personalSchedulesKindLabel(event.kind)}: ${last.text}'
      : last.hasFile
      ? '${last.lastFileTitle}'
            '${last.fileNames.length > 1 ? ' +${last.fileNames.length - 1}' : ''}'
            '${last.text.isEmpty ? '' : ': ${last.text}'}'
      : last.isPoll
      ? 'Poll: ${last.text}'
      : last.text.isNotEmpty
      ? last.text
      : last.images.length > 1
      ? '${last.images.length} Photos'
      : 'Photo';
  return '${sender(last.author.id, last.author.name)}: $body';
}

String _roomTime(int lastMessageAt) {
  if (lastMessageAt <= 0) return '';
  final at = DateTime.fromMillisecondsSinceEpoch(lastMessageAt);
  final now = DateTime.now();
  final days = DateUtils.dateOnly(
    now,
  ).difference(DateUtils.dateOnly(at)).inDays;
  if (days == 0) return AppTime.formatDateTime(at);
  if (days < 7) return formatRelativeDayLabel(at, includeYesterday: true);
  return AppTime.formatDayMonth(at);
}

class _RoomTile extends StatelessWidget {
  const _RoomTile({
    required this.room,
    required this.subtitle,
    required this.muted,
    required this.unread,
    required this.onTap,
  });

  final ChatRoom room;
  final String subtitle;
  final bool muted;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isSection = room.kind == ChatRoomKind.section;
    final dash = room.title.lastIndexOf('-');
    return _ChatRow(
      leading: isSection
          ? SectionBadge(
              label: dash > 0 ? room.title.substring(dash + 1) : '',
              color: AppPalette.primary,
              size: _ChatRow.leadingSize,
              fontSize: 13,
            )
          : AppIcon(
              switch (room.kind) {
                ChatRoomKind.lounge => Icons.forum_outlined,
                ChatRoomKind.swap => Icons.swap_horiz_rounded,
                ChatRoomKind.direct => Icons.person_outline_rounded,
                _ => Icons.tag_rounded,
              },
              size: 24,
              color: AppPalette.primary,
            ),
      title: isSection && dash > 0
          ? room.title.substring(0, dash)
          : room.kind == ChatRoomKind.swap
          ? room.title.replaceFirst(RegExp(r'\s*Swap$'), '')
          : room.title,
      time: _roomTime(room.lastMessageAt),
      subtitle: subtitle,
      muted: muted && isSection,
      unread: unread,
      onTap: onTap,
    );
  }
}

class _LostFoundTile extends StatelessWidget {
  const _LostFoundTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final open = ChatService.instance
        .cachedLostFound()
        .where((post) => !post.resolved)
        .toList();
    final latest = open.firstOrNull;
    return _ChatRow(
      leading: const AppIcon(
        Icons.travel_explore_rounded,
        size: 24,
        color: AppPalette.primary,
      ),
      title: 'Lost & Found',
      time: latest == null
          ? ''
          : _roomTime(latest.created.millisecondsSinceEpoch),
      subtitle: latest == null ? 'Post or find a lost item' : latest.heading,
      muted: false,
      unread: 0,
      onTap: onTap,
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({
    required this.leading,
    required this.title,
    required this.time,
    required this.subtitle,
    required this.muted,
    required this.unread,
    required this.onTap,
  });

  static const double leadingSize = 28;

  final Widget leading;
  final String title;
  final String time;
  final String subtitle;
  final bool muted;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              SizedBox.square(
                dimension: leadingSize,
                child: Center(child: leading),
              ),
              const Gap(12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppPalette.textPrimary(context),
                            ),
                          ),
                        ),
                        if (muted)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: AppIcon(
                              Icons.notifications_off_outlined,
                              size: 14,
                              color: textSecondary,
                            ),
                          ),
                        if (time.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(
                              time,
                              style: TextStyle(
                                fontSize: 11,
                                color: textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const Gap(2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: textSecondary,
                            ),
                          ),
                        ),
                        if (unread > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: UnreadCountPill(count: unread),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              AppIcon(Icons.chevron_right, color: textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlockedStudentsPage extends StatefulWidget {
  const _BlockedStudentsPage();

  @override
  State<_BlockedStudentsPage> createState() => _BlockedStudentsPageState();
}

class _BlockedStudentsPageState extends State<_BlockedStudentsPage> {
  final ChatService _chat = ChatService.instance;
  late Future<List<ChatAuthor>> _future = _chat.loadBlockedStudents();
  bool _isRefreshing = false;

  void _reload() => setState(() => _future = _chat.loadBlockedStudents());

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    final future = _chat.loadBlockedStudents();
    setState(() => _future = future);
    try {
      await future;
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _unblock(ChatAuthor student) async {
    try {
      await _chat.unblock(student.id);
      if (mounted) setState(() {});
    } catch (_) {
      showAppBanner('Could not unblock. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: 'Blocked',
      underHeader: true,
      subtitle: 'People You Blocked',
      icon: Icons.block_rounded,
      actions: [
        AppRefreshButton(onPressed: () => _refresh(), isLoading: _isRefreshing),
      ],
      body: FutureBuilder<List<ChatAuthor>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AppLoading();
          }
          if (snapshot.hasError) {
            return AppErrorState(
              title: 'Unavailable',
              message: 'Your blocklist could not be loaded.',
              onRetry: _reload,
            );
          }
          final students = (snapshot.data ?? const <ChatAuthor>[])
              .where((student) => _chat.blocked.value.contains(student.id))
              .toList();
          if (students.isEmpty) {
            return const AppEmptyState(
              message: 'You have not blocked anyone.',
              icon: Icons.block_rounded,
            );
          }
          return AppRefreshList(
            onRefresh: () async {
              _reload();
              await _future;
            },
            children: [
              for (final student in students) ...[
                ActionBannerCard(
                  icon: Icons.person_outline_rounded,
                  title: student.name.isEmpty ? 'Student' : student.name,
                  subtitle: 'Blocked',
                  showTrailingIcon: false,
                  onTap: () {},
                  trailing: AppActionButton(
                    label: 'Unblock',
                    onPressed: () => _unblock(student),
                  ),
                ),
                const Gap(10),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _RuleList extends StatelessWidget {
  const _RuleList({required this.rules});

  final List<String> rules;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final rule in rules) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: AppIcon(
                  Icons.circle,
                  size: 6,
                  color: AppPalette.primary,
                ),
              ),
              const Gap(10),
              Expanded(
                child: Text(
                  rule,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const Gap(10),
        ],
      ],
    );
  }
}
