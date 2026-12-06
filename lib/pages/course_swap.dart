import 'dart:async';

import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/api/seat_status.dart';
import 'package:preconnect/api/seat_stream.dart';
import 'package:preconnect/model/chat.dart';
import 'package:preconnect/model/section_info.dart' show Section;
import 'package:preconnect/pages/chat.dart';
import 'package:preconnect/pages/chat_room.dart';
import 'package:preconnect/pages/shared_widgets/seat_blocks.dart';
import 'package:preconnect/pages/shared_widgets/seat_card.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/time_utils.dart';

enum _SwapFilter { matches, courses, all }

class CourseSwapPage extends StatefulWidget {
  const CourseSwapPage({super.key});

  @override
  State<CourseSwapPage> createState() => _CourseSwapPageState();
}

class _CourseSwapPageState extends State<CourseSwapPage> {
  final ChatService _chat = ChatService.instance;
  final SeatStatusService _seatService = SeatStatusService();
  final TextEditingController _search = TextEditingController();
  final Map<int, SeatCardData> _seats = <int, SeatCardData>{};
  final Set<String> _requesting = <String>{};
  StreamSubscription<List<SeatCount>>? _seatStream;
  List<SwapPost> _swaps = const <SwapPost>[];
  List<Section> _mine = const <Section>[];
  int _semesterId = 0;
  bool _loading = true;
  String? _error;
  _SwapFilter? _filter;
  String _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(ChatService.markUsed());
    _search.addListener(() {
      final next = _search.text.trim().toLowerCase();
      if (next != _query) setState(() => _query = next);
    });
    unawaited(_loadSeats());
    _seatStream = SeatStream.instance.updates.listen(_applySeatCounts);
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_seatStream?.cancel());
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadSeats() async {
    final cached = await _seatService.loadCachedDetails();
    if (cached != null) _applySeats(cached);
    try {
      _applySeats(await _seatService.fetchRealtimeSections());
    } catch (_) {}
  }

  void _applySeats(Map<int, SeatStatusDetailsResponse> details) {
    if (!mounted) return;
    setState(() {
      for (final card in seatCardsFromDetails(details.values)) {
        _seats[card.sectionId] = card;
      }
    });
  }

  void _applySeatCounts(List<SeatCount> counts) {
    if (!mounted) return;
    var changed = false;
    for (final count in counts) {
      final card = _seats[count.sectionId];
      if (card == null) continue;
      final total = count.capacity ?? card.total;
      if (card.consumed == count.consumed && card.total == total) continue;
      _seats[count.sectionId] = card.copyWith(
        consumed: count.consumed,
        total: total,
        remaining: total - count.consumed,
      );
      changed = true;
    }
    if (changed) setState(() {});
  }

  Future<void> _load() async {
    try {
      final (swaps, (semesterId, mine)) = await (
        _chat.loadSwaps(),
        _chat.enrolledSections(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _swaps = swaps;
        _semesterId = semesterId;
        _mine = mine;
        _error = null;
        _filter ??= _board().any(_matcher())
            ? _SwapFilter.matches
            : _SwapFilter.all;
      });
    } on ChatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Course Swap is unavailable. Check your connection.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _meId => _chat.me?.id ?? '';

  bool _current(SwapPost post) =>
      _semesterId <= 0 || post.semesterSessionId == _semesterId;

  List<SwapPost> get _myPosts => [
    for (final post in _swaps)
      if (post.studentId == _meId && _current(post)) post,
  ];

  Set<int> get _mySectionIds => {for (final s in _mine) s.sectionId};

  bool Function(SwapPost) _matcher() {
    final mine = _mySectionIds;
    final wants = {
      for (final post in _myPosts)
        if (!post.done) ...post.wants,
    };
    return (post) =>
        post.wants.any(mine.contains) &&
        (wants.isEmpty || wants.contains(post.sectionId));
  }

  List<SwapPost> _board() => [
    for (final post in _swaps)
      if (!post.done && post.studentId != _meId && _current(post)) post,
  ];

  String _sectionLabel(int id) {
    final seat = _seats[id];
    if (seat == null) return 'Section $id';
    final initial = seat.facultyInitial.trim();
    return '${seat.courseCode} - ${seat.sectionName}'
        '${initial.isEmpty ? '' : ' · $initial'}';
  }

  bool _matchesQuery(SwapPost post) {
    if (_query.isEmpty) return true;
    final text = [
      post.courseCode,
      '${post.courseCode} ${post.sectionName}',
      '${post.courseCode}-${post.sectionName}',
      post.facultyInitial,
      for (final id in post.wants) _sectionLabel(id),
    ].join(' ').toLowerCase();
    return text.contains(_query);
  }

  List<SwapPost> _visible(bool Function(SwapPost) isMatch) {
    final myCourses = {for (final s in _mine) s.courseCode.toUpperCase()};
    final list = [
      for (final post in _board())
        if (_matchesQuery(post) &&
            switch (_filter ?? _SwapFilter.all) {
              _SwapFilter.matches => isMatch(post),
              _SwapFilter.courses => myCourses.contains(
                post.courseCode.toUpperCase(),
              ),
              _SwapFilter.all => true,
            })
          post,
    ];
    list.sort((a, b) {
      final byMatch = (isMatch(b) ? 1 : 0) - (isMatch(a) ? 1 : 0);
      return byMatch != 0 ? byMatch : b.updated.compareTo(a.updated);
    });
    return list;
  }

  ChatRoom? _roomFor(SwapPost post) => _chat.rooms.value
      .where((room) => room.key == '${post.roomKeyPrefix}$_meId')
      .firstOrNull;

  List<ChatRoom> _roomsFor(SwapPost post) => [
    for (final room in _chat.rooms.value)
      if (room.key.startsWith(post.roomKeyPrefix)) room,
  ];

  Future<void> _openRoom(ChatRoom room) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => ChatRoomPage(room: room)));

  Future<void> _request(SwapPost post) async {
    final existing = _roomFor(post);
    if (existing != null) return _openRoom(existing);
    setState(() => _requesting.add(post.id));
    try {
      final room = await _chat.requestSwap(post.id);
      if (!mounted) return;
      if (room == null) {
        showAppSnackBar(context, 'Could not open the chat. Try again.');
      } else {
        await _openRoom(room);
      }
    } on ChatException catch (error) {
      if (mounted) showAppSnackBar(context, error.message);
    } catch (_) {
      if (mounted) showAppSnackBar(context, 'Could not send the request.');
    } finally {
      if (mounted) setState(() => _requesting.remove(post.id));
    }
  }

  Future<void> _openCreate() async {
    if (_mine.isEmpty) {
      showAppSnackBar(context, 'No enrolled sections found for this semester.');
      return;
    }
    final posted = await showAppBottomSheet<bool>(
      context,
      title: 'Create Swap',
      subtitle: 'Offer your section, pick what you want',
      initialChildSize: 0.86,
      builder: (sheetContext, textPrimary, textSecondary) => _CreateSwapSheet(
        mine: _mine,
        seats: _seats,
        myPosts: _myPosts,
        label: _sectionLabel,
      ),
    );
    if (posted == true) {
      if (mounted) showAppSnackBar(context, 'Swap posted.');
      await _load();
    }
  }

  Future<void> _openMine() async {
    final posts = _myPosts
      ..sort((a, b) {
        if (a.done != b.done) return a.done ? 1 : -1;
        return b.updated.compareTo(a.updated);
      });
    await showAppBottomSheet<void>(
      context,
      title: 'My Swaps',
      subtitle: 'Your posts and chats',
      builder: (sheetContext, textPrimary, textSecondary) => _MySwapsSheet(
        posts: posts,
        label: _sectionLabel,
        roomsFor: _roomsFor,
        onChats: (rooms) {
          Navigator.of(sheetContext).pop();
          if (rooms.length == 1) {
            unawaited(_openRoom(rooms.first));
          } else {
            unawaited(
              Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => const ChatPage())),
            );
          }
        },
        onClose: (post, done) => _close(sheetContext, post, done),
      ),
    );
  }

  Future<void> _close(BuildContext sheetContext, SwapPost post, bool done) {
    final label = '${post.courseCode} - ${post.sectionName}';
    return showAppConfirmationWithActionDialog(
      sheetContext,
      icon: done ? Icons.check_rounded : Icons.delete_outline_rounded,
      title: done ? 'Swap Done' : 'Remove Swap',
      message: done
          ? 'Mark $label as swapped? It will leave the board.'
          : 'Remove your $label swap from the board?',
      confirmLabel: done ? 'Swap Done' : 'Remove',
      confirmColor: done ? AppPalette.accent : AppPalette.danger,
      onConfirm: () async {
        try {
          await _chat.closeSwap(post.id, done: done);
          if (sheetContext.mounted) Navigator.of(sheetContext).pop();
          await _load();
        } on ChatException catch (error) {
          if (mounted) showAppSnackBar(context, error.message);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final semester = titleCaseWords(
      AppStorage.instance.getStringSync(StorageKeys.currentSemester) ?? '',
    );
    return AppPageScaffold(
      title: 'Course Swap',
      subtitle: semester.isEmpty ? 'Current' : semester,
      icon: Icons.swap_horiz_rounded,
      actions: [
        HeaderActionButton(
          icon: Icons.person_outline_rounded,
          tooltip: 'My Swaps',
          onTap: _loading || _error != null ? null : _openMine,
        ),
        HeaderActionButton(
          icon: Icons.add_circle_outline_rounded,
          tooltip: 'Create Swap',
          onTap: _loading || _error != null ? null : _openCreate,
        ),
      ],
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: AppLoading());
    final error = _error;
    if (error != null) {
      return AppRefreshList(
        onRefresh: _load,
        children: [
          AppEmptyState(message: error, icon: Icons.swap_horiz_rounded),
        ],
      );
    }
    final isMatch = _matcher();
    final mine = _mySectionIds;
    final visible = _visible(isMatch);
    final filter = _filter ?? _SwapFilter.all;
    return ValueListenableBuilder<List<ChatRoom>>(
      valueListenable: _chat.rooms,
      builder: (context, _, _) => AppRefreshList(
        onRefresh: _load,
        children: [
          AppSearchField(
            controller: _search,
            query: _query,
            hintText: 'Search course, section or faculty',
            keySuffix: 'swap',
          ),
          const Gap(12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (value, label) in const [
                (_SwapFilter.matches, 'Matches'),
                (_SwapFilter.courses, 'My Courses'),
                (_SwapFilter.all, 'All Swaps'),
              ])
                AppSelectChip(
                  label: label,
                  selected: filter == value,
                  compact: true,
                  showArrow: false,
                  onTap: () => setState(() => _filter = value),
                ),
            ],
          ),
          const Gap(16),
          if (visible.isEmpty)
            AppEmptyState(
              icon: Icons.swap_horiz_rounded,
              message: _query.isNotEmpty
                  ? 'No swaps match your search.'
                  : filter == _SwapFilter.matches
                  ? 'No matches yet. Post a swap so others can find you.'
                  : 'No swaps yet. Tap + to offer your section.',
            )
          else
            for (final post in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _SwapCard(
                  post: post,
                  match: isMatch(post),
                  seat: _seats[post.sectionId],
                  wants: [
                    for (final id in post.wants)
                      (_sectionLabel(id), mine.contains(id)),
                  ],
                  hasChat: _roomFor(post) != null,
                  busy: _requesting.contains(post.id),
                  onRequest: () => _request(post),
                ),
              ),
          const Gap(48),
        ],
      ),
    );
  }
}

