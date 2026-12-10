import 'dart:async';
import 'dart:typed_data';

import 'package:gap/gap.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/model/chat.dart';
import 'package:preconnect/pages/chat_room.dart';
import 'package:preconnect/pages/shared_widgets/info_line.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/time_utils.dart';

enum _Filter { matches, lost, found, all }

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

String _dayLabel(DateTime when) => switch (DateUtils.dateOnly(
  DateTime.now(),
).difference(DateUtils.dateOnly(when)).inDays) {
  <= 0 => 'Today',
  1 => 'Yesterday',
  _ => AppTime.formatDayMonth(when),
};

String _whenLabel(DateTime when) =>
    '${_dayLabel(when)}, ${AppTime.formatDateTime(when)}';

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
  _Filter? _filter;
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

  bool _mine(LostFoundPost post) => post.studentId == _meId;

  List<LostFoundPost> get _myOpenLost => [
    for (final post in _posts)
      if (_mine(post) && !post.found && !post.resolved) post,
  ];

  List<LostFoundPost> get _myPosts =>
      [
        for (final post in _posts)
          if (_mine(post)) post,
      ]..sort((a, b) {
        if (a.resolved != b.resolved) return a.resolved ? 1 : -1;
        return b.created.compareTo(a.created);
      });

  List<LostFoundPost> _board() => [
    for (final post in _posts)
      if (!post.resolved && (!_mine(post) || post.id == widget.focusPostId))
        post,
  ];

  bool Function(LostFoundPost) _matcher() {
    final lost = _myOpenLost;
    return (post) => lost.any((item) => lostFoundMatches(item, post));
  }

  bool _matchesQuery(LostFoundPost post) {
    if (_query.isEmpty) return true;
    return [
      post.title,
      post.category,
      post.place,
      if (!post.isPrivate || _mine(post)) post.details,
    ].join(' ').toLowerCase().contains(_query);
  }

  List<LostFoundPost> _visible(
    _Filter filter,
    bool Function(LostFoundPost) isMatch,
  ) {
    final focus = widget.focusPostId;
    final list = [
      for (final post in _board())
        if (_matchesQuery(post) &&
            (post.id == focus ||
                switch (filter) {
                  _Filter.matches => isMatch(post),
                  _Filter.lost => !post.found,
                  _Filter.found => post.found,
                  _Filter.all => true,
                }))
          post,
    ];
    list.sort((a, b) {
      if (a.id == focus) return -1;
      if (b.id == focus) return 1;
      final byMatch = (isMatch(b) ? 1 : 0) - (isMatch(a) ? 1 : 0);
      return byMatch != 0 ? byMatch : b.created.compareTo(a.created);
    });
    return list;
  }

  ChatRoom? _roomFor(LostFoundPost post) => _chat.rooms.value
      .where((room) => room.key == 'lostfound:${post.id}:$_meId')
      .firstOrNull;

  List<ChatRoom> _roomsFor(LostFoundPost post) => [
    for (final room in _chat.rooms.value)
      if (room.key.startsWith('lostfound:${post.id}:')) room,
  ];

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

  Future<void> _openMine() {
    return showAppBottomSheet<void>(
      context,
      title: 'My Posts',
      builder: (sheetContext, textPrimary, textSecondary) => _MyPostsSheet(
        posts: _myPosts,
        roomsFor: _roomsFor,
        onChats: (rooms) {
          Navigator.of(sheetContext).pop();
          unawaited(_openRoom(rooms.first));
        },
        onResolve: (post) => _close(sheetContext, post, resolve: true),
        onDelete: (post) => _close(sheetContext, post, resolve: false),
      ),
    );
  }

  Future<void> _close(
    BuildContext sheetContext,
    LostFoundPost post, {
    required bool resolve,
  }) {
    return showAppConfirmationWithActionDialog(
      sheetContext,
      icon: resolve ? Icons.check_rounded : Icons.delete_outline_rounded,
      title: resolve ? _resolveLabel(post) : 'Delete Post',
      message: resolve
          ? 'Mark ${post.title} as resolved? It will leave the board.'
          : 'Delete ${post.title}? This cannot be undone.',
      confirmLabel: resolve ? 'Resolved' : 'Delete',
      confirmColor: resolve ? AppPalette.accent : AppPalette.danger,
      onConfirm: () async {
        try {
          await (resolve
              ? _chat.resolveLostFound(post.id)
              : _chat.deleteLostFound(post.id));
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
    return AppPageScaffold(
      title: 'Lost & Found',
      subtitle: 'PreConnect Board',
      icon: Icons.travel_explore_rounded,
      actions: [
        HeaderActionButton(
          icon: Icons.person_outline_rounded,
          tooltip: 'My Posts',
          onTap: _loading || _error != null ? null : _openMine,
        ),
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
    final isMatch = _matcher();
    final hasLost = _myOpenLost.isNotEmpty;
    var filter =
        _filter ?? (_board().any(isMatch) ? _Filter.matches : _Filter.all);
    if (filter == _Filter.matches && !hasLost) filter = _Filter.all;
    final visible = _visible(filter, isMatch);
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
                if (hasLost) (_Filter.matches, 'Matches'),
                (_Filter.lost, 'Lost'),
                (_Filter.found, 'Found'),
                (_Filter.all, 'All'),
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
              icon: Icons.travel_explore_rounded,
              message: _query.isNotEmpty
                  ? 'No posts match your search.'
                  : filter == _Filter.matches
                  ? 'No matches yet. We will notify you.'
                  : 'No posts yet.',
              action: _query.isEmpty && filter != _Filter.matches
                  ? AppActionButton(
                      onPressed: _openCreate,
                      icon: Icons.add_rounded,
                      label: 'New Post',
                    )
                  : null,
            )
          else
            for (final post in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _PostCard(
                  post: post,
                  mine: _mine(post),
                  match: isMatch(post),
                  focused: post.id == widget.focusPostId,
                  hasChat: _roomFor(post) != null,
                  busy: _busy.contains(post.id),
                  onMessage: () => _message(post),
                ),
              ),
          const Gap(48),
        ],
      ),
    );
  }
}

