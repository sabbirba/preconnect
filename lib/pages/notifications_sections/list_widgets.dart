import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/notification.dart';
import 'package:preconnect/pages/ui_kit.dart';

class NotificationsViewData {
  const NotificationsViewData({
    required this.connect,
    required this.feed,
    required this.seenFeedIds,
  });

  final NotificationsFeed? connect;
  final List<FeedItem> feed;
  final Set<String> seenFeedIds;
}

class NotificationListItem {
  const NotificationListItem({
    required this.id,
    required this.title,
    required this.module,
    required this.createdOn,
    required this.details,
    required this.url,
    required this.imageUrl,
    required this.imageUrls,
    required this.seen,
    this.connectItem,
  });

  final String id;
  final String title;
  final String module;
  final DateTime? createdOn;
  final String details;
  final String? url;
  final String? imageUrl;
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
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AppCard(
          isHighlighted: false,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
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
                            item.title.isEmpty
                                ? 'Untitled notification'
                                : item.title,
                            style: TextStyle(
                              color: AppPalette.textPrimary(context),
                              fontSize: 15,
                              fontWeight: item.seen
                                  ? FontWeight.w700
                                  : FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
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
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.textPrimary(context),
                    ),
                  ),
                ),
                if (dateLabel.isNotEmpty || category.isNotEmpty)
                  Text(
                    [
                      category,
                      dateLabel,
                    ].where((part) => part.isNotEmpty).join('  •  '),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.textPrimary(context),
                    ),
                  ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}
