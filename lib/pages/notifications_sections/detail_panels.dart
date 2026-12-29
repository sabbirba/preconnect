import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/notification.dart';
import 'package:preconnect/pages/notifications_sections/body_blocks.dart';
import 'package:preconnect/pages/notifications_sections/body_parser.dart';
import 'package:preconnect/pages/notifications_sections/body_view.dart';
import 'package:preconnect/pages/notifications_sections/list_widgets.dart';
import 'package:preconnect/pages/ui_kit.dart';

class FeedDetailPanel extends StatelessWidget {
  const FeedDetailPanel({super.key, required this.item});

  final NotificationListItem item;

  @override
  Widget build(BuildContext context) {
    final url = (item.url ?? '').trim();
    return _DetailList(
      title: item.title,
      details: item.details,
      imageUrls: item.imageUrls,
      footer: url.isEmpty
          ? null
          : AppActionButton(
              onPressed: () => openExternalUrl(url),
              icon: Icons.open_in_new,
              label: 'Open Source',
            ),
    );
  }
}

class ConnectNotificationDetailPanel extends StatefulWidget {
  const ConnectNotificationDetailPanel({
    super.key,
    required this.notificationId,
  });

  final int notificationId;

  @override
  State<ConnectNotificationDetailPanel> createState() =>
      _ConnectNotificationDetailPanelState();
}

class _ConnectNotificationDetailPanelState
    extends State<ConnectNotificationDetailPanel> {
  late final Future<ConnectNotificationDetail> _future = NotificationService()
      .fetchNotificationDetail(widget.notificationId);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ConnectNotificationDetail>(
      future: _future,
      builder: (context, snapshot) {
        final detail = snapshot.data;
        if (detail != null) {
          return _DetailList(
            title: detail.title,
            details: detail.details,
            keepLines: true,
          );
        }
        return ListView(
          controller: bottomSheetScrollController(context),
          physics: const ClampingScrollPhysics(),
          children: [
            snapshot.hasError
                ? const AppEmptyState(
                    message: 'Could not load notification details.',
                  )
                : const AppLoading(),
          ],
        );
      },
    );
  }
}

class _DetailList extends StatefulWidget {
  const _DetailList({
    required this.title,
    required this.details,
    this.imageUrls = const <String>[],
    this.keepLines = false,
    this.footer,
  });

  final String title;
  final String details;
  final List<String> imageUrls;
  final bool keepLines;
  final Widget? footer;

  @override
  State<_DetailList> createState() => _DetailListState();
}

class _DetailListState extends State<_DetailList> {
  late final _blocks = [
    if (widget.imageUrls.length == 1) ImageBlock(widget.imageUrls.single),
    ...parseNotificationBody(
      widget.details,
      title: widget.title,
      keepLines: widget.keepLines,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: bottomSheetScrollController(context),
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 16),
      children: [
        if (widget.imageUrls.length > 1)
          ImageCarousel(
            imageUrls: widget.imageUrls,
            margin: const EdgeInsets.only(bottom: 16),
          ),
        if (_blocks.isNotEmpty)
          NotificationBodyView(blocks: _blocks)
        else if (widget.imageUrls.isEmpty)
          const AppEmptyState(message: 'No additional details were provided.'),
        if (widget.footer case final footer?) ...[const Gap(16), footer],
      ],
    );
  }
}
