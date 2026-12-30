part of 'package:preconnect/pages/bus.dart';

class _BusMap extends StatefulWidget {
  const _BusMap({required this.position});

  final String position;

  @override
  State<_BusMap> createState() => _BusMapState();
}

class _BusMapState extends State<_BusMap> {
  late final WebViewController? _controller = kIsWeb
      ? null
      : (WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(Colors.transparent));
  String? _lastHtml;
  bool _dark = false;

  String get _url => Uri.https('www.google.com', '/maps', <String, String>{
    'q': widget.position,
    'z': '16',
    'output': 'embed',
  }).toString();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dark = Theme.of(context).brightness == Brightness.dark;
    _reloadMap();
  }

  @override
  void didUpdateWidget(covariant _BusMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reloadMap();
  }

  Future<void> _reloadMap() async {
    final controller = _controller;
    if (controller == null) return;
    final html = _html();
    if (_lastHtml == html) return;
    _lastHtml = html;
    await controller.loadHtmlString(html);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Semantics(
      label: 'Live fleet bus map',
      child: ColoredBox(
        color: AppGlass.surface(context),
        child: controller == null
            ? webFrame(_url, dark: _dark)
            : WebViewWidget(controller: controller),
      ),
    );
  }

  String _html() {
    final background = _dark ? '#1c1c1e' : '#f3f4f6';
    final filter = _dark ? 'invert(0.9) hue-rotate(180deg)' : 'none';
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <style>
    html, body {
      margin: 0;
      padding: 0;
      width: 100%;
      height: 100%;
      overflow: hidden;
      background: $background;
      font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif;
    }
    .wrap {
      position: relative;
      width: 100%;
      height: 100%;
      background: $background;
    }
    iframe {
      display: block;
      width: 100%;
      height: 100%;
      border: 0;
      margin: 0;
      padding: 0;
      background: $background;
      filter: $filter;
    }
  </style>
</head>
<body>
  <div class="wrap">
    <iframe
      loading="lazy"
      src="$_url"
      allowfullscreen
      referrerpolicy="no-referrer-when-downgrade"
    ></iframe>
  </div>
</body>
</html>
''';
  }
}
