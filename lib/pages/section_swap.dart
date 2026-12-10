import 'dart:async';

import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/api/seat_status.dart';
import 'package:preconnect/api/seat_stream.dart';
import 'package:preconnect/model/chat.dart';
import 'package:preconnect/model/section_info.dart' show ClassSchedule, Section;
import 'package:preconnect/pages/chat.dart';
import 'package:preconnect/pages/chat_room.dart';
import 'package:preconnect/pages/shared_widgets/seat_blocks.dart';
import 'package:preconnect/pages/shared_widgets/entry_card.dart';
import 'package:preconnect/pages/shared_widgets/seat_card.dart';
import 'package:preconnect/pages/shared_widgets/seat_filters.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/ramadan.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/time_utils.dart';

enum _SwapFilter { matches, courses, all }

List<SeatCardData> swapWantCandidates({
  required Iterable<SeatCardData> seats,
  required String offerCourse,
  required Set<int> excluded,
  required String query,
}) {
  final code = offerCourse.toUpperCase();
  final byId = {for (final seat in seats) seat.sectionId: seat};
  final list = query.trim().isEmpty
      ? [
          for (final seat in byId.values)
            if (!excluded.contains(seat.sectionId) &&
                seat.courseCode.toUpperCase() == code)
              seat,
        ]
      : SeatFilters(query: query).apply(byId.values, excludedIds: excluded);
  sortSeatCardsByCourse(
    list,
    isPinned: (id) => byId[id]?.courseCode.toUpperCase() == code,
  );
  return list;
}

List<SeatCardData> swapOfferCandidates({
  required Iterable<SeatCardData> seats,
  required Set<int> excluded,
  required String query,
}) {
  if (query.trim().isEmpty) return const <SeatCardData>[];
  final byId = {for (final seat in seats) seat.sectionId: seat};
  final list = SeatFilters(
    query: query,
  ).apply(byId.values, excludedIds: excluded);
  sortSeatCardsByCourse(list, isPinned: (_) => false);
  return list;
}

class SectionSwapPage extends StatefulWidget {
  const SectionSwapPage({super.key});

  @override
  State<SectionSwapPage> createState() => _SectionSwapPageState();
}

