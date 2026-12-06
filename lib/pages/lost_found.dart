import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoDatePicker, CupertinoDatePickerMode, showCupertinoModalPopup;
import 'package:flutter/foundation.dart';
import 'package:gap/gap.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/api/profile.dart';
import 'package:preconnect/model/chat.dart';
import 'package:preconnect/pages/chat_room.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/cached_image.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/time_utils.dart';

enum _Filter { all, lost, found, matches, mine }

const Duration _matchWindow = Duration(days: 3);

bool lostFoundMatches(LostFoundPost lost, LostFoundPost found) =>
    !lost.found &&
    found.found &&
    !lost.resolved &&
    !found.resolved &&
    lost.category == found.category &&
    lost.studentId != found.studentId &&
    found.when.difference(lost.when).abs() <= _matchWindow;

IconData lostFoundIcon(String category) => switch (category) {
  'ID Card' => Icons.badge_outlined,
  'Phone' => Icons.smartphone_rounded,
  'Wallet' => Icons.account_balance_wallet_outlined,
  'Keys' => Icons.key_rounded,
  'Earbuds' => Icons.headphones_rounded,
  'Charger' => Icons.power_outlined,
  'Bottle' => Icons.water_drop_outlined,
  'Umbrella' => Icons.beach_access_outlined,
  'Bag' => Icons.backpack_outlined,
  'Book' => Icons.menu_book_outlined,
  'Calculator' => Icons.calculate_outlined,
  'Laptop' => Icons.laptop_mac_rounded,
  'Glasses' => Icons.visibility_outlined,
  _ => Icons.category_outlined,
};

String posterLabel(String name, {required bool mine}) {
  final trimmed = name.trim();
  final shown = trimmed == trimmed.toUpperCase()
      ? trimmed.toLowerCase().replaceAllMapped(
          RegExp(r'(^|[\s.\-])([a-z])'),
          (m) => '${m[1]}${m[2]!.toUpperCase()}',
        )
      : trimmed;
  if (!mine) return shown.isEmpty ? 'Student' : shown;
  return shown.isEmpty ? 'You' : '$shown (You)';
}

String cardIdFrom(String text) =>
    RegExp(r'(?<!\d)(\d{8})(?!\d)').firstMatch(text)?.group(1) ?? '';

String _whenLabel(DateTime when) {
  final days = DateUtils.dateOnly(
    DateTime.now(),
  ).difference(DateUtils.dateOnly(when)).inDays;
  final time = AppTime.formatDateTime(when);
  if (days <= 0) return 'Today, $time';
  if (days == 1) return 'Yesterday, $time';
  return '${AppTime.formatDayMonth(when)}, $time';
}

class LostFoundPage extends StatefulWidget {
  const LostFoundPage({super.key, this.focusPostId});

  final String? focusPostId;

  @override
  State<LostFoundPage> createState() => _LostFoundPageState();
}

class _LostFoundPageState extends State<LostFoundPage> {
  final ChatService _chat = ChatService.instance;
  final TextEditingController _search = TextEditingController();
  final Set<String> _busy = <String>{};
  late List<LostFoundPost> _posts = _chat.cachedLostFound();
  late bool _loading = _posts.isEmpty;
  String? _error;
  _Filter _filter = _Filter.all;
  String _query = '';

  String get _meId => _chat.me?.id ?? '';

