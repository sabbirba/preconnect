import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

Widget webFrame(String url, {required bool dark}) =>
    HtmlElementView.fromTagName(
      key: ValueKey((url, dark)),
      tagName: 'iframe',
      onElementCreated: (element) => (element as web.HTMLIFrameElement)
        ..src = url
        ..style.border = '0'
        ..style.filter = dark ? 'invert(0.9) hue-rotate(180deg)' : 'none',
    );
