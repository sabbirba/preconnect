import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/platform_channels.dart';
import 'package:preconnect/tools/schedule_planner.dart';

class QuietModeResult {
  const QuietModeResult({required this.status, this.message, this.permission});

  final String status;
  final String? message;
  final String? permission;
}

class QuietModeController {
  QuietModeController._();

  static final QuietModeController instance = QuietModeController._();

  static const String _prefsKey = 'quiet_mode_during_class';
  static const MethodChannel _channel = MethodChannel(
    PlatformChannels.quietMode,
  );

  bool _loaded = false;
  bool _enabled = false;

  bool get isEnabled => _enabled;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    _enabled = await AppStorage.instance.getBool(_prefsKey) ?? false;
  }

  Future<QuietModeResult> refresh() async {
    await load();
    return _syncWithPlatform(_enabled, source: 'sync');
  }

  Future<QuietModeResult> setEnabled(
    bool value, {
    bool promptForPermission = false,
  }) async {
    await load();
    _enabled = value;
    await AppStorage.instance.setBool(_prefsKey, value);

    if (kIsWeb) {
      return QuietModeResult(status: 'stored', message: 'Saved.');
    }

    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      return _syncWithPlatform(
        value,
        source: promptForPermission ? 'user' : 'sync',
      );
    }

    return QuietModeResult(status: 'stored', message: 'Saved.');
  }

  Future<QuietModeResult> requestSetup() async {
    await load();
    if (!_enabled) {
      return QuietModeResult(status: 'disabled', message: 'Quiet Mode off.');
    }

    return _syncWithPlatform(_enabled, source: 'user');
  }

  Future<QuietModeResult> _syncWithPlatform(
    bool enabled, {
    required String source,
  }) async {
    if (kIsWeb) {
      return QuietModeResult(status: 'stored', message: 'Saved.');
    }

    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.macOS) {
      return QuietModeResult(status: 'stored', message: 'Saved.');
    }

    try {
      final plan = enabled
          ? await QuietModeSchedulePlanner().buildPlan()
          : const QuietModeSchedulePlan(windows: <QuietModeScheduleWindow>[]);
      final response =
          await _channel.invokeMapMethod<String, dynamic>(
            'setQuietMode',
            <String, Object?>{
              'enabled': enabled,
              'source': source,
              'windows': plan.toJsonList(),
            },
          ) ??
          const <String, dynamic>{};

      final rawStatus = response['status']?.toString().trim() ?? '';
      final status = rawStatus.isNotEmpty ? rawStatus : 'stored';
      final message = response['message']?.toString();
      final permission = response['permission']?.toString();
      _enabled = enabled;
      await AppStorage.instance.setBool(_prefsKey, enabled);
      return QuietModeResult(
        status: status,
        message: message,
        permission: permission,
      );
    } catch (_) {
      _enabled = enabled;
      await AppStorage.instance.setBool(_prefsKey, enabled);
      return const QuietModeResult(status: 'stored', message: 'Saved.');
    }
  }
}