String _resolveLabel(LostFoundPost post) =>
    post.found ? 'Returned' : 'Got It Back';

class _PostCard extends StatelessWidget {
  const _PostCard({
    required this.post,
    required this.mine,
    required this.match,
    required this.focused,
    required this.hasChat,
    required this.busy,
    required this.onMessage,
  });

  final LostFoundPost post;
  final bool mine;
  final bool match;
  final bool focused;
  final bool hasChat;
  final bool busy;
  final VoidCallback onMessage;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final hidden = post.isPrivate && !mine;
    final color = match || post.found ? AppPalette.accent : AppPalette.danger;
    final showCategory =
        post.category.trim().toLowerCase() != post.title.trim().toLowerCase();
    return AppCard(
      isHighlighted: match || focused,
      highlightColor: match ? AppPalette.accent : AppPalette.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (post.photos.isNotEmpty && !hidden) ...[
            _PostPhotos(post: post),
            const Gap(10),
          ],
          Row(
            children: [
              AppIcon(lostFoundIcon(post.category), size: 16, color: color),
              const Gap(6),
              Text(
                match
                    ? 'Match For You'
                    : post.found
                    ? 'Found'
                    : 'Lost',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              const Spacer(),
              Text(
                _whenLabel(post.when),
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
            ],
          ),
          const Gap(8),
          Text(
            post.title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const Gap(8),
          if (showCategory) InfoLine(label: 'Category', value: post.category),
          if (post.place.isNotEmpty)
            InfoLine(label: 'Place', value: post.place),
          if (post.found && post.nowAt.isNotEmpty)
            InfoLine(label: 'Now At', value: post.nowAt),
          InfoLine(
            label: 'Posted By',
            value: posterLabel(post.studentName, mine: mine),
          ),
          if (hidden) ...[
            const Gap(8),
            Text(
              'Details hidden. Prove it is yours in chat.',
              style: TextStyle(fontSize: 13, color: textSecondary),
            ),
          ] else if (post.details.isNotEmpty) ...[
            const Gap(8),
            Text(
              post.details,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: textPrimary),
            ),
          ],
          if (!mine) ...[
            const Gap(12),
            SizedBox(
              width: double.infinity,
              child: AppActionButton(
                label: hasChat ? 'Open Chat' : 'Message',
                icon: Icons.chat_bubble_outline_rounded,
                outlined: false,
                backgroundColor: AppPalette.primary,
                foregroundColor: Colors.white,
                isLoading: busy,
                onPressed: onMessage,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MyPostsSheet extends StatelessWidget {
  const _MyPostsSheet({
    required this.posts,
    required this.roomsFor,
    required this.onChats,
    required this.onResolve,
    required this.onDelete,
  });

  final List<LostFoundPost> posts;
  final List<ChatRoom> Function(LostFoundPost post) roomsFor;
  final void Function(List<ChatRoom> rooms) onChats;
  final Future<void> Function(LostFoundPost post) onResolve;
  final Future<void> Function(LostFoundPost post) onDelete;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    if (posts.isEmpty) {
      return const AppEmptyState(
        icon: Icons.travel_explore_rounded,
        message: 'You have no posts yet.',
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
                          post.title,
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
                    '${post.found ? 'Found' : 'Lost'} · ${_whenLabel(post.when)}',
                    style: TextStyle(fontSize: 13, color: textSecondary),
                  ),
                  const Gap(12),
                  Row(
                    children: [
                      if (!post.resolved) ...[
                        Expanded(
                          child: AppActionButton(
                            label: _resolveLabel(post),
                            icon: Icons.check_rounded,
                            onPressed: () => onResolve(post),
                          ),
                        ),
                        const Gap(8),
                      ],
                      Expanded(
                        child: AppActionButton(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          foregroundColor: AppPalette.danger,
                          onPressed: () => onDelete(post),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _status(LostFoundPost post) {
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w700);
    if (post.resolved) {
      return Text('Resolved', style: style.copyWith(color: AppPalette.accent));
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

class _PostPhotos extends StatefulWidget {
  const _PostPhotos({required this.post});

  final LostFoundPost post;

  @override
  State<_PostPhotos> createState() => _PostPhotosState();
}

class _PostPhotosState extends State<_PostPhotos> {
  final ChatService _chat = ChatService.instance;
  late final Future<List<String>> _urls = Future.wait([
    for (final name in widget.post.photos)
      _chat.lostFoundPhotoUrl(widget.post, name),
  ]);

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
    future: _urls,
    builder: (context, snapshot) {
      final urls = snapshot.data;
      if (urls == null) {
        return const AspectRatio(
          aspectRatio: 4 / 3,
          child: Center(child: AppSpinner(size: 18)),
        );
      }
      return ImageCarousel(
        imageUrls: urls,
        cacheKeys: [
          for (final name in widget.post.photos)
            _chat.lostFoundPhotoKey(widget.post, name),
        ],
        aspectRatio: 4 / 3,
        borderRadius: 12,
      );
    },
  );
}

class _PostSheet extends StatefulWidget {
  const _PostSheet();

  @override
  State<_PostSheet> createState() => _PostSheetState();
}

class _PostSheetState extends State<_PostSheet> {
  static const int _maxPhotos = 10;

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

  Future<void> _pickCategory() async {
    final picked = await showAppSelectSheet<String>(
      context,
      title: 'Category',
      options: [
        for (final category in lostFoundCategories)
          AppSelectOption<String>(
            value: category,
            label: category,
            icon: lostFoundIcon(category),
          ),
      ],
      selectedValue: _category,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _category = picked;
      _error = null;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showAppDatePicker(
      context,
      initialDate: _when,
      dayCount: 60,
      past: true,
    );
    if (picked == null || !mounted) return;
    _setWhen(
      DateTime(picked.year, picked.month, picked.day, _when.hour, _when.minute),
    );
  }

  Future<void> _pickTime() async {
    final picked = await showAppTimePicker(
      context,
      initialTime: TimeOfDay.fromDateTime(_when),
    );
    if (picked == null || !mounted) return;
    _setWhen(
      DateTime(_when.year, _when.month, _when.day, picked.hour, picked.minute),
    );
  }

  void _setWhen(DateTime value) {
    final now = DateTime.now();
    setState(() => _when = value.isAfter(now) ? now : value);
  }

  Future<void> _submit() async {
    final category = _category;
    if (category == null) {
      setState(() => _error = 'Pick a category.');
      return;
    }
    final title = _title.text.trim().isEmpty ? category : _title.text.trim();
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
        cardId: _found && category == 'ID Card'
            ? cardIdFrom('${_title.text} ${_details.text}')
            : '',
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

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    int maxLines = 1,
    int maxLength = 80,
  }) => TextField(
    controller: controller,
    minLines: 1,
    maxLines: maxLines,
    maxLength: maxLength,
    textCapitalization: TextCapitalization.sentences,
    spellCheckConfiguration: appSpellCheck,
    textInputAction: maxLines > 1
        ? TextInputAction.newline
        : TextInputAction.next,
    decoration: appInputDecoration(
      context,
      labelText: label,
      hintText: hint,
      borderRadius: 14,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final category = _category;
    final error = _error;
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
                    onTap: () => setState(() => _found = found),
                  ),
                ),
              ),
          ],
        ),
        const Gap(12),
        SizedBox(
          width: double.infinity,
          child: AppActionButton(
            label: category ?? 'Category',
            icon: category == null
                ? Icons.category_outlined
                : lostFoundIcon(category),
            borderRadius: 14,
            onPressed: _pickCategory,
          ),
        ),
        const Gap(12),
        _field(_title, 'Title', hint: category),
        const Gap(12),
        Row(
          children: [
            Expanded(
              child: AppActionButton(
                label: _dayLabel(_when),
                icon: Icons.event_rounded,
                borderRadius: 14,
                onPressed: _pickDate,
              ),
            ),
            const Gap(8),
            Expanded(
              child: AppActionButton(
                label: AppTime.formatDateTime(_when),
                icon: Icons.schedule_rounded,
                borderRadius: 14,
                onPressed: _pickTime,
              ),
            ),
          ],
        ),
        const Gap(12),
        _field(_place, 'Place'),
        if (_found) ...[const Gap(12), _field(_nowAt, 'Now At')],
        const Gap(12),
        _field(
          _details,
          'Details',
          hint: _found && category == 'ID Card'
              ? 'Name and student ID on the card'
              : null,
          maxLines: 5,
          maxLength: 500,
        ),
        if (_photos.isNotEmpty)
          AttachedPhotos(
            images: _photos,
            padding: const EdgeInsets.only(top: 12),
            onRemove: (i) => setState(() => _photos.removeAt(i)),
          ),
        if (_photos.length < _maxPhotos) ...[
          const Gap(12),
          Row(
            children: [
              Expanded(
                child: AppActionButton(
                  label: 'Camera',
                  icon: Icons.photo_camera_outlined,
                  borderRadius: 14,
                  onPressed: () => _addPhotos(ImageSource.camera),
                ),
              ),
              const Gap(8),
              Expanded(
                child: AppActionButton(
                  label: 'Gallery',
                  icon: Icons.photo_library_outlined,
                  borderRadius: 14,
                  onPressed: () => _addPhotos(ImageSource.gallery),
                ),
              ),
            ],
          ),
        ],
        if (_found) ...[
          const Gap(12),
          AppActionCard(
            title: 'Hide Details',
            subtitle: 'The owner proves it in chat',
            leadingIcon: Icons.lock_outline_rounded,
            trailing: PickTick(selected: _private),
            onTap: () => setState(() => _private = !_private),
          ),
        ],
        const Gap(16),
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