class _SectionSwapPageState extends State<SectionSwapPage> {
  final ChatService _chat = ChatService.instance;
  final SeatStatusService _seatService = SeatStatusService();
  final TextEditingController _search = TextEditingController();
  final Map<int, SeatCardData> _seats = <int, SeatCardData>{};
  final ValueNotifier<int> _seatsChanged = ValueNotifier<int>(0);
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
    _seatStream = SeatStream.instance.updates.listen(_applySeatCounts);
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_seatStream?.cancel());
    _search.dispose();
    _seatsChanged.dispose();
    super.dispose();
  }

  Future<void> _loadSeats(int semesterId) async {
    final cached = await _seatService.loadCachedDetails();
    if (cached != null) _applySeats(cached, semesterId);
    try {
      _applySeats(await _seatService.fetchRealtimeSections(), semesterId);
    } catch (_) {}
    final archive = SeatStatusService.archiveKeyFor(semesterId);
    if (archive == null || _seats.isNotEmpty || !mounted) return;
    try {
      _applySeats(await _seatService.archiveSections(archive), semesterId);
    } catch (_) {}
  }

  void _applySeats(
    Map<int, SeatStatusDetailsResponse> details,
    int semesterId,
  ) {
    if (!mounted) return;
    setState(() {
      for (final card in seatCardsFromDetails(
        details.values.where(
          (detail) => semesterId <= 0 || detail.semesterSessionId == semesterId,
        ),
      )) {
        _seats[card.sectionId] = card;
      }
    });
    _seatsChanged.value++;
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
    if (!changed) return;
    setState(() {});
    _seatsChanged.value++;
  }

  Future<int> _latestSemesterId() async {
    try {
      await _seatService.fetchRealtimeSections();
    } catch (_) {
      await _seatService.loadCachedDetails();
    }
    return _seatService.liveSemesterId ?? 0;
  }

  Future<void> _load() async {
    try {
      final (swaps, (enrolledId, mine), latestId) = await (
        _chat.loadSwaps(),
        _chat.enrolledSections(),
        _latestSemesterId(),
      ).wait;
      if (!mounted) return;
      final semesterId = latestId > 0 ? latestId : enrolledId;
      setState(() {
        _swaps = swaps;
        if (_semesterId != semesterId || _seats.isEmpty) {
          unawaited(_loadSeats(semesterId));
        }
        _semesterId = semesterId;
        _mine = enrolledId == semesterId ? mine : const <Section>[];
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
          () => _error = 'Section Swap is unavailable. Check your connection.',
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

  Set<int> get _mySectionIds => {
    for (final s in _mine) s.sectionId,
    for (final post in _myPosts)
      if (!post.done) post.sectionId,
  };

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
    final myCourses = {
      for (final s in _mine) s.courseCode.toUpperCase(),
      for (final post in _myPosts)
        if (!post.done) post.courseCode.toUpperCase(),
    };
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
    if (_mine.isEmpty && _seats.isEmpty) {
      showAppSnackBar(context, 'No sections found for this semester.');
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
        seatsChanged: _seatsChanged,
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
    final semester =
        SeatStatusService.semesterLabelFor(_semesterId) ??
        titleCaseWords(
          AppStorage.instance.getStringSync(StorageKeys.currentSemester) ?? '',
        );
    return AppPageScaffold(
      title: 'Section Swap',
      subtitle: semester,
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
                  : 'No swaps yet.',
              action: _query.isEmpty && filter != _SwapFilter.matches
                  ? AppActionButton(
                      onPressed: _openCreate,
                      icon: Icons.add_rounded,
                      label: 'Create Swap',
                    )
                  : null,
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
      fontSize: 12,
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
              if (!post.confirmed)
                Text(
                  ' • Unconfirmed',
                  style: label.copyWith(color: AppPalette.warning),
                ),
              const Spacer(),
              Text(
                _when(post.updated),
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
            ],
          ),
          const Gap(2),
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
                fontSize: 13,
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
    required this.seatsChanged,
    required this.myPosts,
    required this.label,
  });

  final List<Section> mine;
  final Map<int, SeatCardData> seats;
  final Listenable seatsChanged;
  final List<SwapPost> myPosts;
  final String Function(int id) label;

  @override
  State<_CreateSwapSheet> createState() => _CreateSwapSheetState();
}

class _CreateSwapSheetState extends State<_CreateSwapSheet> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _otherSearch = TextEditingController();
  _SwapPick? _offer;
  bool _offerConfirmed = true;
  bool _pickingOther = false;
  String _otherQuery = '';
  final Set<int> _wants = <int>{};
  String _query = '';
  bool _busy = false;
  bool _isRamadan = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.seatsChanged.addListener(_refresh);
    _search.addListener(() {
      final next = _search.text.trim().toLowerCase();
      if (next != _query) setState(() => _query = next);
    });
    _otherSearch.addListener(() {
      final next = _otherSearch.text.trim().toLowerCase();
      if (next != _otherQuery) setState(() => _otherQuery = next);
    });
    unawaited(
      RamadanTiming.isRamadan()
          .then((value) {
            if (mounted && value) setState(() => _isRamadan = true);
          })
          .catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    widget.seatsChanged.removeListener(_refresh);
    _search.dispose();
    _otherSearch.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Set<int> get _enrolledIds => {
    for (final section in widget.mine) section.sectionId,
  };

  void _pickOffer(_SwapPick pick, {required bool confirmed}) {
    final existing = widget.myPosts
        .where((post) => !post.done && post.sectionId == pick.sectionId)
        .firstOrNull;
    setState(() {
      _error = null;
      _offer = pick;
      _offerConfirmed = confirmed;
      _pickingOther = false;
      _otherSearch.clear();
      _wants
        ..clear()
        ..addAll(existing?.wants ?? const <int>[]);
    });
  }

  void _toggleWant(int id) {
    setState(() {
      _error = null;
      if (_wants.contains(id)) {
        _wants.remove(id);
      } else {
        _wants.add(id);
      }
    });
  }

  List<SeatCardData> _candidates() {
    final offer = _offer;
    if (offer == null) return const <SeatCardData>[];
    return swapWantCandidates(
      seats: widget.seats.values,
      offerCourse: offer.courseCode,
      excluded: {..._enrolledIds, offer.sectionId, ..._wants},
      query: _query,
    );
  }

  List<SeatCardData> _otherCandidates() => swapOfferCandidates(
    seats: widget.seats.values,
    excluded: _enrolledIds,
    query: _otherQuery,
  );

  List<Widget> _otherPicker(TextStyle note) {
    final offer = _offer;
    final picked = offer != null && !_offerConfirmed;
    final results = _otherCandidates();
    return [
      if (picked)
        _card(offer, true, () => setState(() => _pickingOther = true)),
      if (!_pickingOther)
        AppActionButton(
          label: picked ? 'Pick A Different Section' : 'Pick Another Section',
          icon: Icons.search_rounded,
          onPressed: () => setState(() => _pickingOther = true),
        )
      else ...[
        AppSearchField(
          controller: _otherSearch,
          query: _otherQuery,
          hintText: 'Search course, section or faculty',
          keySuffix: 'swap_offer',
        ),
        const Gap(12),
        for (final seat in results)
          _card(
            _SwapPick.seat(seat),
            false,
            () => _pickOffer(_SwapPick.seat(seat), confirmed: false),
          ),
        if (results.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              _otherQuery.isEmpty
                  ? 'Search to find your section.'
                  : 'No sections this semester match your search.',
              textAlign: TextAlign.center,
              style: note,
            ),
          ),
      ],
    ];
  }

  _SwapPick _wantPick(int id) {
    final seat = widget.seats[id];
    if (seat != null) return _SwapPick.seat(seat);
    return _SwapPick(
      sectionId: id,
      courseCode: widget.label(id),
      sectionName: '',
      slots: const <ClassSchedule>[],
      room: '',
      faculty: '',
      consumed: 0,
      total: 0,
    );
  }

  Future<void> _post() async {
    final offer = _offer;
    if (offer == null || _wants.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ChatService.instance.postSwap(offer.sectionId, _wants.toList());
      if (mounted) Navigator.of(context).pop(true);
    } on ChatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not post the swap.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(_SwapPick pick, bool selected, VoidCallback? onTap) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: _SwapPickCard(
        key: ValueKey('swap_pick_${pick.sectionId}'),
        pick: pick,
        selected: selected,
        isRamadan: _isRamadan,
        onTap: onTap,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    final offer = _offer;
    final results = _candidates();
    final note = TextStyle(fontSize: 12, color: textSecondary);
    final error = _error;
    return ListView(
      controller: bottomSheetScrollController(context),
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const AppSectionTitle(title: 'You Have'),
        const Gap(2),
        Text(
          widget.mine.isEmpty
              ? 'Connect shows no sections for you this semester yet.'
              : 'Your enrolled sections from Connect.',
          style: note,
        ),
        const Gap(10),
        for (final section in widget.mine)
          _card(
            _SwapPick.section(section, widget.seats[section.sectionId]),
            offer?.sectionId == section.sectionId,
            () => _pickOffer(
              _SwapPick.section(section, widget.seats[section.sectionId]),
              confirmed: true,
            ),
          ),
        if (widget.mine.isEmpty) ..._otherPicker(note),
        if (offer != null) ...[
          const Gap(12),
          const AppSectionTitle(title: 'You Want'),
          const Gap(4),
          Text('Search any section this semester.', style: note),
          const Gap(10),
          AppSearchField(
            controller: _search,
            query: _query,
            hintText: 'Search course, section or faculty',
            keySuffix: 'swap_want',
          ),
          const Gap(12),
          for (final id in _wants)
            _card(_wantPick(id), true, () => _toggleWant(id)),
          if (_wants.isNotEmpty) ...[
            const Gap(4),
            AppActionButton(
              label: 'Post Swap',
              icon: Icons.swap_horiz_rounded,
              outlined: false,
              backgroundColor: AppPalette.primary,
              foregroundColor: Colors.white,
              isLoading: _busy,
              onPressed: _post,
            ),
            if (error != null) ...[
              const Gap(8),
              Text(
                error,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppPalette.danger),
              ),
            ],
            const Gap(16),
          ],
          for (final seat in results)
            _card(
              _SwapPick.seat(seat),
              false,
              () => _toggleWant(seat.sectionId),
            ),
          if (results.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                _query.isEmpty
                    ? 'Search to find sections from other courses.'
                    : 'No sections this semester match your search.',
                textAlign: TextAlign.center,
                style: note,
              ),
            ),
        ],
      ],
    );
  }
}

