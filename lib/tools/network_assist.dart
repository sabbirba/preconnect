import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/platform_channels.dart';

class AndroidNetworkStatus {
  const AndroidNetworkStatus({
    required this.connected,
    required this.validated,
    required this.captive,
    required this.transport,
    required this.androidApi,
    required this.ssid,
    required this.captiveWifiUrl,
    required this.gatewayAddress,
    required this.canExtendSession,
    required this.sessionExpiryTimeMillis,
    this.ipAddress,
    this.clientMac,
    this.apMac,
  });

  final bool connected;
  final bool validated;
  final bool captive;
  final String transport;
  final int androidApi;
  final String? ssid;
  final String? captiveWifiUrl;
  final String? gatewayAddress;
  final bool? canExtendSession;
  final int? sessionExpiryTimeMillis;
  final String? ipAddress;
  final String? clientMac;
  final String? apMac;

  factory AndroidNetworkStatus.fromMap(Map<dynamic, dynamic> map) {
    return AndroidNetworkStatus(
      connected: map['connected'] == true,
      validated: map['validated'] == true,
      captive: map['captive'] == true,
      transport: (map['transport'] as String?) ?? 'unknown',
      androidApi: (map['androidApi'] as num?)?.toInt() ?? 0,
      ssid: map['ssid'] as String?,
      captiveWifiUrl: (map['captiveWifiUrl'] as String?)?.trim().isEmpty == true
          ? null
          : (map['captiveWifiUrl'] as String?),
      gatewayAddress: (map['gatewayAddress'] as String?)?.trim().isEmpty == true
          ? null
          : (map['gatewayAddress'] as String?),
      canExtendSession: map['canExtendSession'] as bool?,
      sessionExpiryTimeMillis: (map['sessionExpiryTimeMillis'] as num?)
          ?.toInt(),
      ipAddress: (map['ipAddress'] as String?)?.trim().isEmpty == true
          ? null
          : (map['ipAddress'] as String?),
      clientMac: (map['clientMac'] as String?)?.trim().isEmpty == true
          ? null
          : (map['clientMac'] as String?),
      apMac: (map['apMac'] as String?)?.trim().isEmpty == true
          ? null
          : (map['apMac'] as String?),
    );
  }
}

class AndroidNetworkAssist {
  AndroidNetworkAssist._();

  static const MethodChannel _channel = MethodChannel(
    PlatformChannels.networkAssist,
  );
  static const EventChannel _events = EventChannel(
    PlatformChannels.androidNetworkAssistEvents,
  );

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<AndroidNetworkStatus?> getNetworkStatus() async {
    if (!isSupported) return null;
    try {
      final raw = await _channel.invokeMethod<dynamic>('getNetworkStatus');
      if (raw is Map<dynamic, dynamic>) {
        return AndroidNetworkStatus.fromMap(raw);
      }
    } catch (_) {}
    return null;
  }

  static String? _lastLoggedStatus;

  static Stream<AndroidNetworkStatus> get statusStream {
    if (!isSupported) {
      return const Stream<AndroidNetworkStatus>.empty();
    }
    return _events
        .receiveBroadcastStream()
        .where((event) => event is Map<dynamic, dynamic>)
        .map((event) {
          final status = AndroidNetworkStatus.fromMap(
            event as Map<dynamic, dynamic>,
          );
          final logMessage =
              'Network Status: transport=${status.transport}, connected=${status.connected}, validated=${status.validated}, captive=${status.captive}, ssid=${status.ssid ?? "none"}';
          if (_lastLoggedStatus != logMessage) {
            _lastLoggedStatus = logMessage;
            unawaited(AppLog.write(logMessage));
          }
          return status;
        });
  }

  static Future<String> addWifiSuggestion({
    required String ssid,
    required String password,
    required String securityType,
  }) async {
    if (!isSupported) return 'unsupported-platform';
    try {
      final raw = await _channel.invokeMethod<dynamic>('addWifiSuggestion', {
        'ssid': ssid,
        'password': password,
        'securityType': securityType,
      });
      if (raw is Map<dynamic, dynamic>) {
        return (raw['status'] as String?) ?? 'unknown';
      }
      return 'unknown';
    } catch (e) {
      return 'error:${e.runtimeType}';
    }
  }

  static Future<Map<String, dynamic>> getAndClearPostConnectionEvent() async {
    if (!isSupported) return const <String, dynamic>{'pending': false};
    try {
      final raw = await _channel.invokeMethod<dynamic>(
        'getAndClearPostConnectionEvent',
      );
      if (raw is Map<dynamic, dynamic>) {
        return raw.map((key, value) => MapEntry('$key', value));
      }
    } catch (_) {}
    return const <String, dynamic>{'pending': false};
  }

  static Future<bool> bindToWifiNetwork() async {
    if (!isSupported) return false;
    try {
      final res = await _channel.invokeMethod<bool>('bindToWifiNetwork');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> unbindFromWifiNetwork() async {
    if (!isSupported) return false;
    try {
      final res = await _channel.invokeMethod<bool>('unbindFromWifiNetwork');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> reportCaptivePortalDismissed() async {
    if (!isSupported) return false;
    try {
      final res = await _channel.invokeMethod<bool>(
        'reportCaptivePortalDismissed',
      );
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> ignoreNetwork() async {
    if (!isSupported) return false;
    try {
      final res = await _channel.invokeMethod<bool>('ignoreNetwork');
      return res == true;
    } catch (_) {
      return false;
    }
  }
}

class IosNetworkAssist {
  IosNetworkAssist._();

  static const MethodChannel _channel = MethodChannel(
    PlatformChannels.networkAssist,
  );

  static Future<InternetAddress?> Function() wifiAddress = _wifiAddress;

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static Future<InternetAddress?> _wifiAddress() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return interfaces
        .where((interface) => interface.name == 'en0')
        .expand((interface) => interface.addresses)
        .firstOrNull;
  }

  static Future<InternetAddress> _lookup(String host) async {
    final numeric = InternetAddress.tryParse(host);
    if (numeric != null) return numeric;
    try {
      final found = await _channel.invokeMethod<String>('lookup', host);
      if (found != null) return InternetAddress(found);
    } catch (_) {}
    unawaited(AppLog.write('Wi-Fi: no address for $host on this network'));
    return (await InternetAddress.lookup(
      host,
      type: InternetAddressType.IPv4,
    )).first;
  }

  static Future<ConnectionTask<Socket>> connect(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    final source = await wifiAddress();
    if (source == null) throw const SocketException('Wi-Fi is not connected');
    final task = await Socket.startConnect(
      await _lookup(proxyHost ?? uri.host),
      proxyPort ?? uri.port,
      sourceAddress: source,
    );
    if (proxyHost != null || uri.scheme != 'https') return task;
    return ConnectionTask.fromSocket(
      task.socket.then(
        (socket) => SecureSocket.secure(
          socket,
          host: uri.host,
          onBadCertificate: (_) => true,
        ),
      ),
      task.cancel,
    );
  }
}
