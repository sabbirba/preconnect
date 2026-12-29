import 'package:flutter/gestures.dart';
import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/notifications_sections/body_blocks.dart';
import 'package:preconnect/pages/notifications_sections/body_table.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/cached_image.dart';

class NotificationBodyView extends StatefulWidget {
  const NotificationBodyView({super.key, required this.blocks});

  final List<BodyBlock> blocks;

  @override
  State<NotificationBodyView> createState() => _NotificationBodyViewState();
}

class _NotificationBodyViewState extends State<NotificationBodyView> {
  final _recognizers = <String, TapGestureRecognizer>{};

  @override
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  static void _open(String link) {
    final uri = Uri.tryParse(link);
    switch (uri?.scheme) {
      case 'mailto':
        openMailComposer(
          Uri.decodeComponent(uri!.path),
          subject: uri.queryParameters['subject'],
        );
      case 'tel':
        openPhoneDialer(uri!.path);
      default:
        openExternalUrl(link);
    }
  }

  InlineSpan _span(
    List<TextRun> runs,
    TextStyle style, {
    bool onPrimary = false,
  }) => TextSpan(
    style: style,
    children: [
      for (final run in runs)
        TextSpan(
          text: run.text,
          style: TextStyle(
            fontWeight: run.bold ? FontWeight.w800 : null,
            fontStyle: run.italic ? FontStyle.italic : null,
            decoration: TextDecoration.combine([
              if (run.underline || (onPrimary && run.link != null))
                TextDecoration.underline,
              if (run.strike) TextDecoration.lineThrough,
            ]),
            color: run.link != null && !onPrimary ? AppPalette.primary : null,
          ),
          recognizer: switch (run.link) {
            final link? => _recognizers.putIfAbsent(
              link,
              () => TapGestureRecognizer()..onTap = () => _open(link),
            ),
            null => null,
          },
        ),
    ],
  );

  Widget _text(TextBlock block) {
    final style = TextStyle(
      color: AppPalette.textPrimary(context),
      fontSize: block.heading ? 17 : 15,
      height: block.heading ? 1.35 : 1.5,
      fontWeight: block.heading ? FontWeight.w800 : FontWeight.w500,
    );
    final text = Text.rich(_span(block.runs, style));
    return Padding(
      padding: EdgeInsets.only(
        left: block.indent > 1 ? 24.0 * (block.indent - 1) : 0,
      ),
      child: block.indent == 0
          ? text
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 24),
                  child: Text('${block.marker ?? ''} ', style: style),
                ),
                Expanded(child: text),
              ],
            ),
    );
  }

  static Widget _image(ImageBlock block) => GestureDetector(
    onTap: switch (block.link) {
      final link? => () => _open(link),
      null => null,
    },
    child: ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: CachedImage(url: block.url, fit: BoxFit.fitWidth),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final blocks = widget.blocks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, block) in blocks.indexed) ...[
          if (index > 0)
            Gap(
              block is TextBlock &&
                      block.indent > 0 &&
                      blocks[index - 1] is TextBlock
                  ? 6
                  : 14,
            ),
          switch (block) {
            TextBlock() => _text(block),
            TableBlock() => BodyTable(table: block, spanFor: _span),
            ImageBlock() => _image(block),
          },
        ],
      ],
    );
  }
}
