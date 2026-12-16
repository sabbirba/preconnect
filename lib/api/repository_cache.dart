import 'dart:convert';

import 'package:preconnect/tools/json_decode.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/api/preferences_store.dart';

class RepositoryCache {
  RepositoryCache._();

  static final RepositoryCache instance = RepositoryCache._();

  final AppPreferencesStore _store = AppPreferencesStore();

  Future<String?> readString(String key) {
    return _store.getString(key);
  }

  T? readJsonSync<T>(String key, T? Function(dynamic decoded) decode) {
    final raw = AppStorage.instance.getStringSync(key);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return decode(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<T?> readJson<T>(
    String key,
    T? Function(dynamic decoded) decode,
  ) async {
    final raw = await readString(key);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return decode(await computeJsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<int?> readInt(String key) {
    return _store.getInt(key);
  }

  Future<void> writeInt(String key, int value) {
    return _store.setInt(key, value);
  }

  Future<Map<String, String?>> readStringMap(Set<String> keys) {
    return _store.getStringMap(keys);
  }

  Future<void> writeString(String key, String value) {
    return _store.setString(key, value);
  }

  Future<void> writeStringMap(Map<String, String> values) {
    return _store.setStringMap(values);
  }

  Future<void> writeJson(String key, dynamic value) {
    return _store.setJson(key, value);
  }

  Future<void> writeJsonIfChanged(String key, dynamic value) {
    return _store.setJsonIfChanged(key, value);
  }

  Future<Map<String, dynamic>?> readJsonMap(String key) {
    return _store.getJsonMap(key);
  }

  Future<void> remove(String key) {
    return _store.remove(key);
  }

  Future<T?> _decodeOr<S, T>(
    S? stored,
    bool fromFetch,
    Future<T?> Function() onCacheMiss,
    T? Function(S value) decoder,
  ) async {
    if (stored != null) {
      try {
        return decoder(stored);
      } catch (_) {}
    }
    return fromFetch ? null : onCacheMiss();
  }

  Future<T?> readStringWithFallback<T>({
    required String key,
    required bool fromFetch,
    required Future<T?> Function() onCacheMiss,
    required T? Function(String value) decoder,
  }) async {
    final stored = await readString(key);
    return _decodeOr(
      stored == null || stored.isEmpty ? null : stored,
      fromFetch,
      onCacheMiss,
      decoder,
    );
  }

  Future<T?> readStringMapWithFallback<T>({
    required Set<String> keys,
    required bool fromFetch,
    required Future<T?> Function() onCacheMiss,
    required T? Function(Map<String, String?> value) decoder,
  }) async {
    final stored = await readStringMap(keys);
    return _decodeOr(
      stored.values.any((value) => value?.isNotEmpty ?? false) ? stored : null,
      fromFetch,
      onCacheMiss,
      decoder,
    );
  }

  Future<T?> readJsonMapWithFallback<T>({
    required String key,
    required bool fromFetch,
    required T? Function(Map<String, dynamic> value) decoder,
    required Future<T?> Function() onCacheMiss,
  }) async =>
      _decodeOr(await readJsonMap(key), fromFetch, onCacheMiss, decoder);
}
