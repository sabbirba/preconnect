import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/tools/app_log.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/http/http_utils.dart';

class AppAttest {
  AppAttest({http.Client? client}) : _client = client;

  static final AppAttest instance = AppAttest();
  static const MethodChannel _channel = MethodChannel('preconnect/attest');
  static const String _keyStorage = 'app_attest_key_v1';
  static const String _deviceSyncStorage = 'app_attest_device_sync_v1';
  static const Duration _retryGap = Duration(hours: 1);
  static const Duration _deviceSyncGap = Duration(hours: 12);
  static const Duration _timeout = Duration(seconds: 15);

  final http.Client? _client;
  Future<String?>? _key;
  DateTime _retryAfter = DateTime.fromMillisecondsSinceEpoch(0);

  bool get _available => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  http.Client get _http => _client ?? HttpUtils.client;

  Uri _api(String path) => Uri.parse('${ApiConfig.realtimeApiBase}$path');

  Future<String?> _ensureKey() {
    final pending = _key;
    if (pending != null) return pending;
    if (DateTime.now().isBefore(_retryAfter)) return Future.value();
    return _key = _loadKey().then((keyId) {
      if (keyId == null) {
        _key = null;
        _retryAfter = DateTime.now().add(_retryGap);
      }
      return keyId;
    });
  }

  Future<String?> _loadKey() async {
    try {
      final saved = await AppStorage.instance.getString(_keyStorage);
      if (saved != null && saved.isNotEmpty) return saved;
      if (await _channel.invokeMethod<bool>('supported') != true) return null;
      final keyId = await _channel.invokeMethod<String>('generateKey');
      if (keyId == null) return null;
      final issued = await _http
          .get(_api('/attest/challenge'))
          .timeout(_timeout);
      if (issued.statusCode != 200) return null;
      final challenge = '${(jsonDecode(issued.body) as Map)['challenge']}';
      final attestation = await _channel.invokeMethod<String>(
        'attest',
        <String, String>{'keyId': keyId, 'challenge': challenge},
      );
      if (attestation == null) return null;
      final registered = await _http
          .post(
            _api('/attest/register'),
            headers: <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(<String, String>{
              'keyId': keyId,
              'attestation': attestation,
              'challenge': challenge,
            }),
          )
          .timeout(_timeout);
      if (registered.statusCode != 204) return null;
      await AppStorage.instance.setString(_keyStorage, keyId);
      return keyId;
    } catch (error) {
      unawaited(AppLog.write('App Attest registration failed: $error'));
      return null;
    }
  }

  Future<Map<String, String>> headers(String method, String path) async {
    if (!_available) return const <String, String>{};
    try {
      final keyId = await _ensureKey();
      if (keyId == null) return const <String, String>{};
      final time = '${DateTime.now().millisecondsSinceEpoch}';
      final assertion = await _channel.invokeMethod<String>(
        'assertion',
        <String, String>{
          'keyId': keyId,
          'clientData': '$time:${method.toUpperCase()}:$path',
        },
      );
      if (assertion == null) return const <String, String>{};
      return <String, String>{
        'X-Attest-Key': keyId,
        'X-Attest-Assertion': assertion,
        'X-Attest-Time': time,
      };
    } on PlatformException catch (error) {
      if (error.code == 'invalid_key') {
        _key = null;
        await AppStorage.instance.remove(_keyStorage);
      }
    } catch (error) {
      unawaited(AppLog.write('App Attest assertion failed: $error'));
    }
    return const <String, String>{};
  }

  Future<void> syncDevice() async {
    if (!_available) return;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final last =
          int.tryParse(
            await AppStorage.instance.getString(_deviceSyncStorage) ?? '',
          ) ??
          0;
      if (now - last < _deviceSyncGap.inMilliseconds) return;
      final token = await _channel.invokeMethod<String>('deviceToken');
      if (token == null) return;
      const path = '/attest/device';
      final signed = await headers('POST', path);
      if (signed.isEmpty) return;
      final response = await _http
          .post(
            _api(path),
            headers: <String, String>{
              ...signed,
              'Content-Type': 'application/json',
            },
            body: jsonEncode(<String, String>{'deviceToken': token}),
          )
          .timeout(_timeout);
      if (response.statusCode == 204) {
        await AppStorage.instance.setString(_deviceSyncStorage, '$now');
      }
    } catch (error) {
      unawaited(AppLog.write('DeviceCheck sync failed: $error'));
    }
  }
}