class _SwapPick {
  const _SwapPick({
    required this.sectionId,
    required this.courseCode,
    required this.sectionName,
    required this.slots,
    required this.room,
    required this.faculty,
    required this.consumed,
    required this.total,
  });

  factory _SwapPick.seat(SeatCardData seat) => _SwapPick(
    sectionId: seat.sectionId,
    courseCode: seat.courseCode,
    sectionName: seat.sectionName,
    slots: [
      for (final slot in seat.classSchedule)
        ClassSchedule(
          startTime: slot.startTime,
          endTime: slot.endTime,
          day: slot.day,
        ),
    ],
    room: seat.room,
    faculty: seat.facultyInitial,
    consumed: seat.consumed,
    total: seat.total,
  );

  factory _SwapPick.section(Section section, SeatCardData? seat) => seat != null
      ? _SwapPick.seat(seat)
      : _SwapPick(
          sectionId: section.sectionId,
          courseCode: section.courseCode,
          sectionName: section.sectionName,
          slots: section.sectionSchedule.classSchedules,
          room: section.roomNumber,
          faculty: section.faculty?.shortName ?? section.faculties,
          consumed: section.consumedSeat,
          total: section.capacity,
        );

  final int sectionId;
  final String courseCode;
  final String sectionName;
  final List<ClassSchedule> slots;
  final String room;
  final String faculty;
  final int consumed;
  final int total;
}