String _when(DateTime date) {
  final local = date.toLocal();
  final days = DateUtils.dateOnly(
    DateTime.now(),
  ).difference(DateUtils.dateOnly(local)).inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  return AppTime.formatDayMonth(local);
}

class _SwapCard extends StatelessWidget {
  const _SwapCard({
    required this.post,
    required this.match,
    required this.seat,
    required this.wants,
    required this.hasChat,
    required this.busy,
    required this.onRequest,
  });

  final SwapPost post;
  final bool match;
  final SeatCardData? seat;
  final List<(String, bool)> wants;
  final bool hasChat;
  final bool busy;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final seat = this.seat;
    final courseName = seat?.courseName.trim() ?? '';
    final initial = post.facultyInitial.trim().isNotEmpty
        ? post.facultyInitial.trim()
        : seat?.facultyInitial.trim() ?? '';
    final label = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      color: textSecondary,
    );
    return AppCard(
      isHighlighted: match,
      highlightColor: AppPalette.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                match ? 'Match For You' : 'Offering',
                style: match ? label.copyWith(color: AppPalette.accent) : label,
              ),
              const Spacer(),
              Text(
                _when(post.updated),
                style: TextStyle(fontSize: 11.5, color: textSecondary),
              ),
            ],
          ),
          const Gap(6),
          Text(
            '${post.courseCode} - ${post.sectionName}',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          if (courseName.isNotEmpty) ...[
            const Gap(2),
            Text(
              titleCaseText(courseName),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: textSecondary,
              ),
            ),
          ],
          if (initial.isNotEmpty) ...[
            const Gap(2),
            Text(
              initial,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: textPrimary,
              ),
            ),
          ],
          const Gap(12),
          Text('Looking For', style: label),
          const Gap(8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (text, mine) in wants)
                AppSelectChip(
                  label: text,
                  selected: mine,
                  compact: true,
                  showArrow: false,
                ),
            ],
          ),
          if (seat != null) ...[
            const Gap(12),
            Divider(color: textSecondary.withValues(alpha: 0.2), height: 1),
            const Gap(12),
            Row(
              children: [
                Expanded(
                  child: SeatMetric(
                    value: seat.remaining < 0 ? 0 : seat.remaining,
                    label: 'Remaining',
                    color: seat.remaining <= 0
                        ? AppPalette.danger
                        : textPrimary,
                  ),
                ),
                Expanded(
                  child: SeatMetric(
                    value: seat.consumed,
                    label: 'Booked',
                    color: textPrimary,
                  ),
                ),
                Expanded(
                  child: SeatMetric(
                    value: seat.total,
                    label: 'Total',
                    color: textPrimary,
                  ),
                ),
              ],
            ),
          ],
          const Gap(12),
          SizedBox(
            width: double.infinity,
            child: AppActionButton(
              label: hasChat ? 'Open Chat' : 'Request Swap',
              icon: Icons.chat_bubble_outline_rounded,
              outlined: false,
              backgroundColor: AppPalette.primary,
              foregroundColor: Colors.white,
              isLoading: busy,
              onPressed: onRequest,
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateSwapSheet extends StatefulWidget {
  const _CreateSwapSheet({
    required this.mine,
    required this.seats,
    required this.myPosts,
    required this.label,
  });

  final List<Section> mine;
  final Map<int, SeatCardData> seats;
  final List<SwapPost> myPosts;
  final String Function(int id) label;

  @override
  State<_CreateSwapSheet> createState() => _CreateSwapSheetState();
}

class _CreateSwapSheetState extends State<_CreateSwapSheet> {
  static const int _maxWants = 15;
  static const int _maxResults = 40;

  final TextEditingController _search = TextEditingController();
  Section? _offer;
  final Set<int> _wants = <int>{};
  String _query = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      final next = _search.text.trim().toLowerCase();
      if (next != _query) setState(() => _query = next);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _pickOffer(Section section) {
    final existing = widget.myPosts
        .where((post) => !post.done && post.sectionId == section.sectionId)
        .firstOrNull;
    setState(() {
      _offer = section;
      _wants
        ..clear()
        ..addAll(existing?.wants ?? const <int>[]);
    });
  }

  List<SeatCardData> _candidates() {
    final offer = _offer;
    if (offer == null) return const <SeatCardData>[];
    final code = offer.courseCode.toUpperCase();
    final list = [
      for (final seat in widget.seats.values)
        if (seat.sectionId != offer.sectionId &&
            !_wants.contains(seat.sectionId) &&
            (_query.isEmpty
                ? seat.courseCode.toUpperCase() == code
                : '${seat.courseCode} ${seat.courseCode}-${seat.sectionName} '
                          '${seat.facultyInitial}'
                      .toLowerCase()
                      .contains(_query)))
          seat,
    ];
    sortSeatCardsByCourse(list, isPinned: (_) => false);
    return list.take(_maxResults).toList();
  }

  Future<void> _post() async {
    final offer = _offer;
    if (offer == null || _wants.isEmpty) return;
    setState(() => _busy = true);
    try {
      await ChatService.instance.postSwap(offer.sectionId, _wants.toList());
      if (mounted) Navigator.of(context).pop(true);
    } on ChatException catch (error) {
      if (mounted) showAppSnackBar(context, error.message);
    } catch (_) {
      if (mounted) showAppSnackBar(context, 'Could not post the swap.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _wantChip(int id, bool selected) => AppSelectChip(
    label: widget.label(id),
    selected: selected,
    compact: true,
    showArrow: false,
    onTap: () => setState(() {
      if (selected) {
        _wants.remove(id);
      } else if (_wants.length < _maxWants) {
        _wants.add(id);
      } else {
        showAppSnackBar(context, 'Pick up to $_maxWants sections.');
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final offer = _offer;
    return ListView(
      controller: bottomSheetScrollController(context),
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const AppSectionTitle(title: 'You Have'),
        const Gap(4),
        Text(
          'Only your enrolled sections are shown.',
          style: TextStyle(fontSize: 12, color: textSecondary),
        ),
        const Gap(10),
        for (final section in widget.mine)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _OfferTile(
              section: section,
              seat: widget.seats[section.sectionId],
              selected: offer?.sectionId == section.sectionId,
              onTap: () => _pickOffer(section),
              textPrimary: textPrimary,
              textSecondary: textSecondary,
            ),
          ),
        if (offer != null) ...[
          const Gap(12),
          const AppSectionTitle(title: 'You Want'),
          const Gap(10),
          AppSearchField(
            controller: _search,
            query: _query,
            hintText: 'Search sections',
            keySuffix: 'swap_want',
          ),
          const Gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final id in _wants) _wantChip(id, true),
              for (final seat in _candidates())
                _wantChip(seat.sectionId, false),
            ],
          ),
          const Gap(20),
          AppActionButton(
            label: 'Post Swap',
            icon: Icons.swap_horiz_rounded,
            outlined: false,
            backgroundColor: AppPalette.primary,
            foregroundColor: Colors.white,
            isLoading: _busy,
            onPressed: _wants.isEmpty ? null : _post,
          ),
        ],
      ],
    );
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({
    required this.section,
    required this.seat,
    required this.selected,
    required this.onTap,
    required this.textPrimary,
    required this.textSecondary,
  });

  final Section section;
  final SeatCardData? seat;
  final bool selected;
  final VoidCallback onTap;
  final Color textPrimary;
  final Color textSecondary;

  @override
  Widget build(BuildContext context) {
    final seat = this.seat;
    final initial = section.faculty?.shortName.trim() ?? '';
    final consumed = seat?.consumed ?? section.consumedSeat;
    final total = seat?.total ?? section.capacity;
    final meta = [
      if (initial.isNotEmpty) initial,
      if (total > 0) '$consumed/$total seats',
    ].join(' • ');
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AppCard(
          isHighlighted: selected,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${section.courseCode} - ${section.sectionName}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    if (meta.isNotEmpty) ...[
                      const Gap(2),
                      Text(
                        meta,
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? AppPalette.primary : textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MySwapsSheet extends StatelessWidget {
  const _MySwapsSheet({
    required this.posts,
    required this.label,
    required this.roomsFor,
    required this.onChats,
    required this.onClose,
  });

  final List<SwapPost> posts;
  final String Function(int id) label;
  final List<ChatRoom> Function(SwapPost post) roomsFor;
  final void Function(List<ChatRoom> rooms) onChats;
  final Future<void> Function(SwapPost post, bool done) onClose;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    if (posts.isEmpty) {
      return const AppEmptyState(
        icon: Icons.swap_horiz_rounded,
        message: 'You have no swaps yet. Tap + to offer your section.',
      );
    }
    return ListView(
      controller: bottomSheetScrollController(context),
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        for (final post in posts)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${post.courseCode} - ${post.sectionName}',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      _status(post),
                    ],
                  ),
                  const Gap(4),
                  Text(
                    'Wants ${post.wants.map(label).join(', ')}',
                    style: TextStyle(fontSize: 12.5, color: textSecondary),
                  ),
                  if (!post.done) ...[
                    const Gap(12),
                    Row(
                      children: [
                        Expanded(
                          child: AppActionButton(
                            label: 'Swap Done',
                            icon: Icons.check_rounded,
                            onPressed: () => onClose(post, true),
                          ),
                        ),
                        const Gap(8),
                        Expanded(
                          child: AppActionButton(
                            label: 'Remove',
                            icon: Icons.delete_outline_rounded,
                            foregroundColor: AppPalette.danger,
                            onPressed: () => onClose(post, false),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _status(SwapPost post) {
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w700);
    if (post.done) {
      return Text('Swapped', style: style.copyWith(color: AppPalette.accent));
    }
    final rooms = roomsFor(post);
    if (rooms.isEmpty) {
      return Text('Open', style: style.copyWith(color: AppPalette.primary));
    }
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => onChats(rooms),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          rooms.length == 1 ? '1 Chat' : '${rooms.length} Chats',
          style: style.copyWith(color: AppPalette.primary),
        ),
      ),
    );
  }
}
