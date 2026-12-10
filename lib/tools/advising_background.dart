import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:preconnect/api/fcm.dart';
import 'package:preconnect/tools/platform_channels.dart';

abstract final class AdvisingBackground {
  static Future<void> Function(String title, String body) alertSink =
      _showAlert;

  static void alert(String title, String body) {
    unawaited(alertSink(title, body).catchError((Object _) {}));
  }

  static Future<void> _showAlert(String title, String body) async {
    if (kIsWeb) return;
    await FCMService.instance.showLocalNotificationDirect(
      title: title,
      body: body,
    );
  }

  static const MethodChannel _channel = MethodChannel(
    PlatformChannels.advisingBackground,
  );

  static Future<bool> start({
    String title = 'Advising Helper',
    String message = 'Monitoring sections in background...',
  }) async {
    if (kIsWeb) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('start', <String, dynamic>{
        'title': title,
        'message': message,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> update({
    required String title,
    required String message,
  }) async {
    if (kIsWeb) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('update', <String, dynamic>{
        'title': title,
        'message': message,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> stop() async {
    if (kIsWeb) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('stop');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static const MethodChannel _permissionChannel = MethodChannel(
    PlatformChannels.backgroundPermission,
  );

  static Future<bool> isBatteryOptimizationIgnored() async {
    if (kIsWeb) return true;
    try {
      final ok = await _permissionChannel.invokeMethod<bool>(
        'isBatteryOptimizationIgnored',
      );
      return ok ?? false;
    } catch (_) {
      return true;
    }
  }

  static Future<bool> requestIgnoreBatteryOptimization() async {
    if (kIsWeb) return false;
    try {
      final ok = await _permissionChannel.invokeMethod<bool>(
        'requestIgnoreBatteryOptimization',
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setKeepAwake(bool enable) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('setKeepAwake', <String, dynamic>{
        'enable': enable,
      });
    } catch (_) {}
  }

  static Future<void> requestBatteryOptimizationExemptionIfNeeded() async {
    if (kIsWeb) return;
    try {
      final isIgnored = await isBatteryOptimizationIgnored();
      if (!isIgnored) {
        await requestIgnoreBatteryOptimization();
      }
    } catch (_) {}
  }
}
