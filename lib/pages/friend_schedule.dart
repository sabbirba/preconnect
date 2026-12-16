import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:preconnect/tools/app_paths.dart';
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
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/cached_image.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/ramadan.dart';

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
    if (reason == 'auth' || reason == 'cache_cleared') {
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
      if (value == null || value.trim().isEmpty) {
        if (!mounted) return;
        showAppBanner('No QR code found in image');
        return;
      }
      try {
        final added = await _store.importPayload(value.trim());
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
        showAppBanner('Invalid friend schedule code');
      } catch (_) {
        showAppBanner('Could not save friend schedule');
      }
    } finally {
      if (mounted) {
        setState(() => _isPicking = false);
      }
    }
  }

  Future<void> _showScheduleToolSheet({
    required String title,
    required Widget Function(BuildContext sheetContext) builder,
  }) {
    return showAppCustomBottomSheet<void>(
      context: context,
      backgroundColor: AppPalette.card(context),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      draggable: false,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          bottom: !AppGlass.enabled,
          minimum: EdgeInsets.only(
            bottom: AppGlass.enabled
                ? AppGlass.sheetBottom(sheetContext) - 6
                : 0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
                child: AppSheetHeader(title: title),
              ),
              builder(sheetContext),
            ],
          ),
        );
      },
    );
  }

  Future<void> _exportAllFriendSchedules() async {
    try {
      final snapshot = await _store.loadSnapshot();
      if (snapshot.encodedSchedules.isEmpty) {
        if (!mounted) return;
        showAppBanner('No friend schedule to export');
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

      if (kIsWeb) {
        await shareTextOrFile(
          text: base64Str,
          subject: 'Friends Export Code',
          fileName: 'friends_export.txt',
        );
        if (!mounted) return;
        showAppBanner('Export complete');
        return;
      }

      final tempDir = await AppPaths.temporaryDirectory();
      final file = File('${tempDir.path}/friends_export.txt');
      await file.writeAsString(base64Str, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'PreConnect Friends Schedule Export Code',
          subject: 'Friends Export Code',
        ),
      );
    } catch (_) {
      showAppBanner('Failed to export friends');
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
      message: 'This will remove $displayName\'s schedule.',
      confirmLabel: 'Remove',
      confirmColor: AppPalette.danger,
      onConfirm: () async {
        try {
          await _store.removeByEncoded(item.encoded);
        } catch (_) {
          if (mounted) {
            showAppBanner('Could not remove friend schedule');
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
      showAppBanner('Could not update favorite');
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
                    ? 'Enter nickname'
                    : item.friend.name,
                borderRadius: 14,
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
                  child: AppActionButton(
                    onPressed: () =>
                        Navigator.pop(sheetContext, controller.text.trim()),
                    label: 'Save',
                    outlined: false,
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
      showAppBanner('Could not update nickname');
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
      icon: Icons.people_outline,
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
                          showAppBanner(
                            'Please log in to share your schedule.',
                          );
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
          const Gap(22),
          AppSectionHeader(
            title: 'Friends',
            trailing: '$totalFriends $scheduleWord',
          ),
          const Gap(12),
          if (decodedSchedules.isNotEmpty) ...[
            AppSearchField(
              controller: _searchController,
              query: _searchQuery,
              borderRadius: 14,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              keySuffix: 'friend-schedule',
            ),
            const Gap(12),
          ],
          if (_filteredSchedules.isEmpty && decodedSchedules.isEmpty)
            const AppEmptyState(
              icon: Icons.people_outline_rounded,
              title: 'No friend schedules yet.',
              message: 'Scan a friend\'s QR code to add one.',
            )
          else if (_filteredSchedules.isEmpty && _searchQuery.isNotEmpty)
            AppCard(
              child: Center(
                child: Text(
                  'No friends match "$_searchQuery"',
                  style: TextStyle(color: AppPalette.textSecondary(context)),
                ),
              ),
            )
          else
            ..._filteredSchedules.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppSwipeDelete(
                  key: ValueKey('friend-${item.encoded.hashCode}'),
                  onDelete: () => _deleteFriendSchedule(item),
                  child: AppHoldMenu(
                    items: (_) => [
                      AppMenuItem(
                        label: item.isFavorite ? 'Remove Favorite' : 'Favorite',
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
                      showActions: false,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => FriendDetailPage(
                              friend: item.friend,
                              displayName: item.displayName,
                              isFavorite: item.isFavorite,
                              isRamadan: _isRamadan,
                              onToggleFavorite: () async =>
                                  _toggleFavorite(item),
                              onEditNickname: () async => _editNickname(item),
                              onDelete: () async => _deleteFriendSchedule(item),
                            ),
                          ),
                        );
                      },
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