class _SwapPickCard extends StatelessWidget {
  const _SwapPickCard({
    super.key,
    required this.pick,
    required this.selected,
    required this.isRamadan,
    required this.onTap,
  });

  final _SwapPick pick;
  final bool selected;
  final bool isRamadan;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final first =
        pick.slots.firstOrNull ??
        const ClassSchedule(startTime: '', endTime: '', day: '');
    final days = <String>{
      for (final slot in pick.slots)
        if (slot.startTime == first.startTime &&
            slot.endTime == first.endTime &&
            slot.day.trim().length >= 3)
          slot.day.trim().substring(0, 3),
    };
    return ScheduleEntryCard(
      sectionName: pick.sectionName,
      courseCode: pick.courseCode,
      schedule: first,
      isRamadan: isRamadan,
      roomNumber: pick.room,
      faculties: pick.faculty,
      consumedSeat: pick.total > 0 ? pick.consumed : null,
      capacity: pick.total > 0 ? pick.total : null,
      weekdays: days.toList(),
      highlighted: selected,
      onTap: onTap,
      trailing: PickTick(selected: selected),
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
        message: 'You have no swaps yet.',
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
                  const Gap(2),
                  Text(
                    'Wants ${post.wants.map(label).join(', ')}',
                    style: TextStyle(fontSize: 13, color: textSecondary),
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