  @override
  void initState() {
    super.initState();
    unawaited(ChatService.markUsed());
    _search.addListener(() {
      final next = _search.text.trim().toLowerCase();
      if (next != _query) setState(() => _query = next);
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final posts = await _chat.loadLostFound();
      if (!mounted) return;
      setState(() {
        _posts = posts;
        _error = null;
      });
    } on ChatException catch (error) {
      _failed(error.message);
    } catch (_) {
      _failed(
        _posts.isEmpty
            ? 'Lost & Found is unavailable. Check your connection.'
            : 'Offline. Showing stored data.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _failed(String message) {
    if (!mounted) return;
    if (_posts.isEmpty) {
      setState(() => _error = message);
      return;
    }
    showAppSnackBar(context, message);
  }

  List<LostFoundPost> get _myOpenLost => [
    for (final post in _posts)
      if (post.studentId == _meId && !post.found && !post.resolved) post,
  ];

  bool _isMatch(LostFoundPost post) =>
      _myOpenLost.any((lost) => lostFoundMatches(lost, post));

  bool _matchesQuery(LostFoundPost post) {
    if (_query.isEmpty) return true;
    return [
      post.title,
      post.category,
      post.place,
      if (!post.isPrivate || post.studentId == _meId) post.details,
    ].join(' ').toLowerCase().contains(_query);
  }

  List<LostFoundPost> _visible() {
    final list = [
      for (final post in _posts)
        if (_matchesQuery(post) &&
            switch (_filter) {
              _Filter.all => !post.resolved,
              _Filter.lost => !post.found && !post.resolved,
              _Filter.found => post.found && !post.resolved,
              _Filter.matches => _isMatch(post),
              _Filter.mine => post.studentId == _meId,
            })
          post,
    ];
    final focus = widget.focusPostId;
    list.sort((a, b) {
      if (a.id == focus) return -1;
      if (b.id == focus) return 1;
      return b.created.compareTo(a.created);
    });
    return list;
  }

  ChatRoom? _roomFor(LostFoundPost post) => _chat.rooms.value
      .where((room) => room.key == 'lostfound:${post.id}:$_meId')
      .firstOrNull;

  Future<void> _openRoom(ChatRoom room) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => ChatRoomPage(room: room)));

  Future<void> _message(LostFoundPost post) async {
    final existing = _roomFor(post);
    if (existing != null) return _openRoom(existing);
    setState(() => _busy.add(post.id));
    try {
      final room = await _chat.messageLostFound(post.id);
      if (!mounted) return;
      if (room == null) {
        showAppSnackBar(context, 'Could not open the chat. Try again.');
      } else {
        await _openRoom(room);
      }
    } on ChatException catch (error) {
      if (mounted) showAppSnackBar(context, error.message);
    } catch (_) {
      if (mounted) showAppSnackBar(context, 'Could not open the chat.');
    } finally {
      if (mounted) setState(() => _busy.remove(post.id));
    }
  }

  Future<void> _resolve(LostFoundPost post) =>
      showAppConfirmationWithActionDialog(
        context,
        icon: Icons.check_rounded,
        title: post.found ? 'Returned' : 'Got It Back',
        message: 'Mark "${post.title}" as resolved? It will leave the board.',
        confirmLabel: 'Resolved',
        confirmColor: AppPalette.accent,
        onConfirm: () => _run(post, () => _chat.resolveLostFound(post.id)),
      );

  Future<void> _delete(LostFoundPost post) =>
      showAppConfirmationWithActionDialog(
        context,
        icon: Icons.delete_outline_rounded,
        title: 'Delete Post',
        message: 'Delete "${post.title}"? This cannot be undone.',
        confirmLabel: 'Delete',
        confirmColor: AppPalette.danger,
        onConfirm: () => _run(post, () => _chat.deleteLostFound(post.id)),
      );

  Future<void> _run(LostFoundPost post, Future<void> Function() action) async {
    setState(() => _busy.add(post.id));
    try {
      await action();
      await _load();
    } on ChatException catch (error) {
      if (mounted) showAppSnackBar(context, error.message);
    } catch (_) {
      if (mounted) showAppSnackBar(context, 'Please try again.');
    } finally {
      if (mounted) setState(() => _busy.remove(post.id));
    }
  }

  Future<void> _openCreate() async {
    final posted = await showAppBottomSheet<LostFoundPost>(
      context,
      title: 'New Post',
      initialChildSize: 0.92,
      builder: (sheetContext, textPrimary, textSecondary) => const _PostSheet(),
    );
    if (posted == null || !mounted) return;
    await _load();
    if (!mounted) return;
    final matches = posted.found
        ? 0
        : _posts.where((post) => lostFoundMatches(posted, post)).length;
    setState(() => _filter = matches > 0 ? _Filter.matches : _Filter.all);
    showAppSnackBar(
      context,
      matches > 0
          ? '$matches possible ${matches == 1 ? 'match' : 'matches'} found.'
          : 'Posted.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: 'Lost & Found',
      subtitle: 'Campus Board',
      icon: Icons.travel_explore_rounded,
      actions: [
        HeaderActionButton(
          icon: Icons.add_circle_outline_rounded,
          tooltip: 'New Post',
          onTap: _openCreate,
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
          AppEmptyState(message: error, icon: Icons.travel_explore_rounded),
        ],
      );
    }
    final visible = _visible();
    final hasLost = _myOpenLost.isNotEmpty;
    return ValueListenableBuilder<List<ChatRoom>>(
      valueListenable: _chat.rooms,
      builder: (context, _, _) => AppRefreshList(
        onRefresh: _load,
        children: [
          AppSearchField(
            controller: _search,
            query: _query,
            hintText: 'Search item, category or place',
            keySuffix: 'lost_found',
          ),
          const Gap(12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (value, label) in [
                (_Filter.all, 'All'),
                (_Filter.lost, 'Lost'),
                (_Filter.found, 'Found'),
                if (hasLost) (_Filter.matches, 'Matches'),
                (_Filter.mine, 'My Posts'),
              ])
                AppSelectChip(
                  label: label,
                  selected: _filter == value,
                  compact: true,
                  showArrow: false,
                  onTap: () => setState(() => _filter = value),
                ),
            ],
          ),
          const Gap(12),
          if (visible.isEmpty)
            AppEmptyState(
              icon: Icons.travel_explore_rounded,
              message: _query.isNotEmpty
                  ? 'No posts match your search.'
                  : _filter == _Filter.matches
                  ? 'No matching found items yet. We will notify you.'
                  : _filter == _Filter.mine
                  ? 'You have not posted anything yet.'
                  : 'Nothing here yet. Tap + to post an item.',
            )
          else
            for (final post in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _PostCard(
                  post: post,
                  mine: post.studentId == _meId,
                  match: _isMatch(post),
                  focused: post.id == widget.focusPostId,
                  hasChat: _roomFor(post) != null,
                  busy: _busy.contains(post.id),
                  onMessage: () => _message(post),
                  onResolve: () => _resolve(post),
                  onDelete: () => _delete(post),
                ),
              ),
          const Gap(48),
        ],
      ),
    );
  }
}

