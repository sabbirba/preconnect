import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/app_logout.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:preconnect/tools/sse_client.dart';
import 'package:preconnect/tools/refresh_bus.dart';

class MercureEvent {
  const MercureEvent(this.type, this.data);

  final String type;
  final dynamic data;
}

class ConnectPushError implements Exception {
  const ConnectPushError(this.message);

  final String message;

  @override
  String toString() => message;
}

const Duration connectResultTimeout = Duration(seconds: 15);

Future<void> awaitConnectResult(
  String type,
  String expected,
  Future<void> Function() send,
) async {
  final result = MercureService.instance.events
      .firstWhere((event) => event.type == type)
      .timeout(connectResultTimeout);
  try {
    await send();
  } catch (_) {
    result.ignore();
    rethrow;
  }
  final data = (await result).data;
  if (data == expected) return;
  if (data is Map && data['message'] != null) {
    throw ConnectPushError('${data['type'] ?? 'Connect'}: ${data['message']}');
  }
  throw ConnectPushError('$data');
}

class MercureService {
  static final MercureService instance = MercureService._internal();
  factory MercureService() => instance;
  MercureService._internal();

  late final SseClient _sse = SseClient(
    name: 'Mercure',
    request: _hubRequest,
    onEvent: (_, data) => handleData(data),
    persist: () => _holders.isNotEmpty,
    minDelay: const Duration(seconds: 3),
  );

  final StreamController<MercureEvent> _events =
      StreamController<MercureEvent>.broadcast();
  final Set<Object> _holders = <Object>{};
  bool _paused = false;

  Stream<MercureEvent> get events => _events.stream;

  ValueListenable<bool> get connected => _sse.connected;

  void connect() {
    _paused = false;
    _sse.start();
  }

  void disconnect() {
    _holders.clear();
    _sse.stop();
  }

  void pause() {
    _paused = true;
    if (_holders.isEmpty) _sse.stop();
  }

  void hold(Object holder) {
    _holders.add(holder);
    _sse.start();
  }

  void release(Object holder) {
    _holders.remove(holder);
    if (_paused && _holders.isEmpty) _sse.stop();
  }

  Future<http.BaseRequest?> _hubRequest() async {
    final token = await ApiClient().validAccessToken();
    if (token == null || token.isEmpty) return null;
    final login = await HttpUtils.client.post(
      AppLogout.mercureLoginUri,
      headers: AppLogout.mercureLoginHeaders(accessToken: token),
      body: '{}',
    );
    final cookie = AppLogout.mercureCookie(login.headers);
    if (cookie == null) {
      unawaited(AppLog.write('Mercure login ${login.statusCode}: no cookie'));
      return null;
    }
    return http.Request('GET', Uri.parse(ApiConfig.connectMercureHubUrl))
      ..headers.addAll(<String, String>{
        'cookie': cookie,
        'origin': ApiConfig.connectOrigin,
        'referer': AppLogout.mercureReferer,
      });
  }

  void handleData(String data) {
    if (data.isEmpty) return;
    try {
      _processMercureEvent(jsonDecode(data));
    } catch (_) {}
  }

  void _invalidateConnectData() {
    final connectApiBase = ApiConfig.connectApiBase;
    ApiClient().invalidateResponses((url) => url.startsWith(connectApiBase));
    resetCachedCurrentSessionSemesterId();
  }

  bool _isPrinterStatusEvent(dynamic data) {
    return data is Map<String, dynamic> &&
        (data.containsKey('status') ||
            data.containsKey('activePrinters') ||
            data.containsKey('queuedJobsCount') ||
            data.containsKey('claimedJobsCount'));
  }

  void _processMercureEvent(dynamic data) {
    if (_isPrinterStatusEvent(data)) {
      unawaited(
        AppLog.write('Mercure SSE: Received printer status update event'),
      );
      RefreshBus.instance.notify(reason: 'printer');
      return;
    }
    if (data is! Map<String, dynamic>) return;
    final type = '${data['type'] ?? data['event'] ?? ''}'.replaceFirst(
      'event.',
      '',
    );
    if (type.isEmpty) return;
    _events.add(MercureEvent(type, data['data']));
    switch (type) {
      case 'ADVISING_SECTION_DATA_CHANGES' ||
          'ADVISING_CONFIRM_STATUS' ||
          'data-synced' ||
          'class-cancel':
        unawaited(AppLog.write('Mercure SSE: Received event type: $type'));
        _invalidateConnectData();
        RefreshBus.instance.notify(reason: 'mercure_event');
      case 'PRE_ADV_MODIFY_STATUS' || 'WISH_LIST_MODIFY_STATUS':
        _invalidateConnectData();
    }
  }
}
