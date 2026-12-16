import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/api/repository_cache.dart';
import 'package:http/http.dart' as http;

import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/http/http_headers.dart';
import 'package:preconnect/tools/http/http_utils.dart';

class CdnJsonCache {
  CdnJsonCache._();

  static final Map<String, Object?> _memory = <String, Object?>{};
  static final Map<String, PreloadCache<Object?>> _fetches =
      <String, PreloadCache<Object?>>{};
  static final Map<String, DateTime> _checkedAt = <String, DateTime>{};
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static T? peek<T extends Object>(String cacheKey) {
    return _memory[cacheKey] as T?;
  }

  static Future<T?> load<T extends Object>({
    required String url,
    required String cacheKey,
    required T? Function(dynamic decoded) decode,
    bool forceRefresh = false,
    http.Client? client,
    Duration timeout = const Duration(seconds: 8),
    Duration? maxAge,
  }) async {
    Future<T?> fetch() async =>
        await _fetches
                .putIfAbsent(cacheKey, PreloadCache<Object?>.new)
                .share(() => _fetch<T>(url, cacheKey, decode, timeout, client))
            as T?;
    if (forceRefresh) return fetch();
    final checkedAt = _checkedAt[cacheKey];
    final isOld =
        maxAge != null &&
        (checkedAt == null || DateTime.now().difference(checkedAt) >= maxAge);
    if (_memory.containsKey(cacheKey)) {
      return isOld ? fetch() : _memory[cacheKey] as T?;
    }
    final cached = await _readCached<T>(cacheKey, decode);
    if (cached == null) return fetch();
    _remember(cacheKey, cached);
    unawaited(fetch());
    return cached;
  }

  static void _remember(String cacheKey, Object value, {bool changed = false}) {
    final isNew = !_memory.containsKey(cacheKey);
    _memory[cacheKey] = value;
    if (isNew || changed) revision.value++;
  }

  static Future<T?> _fetch<T extends Object>(
    String url,
    String cacheKey,
    T? Function(dynamic decoded) decode,
    Duration timeout,
    http.Client? client,
  ) async {
    final cached = await _readCached<T>(cacheKey, decode);
    final tagKey = '$cacheKey.etag';
    try {
      final storage = AppStorage.instance;
      final tag = kIsWeb || cached == null
          ? null
          : await storage.getString(tagKey);
      final response = await (client ?? HttpUtils.client)
          .get(Uri.parse(url), headers: {'If-None-Match': ?tag})
          .timeout(timeout);
      if (response.statusCode == 304 && cached != null) {
        _checkedAt[cacheKey] = DateTime.now();
        _remember(cacheKey, cached);
        return cached;
      }
      final value = response.statusCode == 200
          ? decode(jsonDecode(response.body))
          : null;
      if (value != null) {
        _checkedAt[cacheKey] = DateTime.now();
        final changed = await storage.getString(cacheKey) != response.body;
        if (changed) await storage.setString(cacheKey, response.body);
        final newTag = response.headers['etag'];
        if (!kIsWeb && isValidHttpEtag(newTag) && newTag != tag) {
          await storage.setString(tagKey, newTag!);
        }
        _remember(cacheKey, value, changed: changed);
        return value;
      }
    } catch (_) {}
    if (cached != null) _remember(cacheKey, cached);
    return cached;
  }

  static Future<T?> _readCached<T extends Object>(
    String cacheKey,
    T? Function(dynamic decoded) decode,
  ) {
    return RepositoryCache.instance.readJson(cacheKey, decode);
  }
}
