import 'dart:async';
import 'dart:math' as math;
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/api/repository_cache.dart';
import 'package:preconnect/tools/app_storage.dart';

import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/notification.dart';
import 'package:preconnect/pages/notifications_sections/detail_panels.dart';
import 'package:preconnect/pages/notifications_sections/list_widgets.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/drafts.dart';

enum _Tab {
  all('All'),
  announcements('Announcements'),
  connect('Connect'),
  news('News');

  const _Tab(this.label);

  final String label;

  bool includes(NotificationListItem item) => switch (this) {
    all => true,
    announcements => item.module == NotificationService.announcementSource,
    connect => item.connectItem != null,
    news => item.module == NotificationService.newsSource,
  };
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  static Future<NotificationsViewData> preloadData({
    bool forceRefresh = false,
  }) => _NotificationsPageState.preloadData(forceRefresh: forceRefresh);

  static NotificationsViewData? cachedData() =>
      _NotificationsPageState.cache.value ??
      _NotificationsPageState._loadCachedDataSync();

  static Future<NotificationsViewData> latestData({
    bool forceRefresh = false,
  }) async => _NotificationsPageState.cache.value =
      await _NotificationsPageState._loadDataStatic(forceRefresh: forceRefresh);

  static Future<void> openItem(
    BuildContext context,
    NotificationListItem item,
  ) async {
    final connect = item.connectItem;
    await showAppBottomSheet<void>(
      context,
      title: item.title.trim().isEmpty ? 'Notification' : item.title.trim(),
      initialChildSize: 0.80,
      builder: (context, textPrimary, textSecondary) => connect == null
          ? FeedDetailPanel(item: item)
          : ConnectNotificationDetailPanel(notificationId: connect.id),
    );
    await (connect == null
        ? NotificationService().markFeedSeen(item.id)
        : NotificationService().markConnectSeen(connect.id));
    RefreshBus.instance.notify(reason: 'notifications');
  }

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage>
    with RefreshBusState<NotificationsPage> {
  static final PreloadCache<NotificationsViewData> cache =
      PreloadCache<NotificationsViewData>();

  late final ScrollController _scrollController = ScrollController();
  late Future<NotificationsViewData> _future;
  NotificationsViewData? _lastData;
  int _visibleItemCount = kShowMoreStep;
  _Tab _tab =
      Drafts.instance.choice('notifications.tab', _Tab.values) ?? _Tab.all;

  static NotificationsViewData? _loadCachedDataSync() {
    try {
      final repo = RepositoryCache.instance;
      final connect = repo.readJsonSync(
        NotificationService.recentFeedKey,
        (decoded) => decoded is Map
            ? NotificationsFeed.fromJson(decoded.cast<String, dynamic>())
            : null,
      );
      final feed =
          repo.readJsonSync(
            NotificationService.feedCacheKey,
            (decoded) => decoded is Map && decoded['items'] is List
                ? (decoded['items'] as List)
                      .whereType<Map>()
                      .map(
                        (item) =>
                            FeedItem.fromJson(item.cast<String, dynamic>()),
                      )
                      .toList()
                : null,
          ) ??
          <FeedItem>[];
      final seenFeedIds =
          repo.readJsonSync(
            NotificationService.seenIdsCacheKey,
            (decoded) => decoded is Map && decoded['ids'] is List
                ? (decoded['ids'] as List)
                      .map((v) => '$v'.trim())
                      .where((v) => v.isNotEmpty)
                      .toSet()
                : null,
          ) ??
          <String>{};

      if (connect == null && feed.isEmpty && seenFeedIds.isEmpty) {
        return null;
      }

      return NotificationsViewData(
        connect: connect,
        feed: feed,
        seenFeedIds: seenFeedIds,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    final localCached = NotificationsPage.cachedData();
    if (localCached != null) {
      cache.value = localCached;
      _lastData = localCached;
      _future = Future<NotificationsViewData>.value(localCached);
    } else {
      _future = _startWithCache();
    }
    unawaited(_warmAndBind());
    bindRefreshBus(_onRefreshSignal);
  }

  @override
  void dispose() {
    unbindRefreshBus(_onRefreshSignal);
    _scrollController.dispose();
    super.dispose();
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    if (isRefreshingFrom('push_notification') ||
        isRefreshingFrom('notices') ||
        isRefreshingFrom('global_sync') ||
        isRefreshingFrom('refresh') ||
        isRefreshingFrom('cache_cleared')) {
      unawaited(_refresh(keepPaging: true));
    } else if (isRefreshingFrom('notifications')) {
      unawaited(_showLatest());
    }
  }

  Future<void> _showLatest() async {
    final data = await NotificationsPage.latestData();
    if (mounted) setState(() => _lastData = data);
  }

  Future<NotificationsViewData> _startWithCache() async {
    final data = await preloadData();
    _lastData = data;
    return data;
  }

  static Future<NotificationsViewData> preloadData({
    bool forceRefresh = false,
  }) async {
    return cache.load(
      forceRefresh: forceRefresh,
      fetch: () => _loadDataStatic(forceRefresh: forceRefresh),
    );
  }

  static Future<NotificationsViewData> _loadDataStatic({
    bool forceRefresh = false,
  }) async {
    final connectFuture =
        (forceRefresh
                ? NotificationService().refreshRecentNotifications()
                : NotificationService().getRecentNotifications())
            .catchError((e) {
              return null;
            });
    final feedFuture = NotificationService().getFeedItems().catchError((e) {
      return const <FeedItem>[];
    });
    final seenFeedIdsFuture = NotificationService().getSeenFeedIds().catchError(
      (e) {
        return <String>{};
      },
    );
    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      connectFuture,
      feedFuture,
      seenFeedIdsFuture,
    ]);
    final connect = results[0] as NotificationsFeed?;
    final feed = results[1] as List<FeedItem>;
    final seenFeedIds = results[2] as Set<String>;
    final unreadFeed = feed
        .where((item) => !seenFeedIds.contains(item.id))
        .length;
    final totalUnread = (connect?.newCount ?? 0) + unreadFeed;
    unawaited(
      AppStorage.instance.setInt(
        NotificationService.unreadCountKey,
        totalUnread,
      ),
    );
    return NotificationsViewData(
      connect: connect,
      feed: feed,
      seenFeedIds: seenFeedIds,
    );
  }

  Future<void> _warmAndBind() async {
    if (_lastData != null) return;
    final data = await preloadData();
    if (!mounted) return;
    setState(() {
      _lastData = data;
      _future = Future<NotificationsViewData>.value(data);
    });
  }

  Future<void> _refresh({bool keepPaging = false}) async {
    final next = NotificationsPage.latestData(forceRefresh: true);
    setState(() {
      _future = next;
      if (!keepPaging) _visibleItemCount = kShowMoreStep;
    });
    final refreshed = await next;
    if (!mounted) return;
    setState(() => _lastData = refreshed);
    RefreshBus.instance.notify(reason: 'notifications');
  }

  Future<void> _markAllSeen() async {
    final currentData = _lastData ?? await _future;
    if (!mounted) return;

    final feedIds = currentData.feed.map((item) => item.id).toSet();
    final (updated, _) = await (
      NotificationService().markAllSeen(),
      NotificationService().markAllFeedSeen(feedIds),
    ).all;

    final optimisticData = NotificationsViewData(
      connect: updated ?? currentData.connect,
      feed: currentData.feed,
      seenFeedIds: {...currentData.seenFeedIds, ...feedIds},
    );

    cache.value = optimisticData;
    if (!mounted) return;
    setState(() => _lastData = optimisticData);

    RefreshBus.instance.notify(reason: 'notifications');
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: 'Notifications',
      underHeader: true,
      subtitle: 'Recent Alerts',
      actions: [
        HeaderActionButton(
          icon: Icons.done_all_rounded,
          tooltip: 'Mark All as Read',
          onTap: (_lastData?.items ?? const []).any((item) => !item.seen)
              ? _markAllSeen
              : null,
        ),
      ],
      body: FutureBuilder<NotificationsViewData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError && _lastData == null) {
            return buildRefreshErrorState(
              onRefresh: _refresh,
              topSpacing: 180,
              error: snapshot.error,
            );
          }

          final data = _lastData ?? snapshot.data;
          if (snapshot.connectionState == ConnectionState.waiting &&
              data == null) {
            return buildRefreshLoadingState(
              onRefresh: _refresh,
              topSpacing: 180,
            );
          }
          final items = data?.items ?? const <NotificationListItem>[];
          if (items.isEmpty) {
            return buildRefreshEmptyState(
              onRefresh: _refresh,
              topSpacing: 180,
              message: 'No recent notifications found.',
            );
          }

          final tabItems = items.where(_tab.includes).toList(growable: false);
          final visibleCount = math.min(_visibleItemCount, tabItems.length);
          final visibleItems = tabItems.take(visibleCount);
          final groupedItems = _groupItemsByDate(visibleItems);
          final showBackToTop = _visibleItemCount > kShowMoreStep;

          return AppRefreshScroll(
            controller: _scrollController,
            onRefresh: _refresh,
            padding: kCardListPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSegments(
                  options: [for (final tab in _Tab.values) (tab, tab.label)],
                  selected: _tab,
                  onSelected: (tab) => setState(() {
                    _tab = tab;
                    Drafts.instance.write('notifications.tab', tab.name);
                    _visibleItemCount = kShowMoreStep;
                  }),
                ),
                const Gap(16),
                if (tabItems.isEmpty)
                  const AppEmptyState(
                    icon: Icons.notifications_none_rounded,
                    message: 'No recent notifications found.',
                  ),
                ...groupedItems.entries.map(
                  (entry) => NotificationDaySection(
                    label: formatRelativeDayLabel(
                      entry.key.$1,
                      includeYesterday: true,
                      unknownLabel: 'Unknown',
                    ),
                    dateLabel: _dateLabel(entry.key.$1),
                    category: entry.key.$2,
                    children: entry.value
                        .map(
                          (item) => NotificationCardItem(
                            item: item,
                            onTap: () =>
                                NotificationsPage.openItem(context, item),
                          ),
                        )
                        .toList(growable: false),
                  ),
                ),
                buildStepButtons(
                  shown: visibleCount,
                  total: tabItems.length,
                  initial: kShowMoreStep,
                  onChanged: (count) =>
                      setState(() => _visibleItemCount = count),
                ),
                if (showBackToTop)
                  buildScrollToTopButton(controller: _scrollController),
              ],
            ),
          );
        },
      ),
    );
  }

  Map<(DateTime, String), List<NotificationListItem>> _groupItemsByDate(
    Iterable<NotificationListItem> items,
  ) {
    final grouped = <(DateTime, String), List<NotificationListItem>>{};
    for (final item in items) {
      final local = item.createdOn?.toLocal();
      final key = local == null
          ? DateTime(1970)
          : DateTime(local.year, local.month, local.day);
      grouped
          .putIfAbsent((
            key,
            item.module.trim(),
          ), () => <NotificationListItem>[])
          .add(item);
    }
    return grouped;
  }

  String _dateLabel(DateTime date) {
    if (date.year == 1970) return '';
    return formatLongDate(date);
  }
}
