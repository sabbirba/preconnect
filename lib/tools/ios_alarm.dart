import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:preconnect/tools/platform_channels.dart';

abstract final class IosAlarm {
  static const MethodChannel _channel = MethodChannel(
    PlatformChannels.iosAlarm,
  );

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static Future<bool> set(
    String key, {
    required String title,
    DateTime? at,
    int? hour,
    int? minute,
    Set<int>? weekdays,
  }) async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('set', {
            'key': key,
            'title': title,
            'at': ?at?.millisecondsSinceEpoch,
            'hour': ?hour,
            'minute': ?minute,
            'weekdays': ?weekdays?.toList(),
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<Set<String>?> scheduled(Iterable<String> keys) async {
    if (!_supported) return null;
    try {
      final result = await _channel.invokeMethod<List<Object?>>('scheduled', {
        'keys': keys.toList(),
      });
      return result?.whereType<String>().toSet();
    } catch (_) {
      return null;
    }
  }

  static Future<void> cancel(String key) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('cancel', {'key': key});
    } catch (_) {}
  }

  static Future<void> cancelAll() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('cancelAll');
    } catch (_) {}
  }
}