class _PostCard extends StatelessWidget {
  const _PostCard({
    required this.post,
    required this.mine,
    required this.match,
    required this.focused,
    required this.hasChat,
    required this.busy,
    required this.onMessage,
    required this.onResolve,
    required this.onDelete,
  });

  final LostFoundPost post;
  final bool mine;
  final bool match;
  final bool focused;
  final bool hasChat;
  final bool busy;
  final VoidCallback onMessage;
  final VoidCallback onResolve;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final accent = post.found ? AppPalette.accent : AppPalette.danger;
    final hidden = post.isPrivate && !mine;
    final small = TextStyle(fontSize: 12, color: textSecondary);
    return AppCard(
      isHighlighted: match || focused,
      highlightColor: match ? AppPalette.accent : AppPalette.primary,
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (post.photos.isNotEmpty && !hidden)
            _PostPhoto(post: post, name: post.photos.first)
          else
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(lostFoundIcon(post.category), color: accent),
            ),
          const Gap(10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: match
                            ? 'Possible Match'
                            : post.resolved
                            ? 'Resolved'
                            : post.found
                            ? 'Found'
                            : 'Lost',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: post.resolved ? textSecondary : accent,
                        ),
                      ),
                      TextSpan(
                        text: ' · ${post.category} · ${_whenLabel(post.when)}',
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
                const Gap(2),
                Text(
                  post.title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
                const Gap(3),
                _InfoLine(
                  icon: Icons.person_outline,
                  text: posterLabel(post.studentName, mine: mine),
                ),
                if (post.place.isNotEmpty) ...[
                  const Gap(2),
                  _InfoLine(icon: Icons.place_outlined, text: post.place),
                ],
                if (post.found && post.nowAt.isNotEmpty) ...[
                  const Gap(2),
                  _InfoLine(
                    icon: Icons.inventory_2_outlined,
                    text: 'Now at ${post.nowAt}',
                  ),
                ],
                if (hidden) ...[
                  const Gap(6),
                  Text(
                    'Details hidden. Prove it is yours in chat.',
                    style: small,
                  ),
                ] else if (post.details.isNotEmpty) ...[
                  const Gap(6),
                  Text(
                    post.details,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: textPrimary),
                  ),
                ],
              ],
            ),
          ),
          const Gap(2),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!mine && !post.resolved)
                _CardAction(
                  icon: Icons.chat_bubble_outline_rounded,
                  tooltip: hasChat ? 'Open Chat' : 'Message',
                  color: Colors.white,
                  background: AppPalette.primary,
                  busy: busy,
                  onTap: onMessage,
                ),
              if (mine && !post.resolved)
                _CardAction(
                  icon: Icons.check_circle_outline_rounded,
                  tooltip: post.found ? 'Returned' : 'Got It Back',
                  color: AppPalette.accent,
                  busy: busy,
                  onTap: onResolve,
                ),
              if (mine)
                _CardAction(
                  icon: Icons.delete_outline_rounded,
                  tooltip: 'Delete',
                  color: AppPalette.danger,
                  onTap: busy ? null : onDelete,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardAction extends StatelessWidget {
  const _CardAction({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
    this.background,
    this.busy = false,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final Color? background;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: busy ? null : onTap,
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: background,
        disabledBackgroundColor: background,
      ),
      icon: busy
          ? AppSpinner(size: 16, color: color)
          : Icon(icon, size: 21, color: color),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = AppPalette.textSecondary(context);
    return Row(
      children: [
        Icon(icon, size: 14, color: color),
        const Gap(4),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: color),
          ),
        ),
      ],
    );
  }
}

