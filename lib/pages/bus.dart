import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/repository_cache.dart';
import 'package:preconnect/pages/home_tab.dart';
import 'package:preconnect/pages/shared_widgets/map_shared.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/sse_client.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:preconnect/tools/last_screen.dart';
import 'package:preconnect/tools/frame_stub.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/frame_web.dart';

part 'package:preconnect/pages/bus/widgets/route_detail.dart';
part 'package:preconnect/pages/bus/widgets/bus_models.dart';
part 'package:preconnect/pages/bus/widgets/bus_sections.dart';
part 'package:preconnect/pages/bus/widgets/bus_widgets.dart';

class _BusLive {
  static final ValueNotifier<_BusDataPackage?> data =
      ValueNotifier<_BusDataPackage?>(null);
  static final ValueNotifier<bool> failed = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> syncing = ValueNotifier<bool>(false);
  static int _viewers = 0;
  static bool _restored = false;
  static const String _cacheKey = 'bus_snapshot_v1';
  static const Set<String> _liveKeys = <String>{
    'status',
    'time',
    'speed',
    'location',
    'loc',
    'nearest_landmarks',
  };
  static AppLifecycleListener? _lifecycle;
  static final SseClient _client = SseClient(
    name: 'Bus',
    request: () async => http.Request('GET', Uri.parse(ApiConfig.busStreamUrl)),
    onEvent: _apply,
    onFailure: () {
      failed.value = true;
      syncing.value = false;
    },
    silence: const Duration(seconds: 20),
  );

  static void _apply(String event, String payload) {
    if (event != 'bus-snapshot' && event != 'bus-updated') return;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        final json = decoded.cast<String, dynamic>();
        data.value = _BusDataPackage.fromJson(json);
        failed.value = false;
        syncing.value = false;
        unawaited(
          RepositoryCache.instance
              .writeJsonIfChanged(_cacheKey, _withoutLive(json))
              .catchError((Object _) {}),
        );
      }
    } on FormatException catch (error) {
      unawaited(AppLog.write('Bus stream event unreadable: $error'));
    }
  }

  static Map<String, dynamic> _withoutLive(Map<String, dynamic> json) {
    final routes = json['routes'];
    if (routes is! List) return json;
    return <String, dynamic>{
      ...json,
      'routes': [
        for (final route in routes)
          if (route is Map)
            <String, dynamic>{
              for (final entry in route.entries)
                if (!_liveKeys.contains(entry.key)) '${entry.key}': entry.value,
            }
          else
            route,
      ],
    };
  }

  static Future<void> _restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final saved = await RepositoryCache.instance.readJsonMap(_cacheKey);
      if (saved == null || data.value != null) return;
      data.value = _BusDataPackage.fromJson(_withoutLive(saved));
    } catch (_) {}
  }

  static void watch() {
    _viewers++;
    unawaited(_restore());
    _lifecycle ??= AppLifecycleListener(onStateChange: (_) => _sync());
    _sync();
  }

  static void unwatch() {
    _viewers--;
    _sync();
  }

  static void _sync() {
    final state = WidgetsBinding.instance.lifecycleState;
    final run =
        _viewers > 0 &&
        state != AppLifecycleState.paused &&
        state != AppLifecycleState.detached &&
        state != AppLifecycleState.hidden;
    if (run == _client.isRunning) return;
    if (run) {
      _client.start();
      return;
    }
    _client.stop();
    failed.value = false;
    syncing.value = false;
  }

  static Future<void> reconnect() async {
    syncing.value = true;
    failed.value = false;
    _client.stop();
    _client.start();
  }
}

final Widget _busSyncButton = ValueListenableBuilder<bool>(
  valueListenable: _BusLive.syncing,
  builder: (_, syncing, _) => AppRefreshButton(
    onPressed: () => unawaited(_BusLive.reconnect()),
    isLoading: syncing,
  ),
);

class BusPage extends StatefulWidget {
  const BusPage({super.key});

  @override
  State<BusPage> createState() => _BusPageState();
}

class _BusPageState extends State<BusPage> {
  final Listenable _live = Listenable.merge([_BusLive.data, _BusLive.failed]);
  String _schedulePdfUrl = '';
  bool _watching = false;

