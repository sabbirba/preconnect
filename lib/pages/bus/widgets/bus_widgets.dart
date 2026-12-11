part of 'package:preconnect/pages/bus.dart';

String _coordinates(BusFleetMarker marker) =>
    '${marker.latitude.toStringAsFixed(4)},${marker.longitude.toStringAsFixed(4)}';

class BusFleetMapView extends StatelessWidget {
  const BusFleetMapView({required this.markers, super.key});

  final List<BusFleetMarker> markers;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const SizedBox.shrink();
    final validMarkers = markers
        .where((marker) => marker.hasPosition)
        .toList(growable: false);
    if (validMarkers.isEmpty) {
      return const SizedBox.shrink();
    }

    return _BusLiveMapWebView(markers: validMarkers);
  }
}

class _BusLiveMapWebView extends StatefulWidget {
  const _BusLiveMapWebView({required this.markers});

  final List<BusFleetMarker> markers;

  @override
  State<_BusLiveMapWebView> createState() => _BusLiveMapWebViewState();
}

class _BusLiveMapWebViewState extends State<_BusLiveMapWebView> {
  WebViewController? _controller;
  String? _lastHtml;
  bool _dark = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dark = Theme.of(context).brightness == Brightness.dark;
    _reloadMap();
  }

  @override
  void didUpdateWidget(covariant _BusLiveMapWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reloadMap();
  }

  Future<void> _reloadMap() async {
    final html = _buildFleetEmbedHtml(widget.markers);
    if (_lastHtml == html) return;
    _lastHtml = html;
    await _controller?.loadHtmlString(html);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return const SizedBox.shrink();
    }
    return Semantics(
      label: 'Live fleet bus map',
      child: ColoredBox(
        color: AppGlass.surface(context),
        child: WebViewWidget(controller: controller),
      ),
    );
  }

  String _buildFleetEmbedHtml(List<BusFleetMarker> markers) {
    final embedUrl = _buildGoogleMapsEmbedUrl(markers);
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
      src="$embedUrl"
      allowfullscreen
      referrerpolicy="no-referrer-when-downgrade"
    ></iframe>
  </div>
</body>
</html>
''';
  }

  String _buildGoogleMapsEmbedUrl(List<BusFleetMarker> markers) {
    final validMarkers = markers
        .where((marker) => marker.hasPosition)
        .toList(growable: false);
    if (validMarkers.isEmpty) {
      return 'https://www.google.com/maps?q=BRAC%20University&output=embed';
    }
    if (validMarkers.length == 1) {
      final marker = validMarkers.first;
      return Uri.https('www.google.com', '/maps', <String, String>{
        'q': _coordinates(marker),
        'z': '16',
        'output': 'embed',
      }).toString();
    }

    final origin = validMarkers.first;
    final destination = validMarkers.last;
    final waypoints = validMarkers
        .skip(1)
        .take(validMarkers.length - 2)
        .map((marker) => _coordinates(marker))
        .join('|');

    final params = <String, String>{
      'api': '1',
      'origin': _coordinates(origin),
      'destination': _coordinates(destination),
      'travelmode': 'driving',
    };
    if (waypoints.isNotEmpty) {
      params['waypoints'] = waypoints;
    }
    params['output'] = 'embed';
    return Uri.https('www.google.com', '/maps/dir/', params).toString();
  }
}

class BusFleetMarker {
  const BusFleetMarker({
    required this.code,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.speed,
    required this.updatedAt,
    required this.latitude,
    required this.longitude,
  });

  final String code;
  final String title;
  final String subtitle;
  final String status;
  final String speed;
  final String updatedAt;
  final double latitude;
  final double longitude;

  bool get hasPosition => latitude != 0 && longitude != 0;
  Map<String, dynamic> toJson() => <String, dynamic>{
    'code': code,
    'title': title,
    'subtitle': subtitle,
    'status': status,
    'speed': speed,
    'updatedAt': updatedAt,
    'latitude': latitude,
    'longitude': longitude,
  };
}
