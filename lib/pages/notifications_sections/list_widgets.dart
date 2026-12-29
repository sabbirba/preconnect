import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/notification.dart';
import 'package:preconnect/pages/ui_kit.dart';

class NotificationsViewData {
  NotificationsViewData({
    required this.connect,
    required this.feed,
    required this.seenFeedIds,
  });

  final NotificationsFeed? connect;
  final List<FeedItem> feed;
  final Set<String> seenFeedIds;

  late final List<NotificationListItem> items =
      [
        ...?connect?.items.map(NotificationListItem.connect),
        for (final item in feed)
          NotificationListItem.feed(item, seen: seenFeedIds.contains(item.id)),
      ]..sort((a, b) {
        final aDate = a.createdOn;
        final bDate = b.createdOn;
        if (aDate == null && bDate == null) return a.title.compareTo(b.title);
        if (aDate == null) return 1;
        if (bDate == null) return -1;
        final dateCmp = bDate.compareTo(aDate);
        if (dateCmp != 0) return dateCmp;
        return a.title.compareTo(b.title);
      });
}

class NotificationListItem {
  const NotificationListItem({
    required this.id,
    required this.title,
    required this.module,
    required this.createdOn,
    required this.details,
    required this.url,
    required this.imageUrls,
    required this.seen,
    this.connectItem,
  });

  NotificationListItem.connect(RecentConnectNotification item)
    : this(
        id: 'connect_${item.id}',
        title: item.title,
        module: notificationModuleLabel(item.module),
        createdOn: item.createdOn,
        connectItem: item,
        details: '',
        url: item.link,
        imageUrls: const <String>[],
        seen: item.seen,
      );

  NotificationListItem.feed(FeedItem item, {required bool seen})
    : this(
        id: item.id,
        title: item.title,
        module: item.source,
        createdOn: item.publishedAt,
        details: item.message,
        url: item.url,
        imageUrls: item.imageUrls,
        seen: seen,
      );

  final String id;
  final String title;
  final String module;
  final DateTime? createdOn;
  final String details;
  final String? url;
  final List<String> imageUrls;
  final bool seen;
  final RecentConnectNotification? connectItem;
}

class NotificationCardItem extends StatelessWidget {
  const NotificationCardItem({
    super.key,
    required this.item,
    required this.onTap,
  });

  final NotificationListItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AppCard(
          child: Row(
            children: [
              if (!item.seen) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: AppPalette.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                const Gap(8),
              ],
              Expanded(
                child: Text(
                  item.title.isEmpty ? 'Untitled Notification' : item.title,
                  style: TextStyle(
                    color: AppPalette.textPrimary(context),
                    fontSize: 15,
                    fontWeight: item.seen ? FontWeight.w700 : FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NotificationDaySection extends StatelessWidget {
  const NotificationDaySection({
    super.key,
    required this.label,
    required this.dateLabel,
    required this.children,
    this.category = '',
  });

  final String label;
  final String dateLabel;
  final String category;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppSectionHeader(
              title: label,
              trailing: [
                category,
                dateLabel,
              ].where((part) => part.isNotEmpty).join(' • '),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

String notificationModuleLabel(String raw) {
  final cleaned = raw.trim().toLowerCase();
  switch (cleaned) {
    case 'fin':
      return 'Finance';
    case 'adv':
      return 'Advising';
    case 'reg':
      return 'Registration';
    case 'exc':
      return 'Exam & Course';
    default:
      return cleaned.isEmpty ? 'General' : cleaned.toUpperCase();
  }
}
