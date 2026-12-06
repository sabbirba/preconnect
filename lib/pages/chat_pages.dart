import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/chat_bundle.dart' deferred as bundle;

Future<void>? _loading;
bool _ready = false;

Future<void> loadChatPages() => _loading ??= bundle.loadLibrary().then(
  (_) => _ready = true,
  onError: (Object error) {
    _loading = null;
    throw error;
  },
);

class ChatPageLoader extends StatelessWidget {
  const ChatPageLoader({super.key, this.openRoomId});

  final String? openRoomId;

  @override
  Widget build(BuildContext context) =>
      _Deferred(() => bundle.ChatPage(openRoomId: openRoomId));
}

class LostFoundPageLoader extends StatelessWidget {
  const LostFoundPageLoader({super.key, this.focusPostId});

  final String? focusPostId;

  @override
  Widget build(BuildContext context) =>
      _Deferred(() => bundle.LostFoundPage(focusPostId: focusPostId));
}

class SectionSwapPageLoader extends StatelessWidget {
  const SectionSwapPageLoader({super.key});

  @override
  Widget build(BuildContext context) =>
      _Deferred(() => bundle.SectionSwapPage());
}

class _Deferred extends StatelessWidget {
  const _Deferred(this.page);

  final Widget Function() page;

  @override
  Widget build(BuildContext context) {
    if (_ready) return page();
    return FutureBuilder<void>(
      future: loadChatPages(),
      builder: (context, _) => _ready
          ? page()
          : ColoredBox(color: Theme.of(context).scaffoldBackgroundColor),
    );
  }
}
