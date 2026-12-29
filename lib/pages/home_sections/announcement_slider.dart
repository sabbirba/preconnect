import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/notification.dart';
import 'package:preconnect/pages/notifications.dart';
import 'package:preconnect/pages/notifications_sections/list_widgets.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/refresh_bus.dart';

class AnnouncementSlider extends StatefulWidget {
  const AnnouncementSlider({super.key});

  static const int count = 10;

  @override
  State<AnnouncementSlider> createState() => _AnnouncementSliderState();
}

class _AnnouncementSliderState extends State<AnnouncementSlider>
    with RefreshBusState<AnnouncementSlider> {
  static const _start = ValueKey(0);

  late List<NotificationListItem> _items = _latest(
    NotificationsPage.cachedData(),
  );

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    bindRefreshBus(_onRefreshSignal);
  }

  void _onRefreshSignal() {
    if (isRefreshingFrom('notifications')) {
      unawaited(_load());
    } else if (isRefreshingFromAny(const [
      'push_notification',
      'global_sync',
    ])) {
      unawaited(_load(forceRefresh: true));
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    final data = await NotificationsPage.latestData(forceRefresh: forceRefresh);
    if (mounted) setState(() => _items = _latest(data));
  }

  static List<NotificationListItem> _latest(NotificationsViewData? data) => [
    ...?data?.items
        .where((item) => item.module != NotificationService.newsSource)
        .take(AnnouncementSlider.count),
  ];

  Widget _card(BuildContext context, NotificationListItem item) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => NotificationsPage.openItem(context, item),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Center(
          child: Text(
            item.title,
            maxLines: 1,
            style: TextStyle(
              color: AppPalette.textPrimary(context),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final count = _items.length;
    if (count == 0) return const SizedBox.shrink();
    final loops = count > 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 24 + MediaQuery.textScalerOf(context).scale(20),
        child: CustomScrollView(
          scrollDirection: Axis.horizontal,
          center: _start,
          slivers: [
            SliverList.builder(
              itemCount: loops ? null : 0,
              itemBuilder: (context, index) =>
                  _card(context, _items[(-index - 1) % count]),
            ),
            SliverList.builder(
              key: _start,
              itemCount: loops ? null : 1,
              itemBuilder: (context, index) =>
                  _card(context, _items[index % count]),
            ),
          ],
        ),
      ),
    );
  }
}
