import 'dart:convert';

import 'package:crypto/crypto.dart';

final RegExp _httpEtagPattern = RegExp(r'^(?:W/)?"[\x21\x23-\x7E\x80-\xFF]*"$');

bool isValidHttpEtag(String? value) {
  if (value == null || value.length > 1024) return false;
  return _httpEtagPattern.hasMatch(value);
}

String contentEtag(String body) {
  final digest = sha1.convert(utf8.encode(body)).bytes;
  return 'W/"${base64Url.encode(digest).replaceAll('=', '')}"';
}

bool etagMatchesBody(String etag, String body) =>
    etag.replaceFirst('W/', '') == contentEtag(body).replaceFirst('W/', '');