  @override
  void initState() {
    super.initState();
    HomeTabRegistry.activeTab.addListener(_syncWatch);
    _syncWatch();
    _live.addListener(_onLive);
    _fetchSchedulePdfUrl();
  }

  @override
  void dispose() {
    HomeTabRegistry.activeTab.removeListener(_syncWatch);
    _live.removeListener(_onLive);
    if (_watching) _BusLive.unwatch();
    super.dispose();
  }

  void _syncWatch() {
    final active = HomeTabRegistry.activeTab.value == HomeTab.bus;
    if (active == _watching) return;
    _watching = active;
    if (active) {
      _BusLive.watch();
    } else {
      _BusLive.unwatch();
    }
  }

  void _onLive() {
    if (mounted) setState(() {});
  }

  void _openRoute(BusTransportRoute route) => LastScreen.open<void>(
    context,
    'bus:${route.id}',
    BusRouteDetailPage(route: route),
  );

  Future<void> _fetchSchedulePdfUrl() async {
    final url = await fetchTransportScheduleUrl();
    if (!mounted) return;
    setState(() => _schedulePdfUrl = url ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final data = _BusLive.data.value;
    final failed = _BusLive.failed.value && data == null;
    final routes = data?.routes ?? const <BusTransportRoute>[];
    final outbound = data?.outbound;
    final fares = data?.fares ?? const <_BusFare>[];
    final contacts = data?.contacts ?? const <_BusContact>[];
    final instructions = data?.instructions ?? const <String>[];
    final schedulePdfUrl = _schedulePdfUrl;
    if (routes.isNotEmpty) {
      LastScreen.reopen(context, 'bus', (id) {
        final route = routes.where((route) => route.id == id).firstOrNull;
        if (route != null) _openRoute(route);
      });
    }

    return AppPageScaffold(
      title: 'Bus',
      subtitle: 'Routes',
      actions: [
        _busSyncButton,
        IconButton(
          tooltip: 'Official Schedule',
          onPressed: schedulePdfUrl.isEmpty
              ? null
              : () => openPdfUrl(schedulePdfUrl),
          icon: const AppIcon(Icons.picture_as_pdf_outlined),
        ),
      ],
      body: AppRefreshList(
        onRefresh: _BusLive.reconnect,
        children: [
          if (failed)
            AppEmptyState(
              icon: Icons.wifi_off_rounded,
              message: 'Could not load bus routes.',
              action: AppActionButton(
                onPressed: _BusLive.reconnect,
                icon: Icons.sync_rounded,
                label: 'Retry',
              ),
            )
          else if (data == null)
            const Center(child: AppLoading())
          else if (routes.isEmpty)
            const AppEmptyState(
              icon: Icons.directions_bus_rounded,
              message: 'No bus routes available.',
            )
          else
            ...routes.asMap().entries.expand((entry) {
              final route = entry.value;
              final isLast = entry.key == routes.length - 1;
              return [
                _TransportRouteCard(
                  route: route,
                  onTap: () => _openRoute(route),
                ),
                if (!isLast) const Gap(12),
              ];
            }),
          if (outbound != null) ...[
            const Gap(16),
            _OutboundTripsCard(outbound: outbound),
          ],
          if (fares.isNotEmpty) ...[const Gap(16), _FareCard(fares: fares)],
          if (contacts.isNotEmpty) ...[
            const Gap(16),
            _ContactsCard(contacts: contacts),
          ],
          if (instructions.isNotEmpty) ...[
            const Gap(16),
            _GeneralInstructionsCard(instructions: instructions),
          ],
        ],
      ),
    );
  }
}

class _TransportRouteCard extends StatelessWidget {
  const _TransportRouteCard({required this.route, required this.onTap});

  final BusTransportRoute route;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stops = route.stops.length;
    final stopsLabel = stops == 0 ? null : countLabel(stops, 'Stop');
    final subtitle = route.live.hasPosition
        ? (stopsLabel == null ? 'Live Now' : 'Live Now • $stopsLabel')
        : stopsLabel;
    return ActionBannerCard(
      icon: Icons.directions_bus_rounded,
      title: route.displayTitle,
      subtitle: subtitle,
      onTap: onTap,
    );
  }
}

String fareLabel(String value) {
  final normalized = value.trim();
  return normalized.isEmpty ? 'Fare Group' : normalized;
}
