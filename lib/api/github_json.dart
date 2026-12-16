import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:preconnect/tools/cdn_cache.dart';

class GithubJson<T extends Object> {
  GithubJson(this.file, this.decode);

  static const String _base =
      'https://raw.githubusercontent.com/sabbirba/preconnect/main';

  final String file;
  final T? Function(dynamic json) decode;
  T? bundled;

  String get cacheKey => 'github_$file';

  T? get latest => CdnJsonCache.peek<T>(cacheKey);

  Future<void> loadBundled() async =>
      bundled ??= decode(jsonDecode(await rootBundle.loadString(file)));

  Future<T?> refresh({bool force = false}) => CdnJsonCache.load<T>(
    url: '$_base/$file',
    cacheKey: cacheKey,
    decode: decode,
    forceRefresh: force,
    maxAge: const Duration(minutes: 5),
  );
}
