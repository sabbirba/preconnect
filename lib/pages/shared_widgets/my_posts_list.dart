import 'dart:async';

import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/model/chat.dart';
import 'package:preconnect/pages/chat.dart';
import 'package:preconnect/pages/chat_room.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/last_screen.dart';

class MyPostsList<T> extends StatelessWidget {
  const MyPostsList({
    super.key,
    required this.posts,
    required this.emptyIcon,
    required this.emptyMessage,
    required this.title,
    required this.subtitle,
    required this.closed,
    required this.closedLabel,
    required this.doneLabel,
    required this.removeLabel,
    required this.roomsFor,
    required this.onChats,
    required this.onDone,
    required this.onRemove,
    this.removeWhenClosed = false,
  });

  final List<T> posts;
  final IconData emptyIcon;
  final String emptyMessage;
  final String Function(T post) title;
  final String Function(T post) subtitle;
  final bool Function(T post) closed;
  final String closedLabel;
  final String Function(T post) doneLabel;
  final String removeLabel;
  final List<ChatRoom> Function(T post) roomsFor;
  final void Function(List<ChatRoom> rooms) onChats;
  final Future<void> Function(T post) onDone;
  final Future<void> Function(T post) onRemove;
  final bool removeWhenClosed;

  @override
  Widget build(BuildContext context) {
    if (posts.isEmpty) {
      return AppEmptyState(icon: emptyIcon, message: emptyMessage);
    }
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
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
                          title(post),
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
                    subtitle(post),
                    style: TextStyle(fontSize: 13, color: textSecondary),
                  ),
                  if (!closed(post) || removeWhenClosed) ...[
                    const Gap(12),
                    Row(
                      children: [
                        if (!closed(post)) ...[
                          Expanded(
                            child: AppActionButton(
                              label: doneLabel(post),
                              icon: Icons.check_rounded,
                              onPressed: () => onDone(post),
                            ),
                          ),
                          const Gap(8),
                        ],
                        Expanded(
                          child: AppActionButton(
                            label: removeLabel,
                            icon: Icons.delete_outline_rounded,
                            foregroundColor: AppPalette.danger,
                            onPressed: () => onRemove(post),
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

  Widget _status(T post) {
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w700);
    if (closed(post)) {
      return Text(closedLabel, style: style.copyWith(color: AppPalette.accent));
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
          countLabel(rooms.length, 'Chat'),
          style: style.copyWith(color: AppPalette.primary),
        ),
      ),
    );
  }
}

void openPostChats(BuildContext context, List<ChatRoom> rooms) {
  if (rooms.length == 1) {
    unawaited(openChatRoom(context, rooms.first));
    return;
  }
  unawaited(LastScreen.open<void>(context, 'chat', const ChatPage()));
}