class _PostPhoto extends StatelessWidget {
  const _PostPhoto({required this.post, required this.name});

  final LostFoundPost post;
  final String name;

  @override
  Widget build(BuildContext context) {
    final chat = ChatService.instance;
    return GestureDetector(
      onTap: () => unawaited(_openFull(context)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox.square(
          dimension: 56,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FutureBuilder<String>(
                future: chat.lostFoundPhotoUrl(post, name),
                builder: (context, snapshot) {
                  final url = snapshot.data;
                  return url == null
                      ? const Center(child: AppSpinner(size: 18))
                      : CachedImage(
                          url: url,
                          cacheKey: chat.lostFoundPhotoKey(post, name),
                          fit: BoxFit.cover,
                        );
                },
              ),
              if (post.photos.length > 1)
                Positioned(
                  right: 3,
                  bottom: 3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${post.photos.length}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFull(BuildContext context) async {
    final chat = ChatService.instance;
    final urls = await Future.wait([
      for (final photo in post.photos)
        chat.lostFoundPhotoUrl(post, photo, thumb: false),
    ]);
    if (!context.mounted) return;
    await showAppBottomSheet<void>(
      context,
      title: post.title,
      initialChildSize: 0.86,
      builder: (sheetContext, textPrimary, textSecondary) => ListView(
        controller: bottomSheetScrollController(sheetContext),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.62,
            child: _PhotoPager(
              urls: urls,
              keys: [
                for (final photo in post.photos)
                  chat.lostFoundPhotoKey(post, photo, thumb: false),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoPager extends StatefulWidget {
  const _PhotoPager({required this.urls, required this.keys});

  final List<String> urls;
  final List<String> keys;

  @override
  State<_PhotoPager> createState() => _PhotoPagerState();
}

class _PhotoPagerState extends State<_PhotoPager> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final count = widget.urls.length;
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            itemCount: count,
            onPageChanged: (value) => setState(() => _index = value),
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: InteractiveViewer(
                  child: CachedImage(
                    url: widget.urls[i],
                    cacheKey: widget.keys[i],
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (count > 1) ...[
          const Gap(10),
          Text(
            '${_index + 1} / $count',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppPalette.textSecondary(context),
            ),
          ),
        ],
      ],
    );
  }
}

class _PostSheet extends StatefulWidget {
  const _PostSheet();

  @override
  State<_PostSheet> createState() => _PostSheetState();
}

class _PostSheetState extends State<_PostSheet> {
  static const int _maxPhotos = 3;

  final TextEditingController _title = TextEditingController();
  final TextEditingController _place = TextEditingController();
  final TextEditingController _nowAt = TextEditingController();
  final TextEditingController _details = TextEditingController();
  final List<Uint8List> _photos = <Uint8List>[];
  late bool _found =
      AppStorage.instance.getStringSync(StorageKeys.lostFoundLastType) ==
      'found';
  String? _category = AppStorage.instance.getStringSync(
    StorageKeys.lostFoundLastCategory,
  );
  DateTime _when = DateTime.now();
  bool _private = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!lostFoundCategories.contains(_category)) _category = null;
    _fillOwnCard();
  }

  String _autoTitle = '';
  String _autoDetails = '';

  void _fillOwnCard() {
    if (_found || _category != 'ID Card') {
      if (_autoTitle.isNotEmpty && _title.text == _autoTitle) _title.clear();
      if (_autoDetails.isNotEmpty && _details.text == _autoDetails) {
        _details.clear();
      }
      _autoTitle = '';
      _autoDetails = '';
      return;
    }
    final profile = ProfileService.storedProfileSync();
    final lines = [
      for (final (label, key) in const [
        ('Name', 'fullName'),
        ('Student ID', 'studentId'),
        ('Department', 'departmentName'),
      ])
        if ((profile[key] ?? '').trim().isNotEmpty)
          '$label: ${profile[key]!.trim()}',
    ];
    if (lines.isEmpty) return;
    if (_title.text.trim().isEmpty) {
      _title.text = _autoTitle = 'Student ID card';
    }
    if (_details.text.trim().isEmpty) {
      _details.text = _autoDetails = lines.join('\n');
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _nowAt.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _addPhotos(ImageSource source) async {
    final picker = ImagePicker();
    final left = _maxPhotos - _photos.length;
    if (left <= 0) return;
    final files = source == ImageSource.camera
        ? [?await picker.pickImage(source: ImageSource.camera)]
        : await picker.pickMultiImage(limit: left > 1 ? left : 2);
    final bytes = await Future.wait(
      files.take(left).map((file) => file.readAsBytes()),
    );
    if (!mounted || bytes.isEmpty) return;
    setState(() => _photos.addAll(bytes));
  }

  String get _cardId => cardIdFrom('${_title.text} ${_details.text}');

  Future<void> _pickWhen() async {
    final now = DateTime.now();
    final earliest = now.subtract(const Duration(days: 60));
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      var picked = _when;
      await showCupertinoModalPopup<void>(
        context: context,
        builder: (popupContext) => Container(
          height: 280,
          color: AppPalette.card(popupContext),
          child: SafeArea(
            top: false,
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.dateAndTime,
              initialDateTime: _when,
              minimumDate: earliest,
              maximumDate: now,
              onDateTimeChanged: (value) => picked = value,
            ),
          ),
        ),
      );
      if (mounted) setState(() => _when = picked);
      return;
    }
    final date = await showDatePicker(
      context: context,
      initialDate: _when,
      firstDate: earliest,
      lastDate: now,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when),
    );
    if (!mounted) return;
    final value = DateTime(
      date.year,
      date.month,
      date.day,
      time?.hour ?? _when.hour,
      time?.minute ?? _when.minute,
    );
    setState(() => _when = value.isAfter(now) ? now : value);
  }

  Future<void> _submit() async {
    final category = _category;
    final title = _title.text.trim();
    if (category == null) {
      setState(() => _error = 'Pick a category.');
      return;
    }
    if (title.isEmpty) {
      setState(() => _error = 'Add a short title.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final post = await ChatService.instance.postLostFound(
        found: _found,
        category: category,
        title: title,
        when: _when,
        details: _details.text.trim(),
        place: _place.text.trim(),
        nowAt: _found ? _nowAt.text.trim() : '',
        isPrivate: _found && _private,
        photos: _photos,
        cardId: _found && category == 'ID Card' ? _cardId : '',
      );
      unawaited(
        AppStorage.instance.setString(
          StorageKeys.lostFoundLastType,
          _found ? 'found' : 'lost',
        ),
      );
      unawaited(
        AppStorage.instance.setString(
          StorageKeys.lostFoundLastCategory,
          category,
        ),
      );
      if (mounted) Navigator.of(context).pop(post);
    } on ChatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not post. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _chips(
    List<String> values,
    String current,
    void Function(String) onTap,
  ) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final value in values)
        AppSelectChip(
          label: value,
          selected: value == current,
          compact: true,
          showArrow: false,
          onTap: () => onTap(value),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    final note = TextStyle(fontSize: 12, color: textSecondary);
    final category = _category;
    final error = _error;
    final idCard = _found && category == 'ID Card';
    return ListView(
      controller: bottomSheetScrollController(context),
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Row(
          children: [
            for (final (found, label) in const [
              (false, 'I Lost'),
              (true, 'I Found'),
            ])
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: found ? 0 : 8),
                  child: AppSelectChip(
                    label: label,
                    selected: _found == found,
                    showArrow: false,
                    onTap: () => setState(() {
                      _found = found;
                      _fillOwnCard();
                    }),
                  ),
                ),
              ),
          ],
        ),
        const Gap(12),
        Row(
          children: [
            for (var i = 0; i < _photos.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _photos[i],
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: 2,
                      right: 2,
                      child: GestureDetector(
                        onTap: () => setState(() => _photos.removeAt(i)),
                        child: const CircleAvatar(
                          radius: 11,
                          backgroundColor: Colors.black54,
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_photos.length < _maxPhotos) ...[
              _AddPhoto(
                icon: Icons.photo_camera_outlined,
                onTap: () => _addPhotos(ImageSource.camera),
              ),
              const Gap(8),
              _AddPhoto(
                icon: Icons.photo_library_outlined,
                onTap: () => _addPhotos(ImageSource.gallery),
              ),
            ],
            if (_photos.length < 2) ...[
              const Gap(10),
              Expanded(child: Text('Optional. Up to 3 photos.', style: note)),
            ],
          ],
        ),
        const Gap(12),
        _chips(
          lostFoundCategories,
          category ?? '',
          (value) => setState(() {
            _category = value;
            _fillOwnCard();
          }),
        ),
        const Gap(12),
        TextField(
          controller: _title,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          spellCheckConfiguration: appSpellCheck,
          textInputAction: TextInputAction.next,
          decoration: appInputDecoration(
            context,
            hintText: 'Title, e.g. Black leather wallet',
            borderRadius: 14,
          ),
        ),
        const Gap(10),
        AppActionButton(
          label: '${_found ? 'Found' : 'Lost'} ${_whenLabel(_when)}',
          icon: Icons.schedule_rounded,
          onPressed: _pickWhen,
        ),
        const Gap(10),
        TextField(
          controller: _place,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: appInputDecoration(
            context,
            hintText: 'Place, e.g. Library 4th floor',
            borderRadius: 14,
          ),
        ),
        if (_found) ...[
          const Gap(10),
          TextField(
            controller: _nowAt,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: appInputDecoration(
              context,
              hintText: 'Now at, e.g. With me, Security desk',
              borderRadius: 14,
            ),
          ),
        ],
        const Gap(10),
        TextField(
          controller: _details,
          minLines: 1,
          maxLines: 5,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
          spellCheckConfiguration: appSpellCheck,
          decoration: appInputDecoration(
            context,
            hintText: idCard
                ? 'Details: name and student ID on the card'
                : 'Details (optional): color, brand, what is inside',
            borderRadius: 14,
          ),
        ),
        if (idCard) ...[
          const Gap(6),
          ListenableBuilder(
            listenable: Listenable.merge([_title, _details]),
            builder: (context, _) => Text(
              _cardId.isEmpty
                  ? 'Add the student ID from the card to notify the owner.'
                  : 'The owner gets a notification if they use PreConnect.',
              style: note,
            ),
          ),
        ],
        if (_found)
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _private,
            onChanged: (value) => setState(() => _private = value),
            title: const Text('Hide details for proof'),
            subtitle: Text('The owner describes it in chat.', style: note),
          )
        else
          const Gap(12),
        AppActionButton(
          label: 'Post',
          icon: Icons.send_rounded,
          outlined: false,
          backgroundColor: AppPalette.primary,
          foregroundColor: Colors.white,
          isLoading: _busy,
          onPressed: _submit,
        ),
        if (error != null) ...[
          const Gap(8),
          Text(
            error,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppPalette.danger),
          ),
        ],
      ],
    );
  }
}

class _AddPhoto extends StatelessWidget {
  const _AddPhoto({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = AppPalette.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Icon(icon, color: color),
      ),
    );
  }
}
