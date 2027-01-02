import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/auth.dart';
import 'package:preconnect/api/friend_store.dart';
import 'package:preconnect/model/friend_schedule.dart';
import 'package:archive/archive.dart';
import 'package:preconnect/pages/friend_sections/schedule_list.dart';
import 'package:preconnect/pages/friend_sections/friend_detail.dart';
import 'package:preconnect/pages/scan_schedule.dart';
import 'package:preconnect/pages/share_schedule.dart';
import 'package:preconnect/pages/shared_widgets/code_share.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/cached_image.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/ramadan.dart';
import 'package:preconnect/tools/drafts.dart';
import 'package:preconnect/tools/last_screen.dart';

class FriendSchedulePage extends StatefulWidget {
  const FriendSchedulePage({super.key});

  @override
  State<FriendSchedulePage> createState() => _FriendSchedulePageState();
}

class _FriendSchedulePageState extends State<FriendSchedulePage>
    with RefreshBusState {
  List<FriendScheduleItem> decodedSchedules = [];
  Map<String, FriendMetadata> _metadata = {};
  final FriendScheduleStore _store = FriendScheduleStore();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _nicknameController = TextEditingController();
  bool _isPicking = false;
  String _searchQuery = '';
  bool _isRamadan = false;
  bool _isLoadingSchedules = false;
  Completer<void>? _loadCompleter;

  @override
  void initState() {
    super.initState();
    _loadSchedules();
    bindRefreshBus(_onRefreshSignal);
    _searchController.addListener(() {
      final next = _searchController.text.toLowerCase();
      if (next == _searchQuery) return;
      setState(() {
        _searchQuery = next;
      });
    });
    Drafts.instance.bind(_searchController, 'friends.search');
  }

  @override
  void dispose() {
    unbindRefreshBus(_onRefreshSignal);
    _searchController.dispose();
    _nicknameController.dispose();
    super.dispose();
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    final reason = refreshBusReason;
    if (reason == 'auth' || reason == 'cache_cleared' || reason == 'datasets') {
      unawaited(_loadSchedules());
    }
  }

  void _sortSchedules(List<FriendScheduleItem> items) {
    items.sort((a, b) {
      if (a.isFavorite && !b.isFavorite) return -1;
      if (!a.isFavorite && b.isFavorite) return 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
  }

  void _openFriend(FriendScheduleItem item) => LastScreen.open<void>(
    context,
    'friend:${item.friend.id}',
    FriendDetailPage(
      friend: item.friend,
      displayName: item.displayName,
      isFavorite: item.isFavorite,
      isRamadan: _isRamadan,
      onToggleFavorite: () async => _toggleFavorite(item),
      onEditNickname: () async => _editNickname(item),
      onDelete: () async => _deleteFriendSchedule(item),
    ),
  );

  Future<void> _loadSchedules() async {
    while (_isLoadingSchedules) {
      await _loadCompleter?.future;
    }
    _isLoadingSchedules = true;
    final completer = Completer<void>();
    _loadCompleter = completer;
    try {
      final snapshot = await _store.loadSnapshot();
      final encodedList = snapshot.encodedSchedules;
      _metadata = snapshot.metadata;

      final allSchedules = <FriendScheduleItem>[];
      for (final base64Json in encodedList) {
        final friendSchedule = FriendScheduleStore.parseSchedulePayload(
          base64Json,
        );
        if (friendSchedule != null && friendSchedule.id.isNotEmpty) {
          allSchedules.add(
            FriendScheduleItem(
              encoded: base64Json,
              friend: friendSchedule,
              metadata: _metadata[friendSchedule.id],
            ),
          );
        }
      }
      _sortSchedules(allSchedules);

      if (!mounted) return;
      setState(() => decodedSchedules = allSchedules);
      LastScreen.reopen(context, 'friend', (id) {
        final item = allSchedules
            .where((item) => item.friend.id == id)
            .firstOrNull;
        if (item != null) _openFriend(item);
      });
      _precacheAvatars(allSchedules);

      unawaited(
        RamadanTiming.isRamadan()
            .then((value) {
              if (mounted && value != _isRamadan) {
                setState(() => _isRamadan = value);
              }
            })
            .catchError((Object _) {}),
      );
    } catch (error) {
      if (mounted && decodedSchedules.isEmpty) {
        showAppBanner('Could not load friends. Pull to refresh.');
      }
    } finally {
      _isLoadingSchedules = false;
      if (!completer.isCompleted) completer.complete();
      if (identical(_loadCompleter, completer)) _loadCompleter = null;
    }
  }

  void _precacheAvatars(List<FriendScheduleItem> items) {
    if (!mounted) return;
    for (final item in items) {
      final url = item.friend.photoUrl;
      if (url != null && url.startsWith('http')) {
        CachedImage.precache(context, url);
      }
    }
  }

  Future<void> _handleRefresh() async {
    await _loadSchedules();
  }

  Future<void> _scanFromGallery() async {
    if (_isPicking) return;
    setState(() => _isPicking = true);
    try {
      final value = await pickQrFromSystemImage();
      if (value == null || !mounted) return;
      if (value.isEmpty) {
        showAppBanner('No QR code found in the image.');
        return;
      }
      try {
        final added = await _store.importPayload(value);
        unawaited(_loadSchedules());
        if (!mounted) return;
        await _showScheduleToolSheet(
          title: 'Scan Schedule',
          builder: (sheetContext) => FriendsAddedView(
            added: added,
            onDone: () => Navigator.of(sheetContext).pop(),
          ),
        );
      } on FormatException {
        showAppBanner('This schedule code is not valid.');
      } catch (_) {
        showAppBanner('Could not save the schedule.');
      }
    } finally {
      if (mounted) {
        setState(() => _isPicking = false);
      }
    }
  }

  Future<void> _showScheduleToolSheet({
    required String title,
    required WidgetBuilder builder,
  }) => showAppBottomSheet<void>(
    context,
    title: title,
    draggable: false,
    fitContent: true,
    builder: (sheetContext, _, _) => builder(sheetContext),
  );

  Future<void> _exportAllFriendSchedules() async {
    try {
      final snapshot = await _store.loadSnapshot();
      if (snapshot.encodedSchedules.isEmpty) {
        if (!mounted) return;
        showAppBanner('No friend schedules to export.');
        return;
      }
      final exportJson = {
        "type": "friend_schedules_export",
        "version": 1,
        "schedules": snapshot.encodedSchedules,
      };
      final jsonStr = jsonEncode(exportJson);
      final utf8Bytes = utf8.encode(jsonStr);
      final gzipBytes = GZipEncoder().encode(utf8Bytes);
      final base64Str = base64.encode(gzipBytes);

      if (!mounted) return;
      await shareCodeFile(
        context,
        code: base64Str,
        fileName: 'friends_export.txt',
        subject: 'Friends Export Code',
        text: 'PreConnect Friends Schedule Export Code',
      );
      if (kIsWeb) showAppBanner('Friends exported.');
    } catch (_) {
      showAppBanner('Could not export friends.');
    }
  }

  Future<bool> _deleteFriendSchedule(FriendScheduleItem item) async {
    final displayName = item.friend.name.trim().isEmpty
        ? 'this friend'
        : item.friend.name;
    final shouldDelete = await showAppConfirmationWithActionDialog(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Remove Friend Schedule?',
      message: 'This removes $displayName\'s schedule.',
      confirmLabel: 'Remove',
      confirmColor: AppPalette.danger,
      onConfirm: () async {
        try {
          await _store.removeByEncoded(item.encoded);
        } catch (_) {
          if (mounted) {
            showAppBanner('Could not remove the schedule.');
          }
          rethrow;
        }
      },
    );

    if (shouldDelete != true) return false;

    setState(() {
      decodedSchedules.removeWhere((e) => e.encoded == item.encoded);
    });
    return true;
  }

  void _applyMetadataToDecodedSchedules() {
    decodedSchedules = decodedSchedules.map((item) {
      return FriendScheduleItem(
        encoded: item.encoded,
        friend: item.friend,
        metadata: _metadata[item.friend.id],
      );
    }).toList();
    _sortSchedules(decodedSchedules);
  }

  Future<void> _toggleFavorite(FriendScheduleItem item) async {
    final friendId = item.friend.id;
    final currentMetadata = _metadata[friendId];
    final newMetadata = (currentMetadata ?? FriendMetadata(friendId: friendId))
        .copyWith(isFavorite: !(currentMetadata?.isFavorite ?? false));

    final nextMetadata = Map<String, FriendMetadata>.from(_metadata)
      ..[friendId] = newMetadata;
    try {
      await _store.saveAllMetadata(nextMetadata);
      if (!mounted) return;
      setState(() {
        _metadata = nextMetadata;
        _applyMetadataToDecodedSchedules();
      });
    } catch (_) {
      showAppBanner('Could not update the favorite.');
    }
  }

  Future<String?> _editNickname(FriendScheduleItem item) async {
    final controller = _nicknameController
      ..text = item.metadata?.nickname ?? '';

    final result = await showAppBottomSheet<String>(
      context,
      title: 'Edit Nickname',
      initialChildSize: 0.40,
      builder: (sheetContext, textPrimary, textSecondary) {
        return SheetListView(
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              style: TextStyle(color: textPrimary),
              decoration: appInputDecoration(
                context,
                hintText: item.friend.name.isEmpty
                    ? 'Nickname'
                    : item.friend.name,
              ),
            ),
            const Gap(16),
            Row(
              children: [
                Expanded(
                  child: AppActionButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    label: 'Cancel',
                    outlined: true,
                  ),
                ),
                const Gap(12),
                Expanded(
                  child: AppActionButton.filled(
                    onPressed: () =>
                        Navigator.pop(sheetContext, controller.text.trim()),
                    label: 'Save',
                  ),
                ),
              ],
            ),
            const Gap(16),
          ],
        );
      },
    );
    if (result == null) return null;

    final friendId = item.friend.id;
    final currentMetadata = _metadata[friendId];
    final newMetadata = (currentMetadata ?? FriendMetadata(friendId: friendId))
        .copyWith(nickname: result.isEmpty ? null : result);

    final nextMetadata = Map<String, FriendMetadata>.from(_metadata)
      ..[friendId] = newMetadata;
    try {
      await _store.saveAllMetadata(nextMetadata);
      if (!mounted) return null;
      setState(() {
        _metadata = nextMetadata;
        _applyMetadataToDecodedSchedules();
      });
    } catch (_) {
      if (!mounted) return null;
      showAppBanner('Could not update the nickname.');
      return null;
    }
    return newMetadata.nickname?.trim().isNotEmpty == true
        ? newMetadata.nickname!
        : item.friend.name;
  }

  List<FriendScheduleItem> get _filteredSchedules {
    if (_searchQuery.isEmpty) return decodedSchedules;

    return decodedSchedules.where((item) {
      final displayName = item.displayName.toLowerCase();
      final friendId = item.friend.id.toLowerCase();
      return displayName.contains(_searchQuery) ||
          friendId.contains(_searchQuery);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final totalFriends = decodedSchedules.length;
    final scheduleWord = totalFriends == 1 ? 'Schedule' : 'Schedules';
    return AppPageScaffold(
      title: 'Friends',
      subtitle: 'Schedules',
      actions: [
        if (totalFriends > 0)
          IconButton(
            onPressed: _exportAllFriendSchedules,
            icon: const AppIcon(Icons.ios_share_rounded),
            tooltip: 'Export Friend Codes',
          )
        else
          AppRefreshButton(onPressed: _handleRefresh, isLoading: false),
      ],
      body: AppRefreshList(
        padding: kCardListPadding,
        onRefresh: _handleRefresh,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final layout = quickAccessGridLayout(
                constraints.maxWidth,
                targetColumns: 3,
              );
              return Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  runAlignment: WrapAlignment.center,
                  spacing: layout.spacing,
                  runSpacing: layout.spacing,
                  children: [
                    QuickAccessCard(
                      width: layout.itemWidth,
                      icon: Icons.qr_code_scanner,
                      title: 'Scan',
                      subtitle: 'Schedule',
                      color: AppPalette.primary,
                      onTap: () async {
                        if (!mounted) return;
                        await _showScheduleToolSheet(
                          title: 'Scan Schedule',
                          builder: (sheetContext) => ScanSchedulePage(
                            onCompleted: () => Navigator.of(sheetContext).pop(),
                            onSaved: () => unawaited(_loadSchedules()),
                          ),
                        );
                      },
                    ),
                    QuickAccessCard(
                      width: layout.itemWidth,
                      icon: Icons.photo_library_outlined,
                      title: 'Gallery',
                      subtitle: 'Scan QR',
                      color: AppPalette.primary,
                      onTap: _scanFromGallery,
                    ),
                    QuickAccessCard(
                      width: layout.itemWidth,
                      icon: Icons.qr_code_2,
                      title: 'Share',
                      subtitle: 'Schedule',
                      color: AppPalette.primary,
                      onTap: () async {
                        final isLoggedIn = await AuthService().isLoggedIn();
                        if (!context.mounted) return;
                        if (!isLoggedIn) {
                          showAppBanner('Sign in to share your schedule.');
                          return;
                        }
                        if (!context.mounted) return;
                        await _showScheduleToolSheet(
                          title: 'Share Schedule',
                          builder: (_) => const ShareSchedulePage(),
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          ),
          const Gap(16),
          AppSectionHeader(
            title: 'Friends',
            trailing: '$totalFriends $scheduleWord',
          ),
          const Gap(12),
          if (decodedSchedules.isNotEmpty) ...[
            AppSearchField(controller: _searchController, query: _searchQuery),
            const Gap(12),
          ],
          if (_filteredSchedules.isEmpty && decodedSchedules.isEmpty)
            const AppEmptyState(
              icon: Icons.people_outline_rounded,
              title: 'No Friend Schedules Yet',
              message: 'Scan a friend\'s QR code to add one.',
            )
          else if (_filteredSchedules.isEmpty && _searchQuery.isNotEmpty)
            AppCard(
              child: Center(
                child: Text(
                  'No friends match your search.',
                  style: TextStyle(color: AppPalette.textSecondary(context)),
                ),
              ),
            )
          else
            ..._filteredSchedules.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AppSwipeDelete(
                  key: ValueKey('friend-${item.encoded.hashCode}'),
                  onDelete: () => _deleteFriendSchedule(item),
                  child: AppHoldMenu(
                    items: (_) => [
                      AppMenuItem(
                        label: item.isFavorite
                            ? 'Remove from Favorites'
                            : 'Add to Favorites',
                        icon: item.isFavorite
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        onSelected: () => _toggleFavorite(item),
                      ),
                      AppMenuItem(
                        label: 'Edit Nickname',
                        icon: Icons.edit_outlined,
                        onSelected: () => _editNickname(item),
                      ),
                      AppMenuItem(
                        label: 'Remove',
                        icon: Icons.delete_outline_rounded,
                        destructive: true,
                        onSelected: () => _deleteFriendSchedule(item),
                      ),
                    ],
                    child: FriendScheduleSection(
                      item: item,
                      isRamadan: _isRamadan,
                      onTap: () => _openFriend(item),
                    ),
                  ),
                ),
              ),
            ),
          if (_filteredSchedules.isNotEmpty) ...[const Gap(12)],
        ],
      ),
    );
  }
}
