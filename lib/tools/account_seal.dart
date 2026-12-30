import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:preconnect/tools/cipher_native.dart'
    if (dart.library.js_interop) 'package:preconnect/tools/cipher_web.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/token_refresh.dart';
import 'package:preconnect/tools/token_storage.dart';

Future<({Uint8List cipher, Hmac check})> _accountKeys() async {
  final token = await TokenStorage.instance.read(
    key: PreConnectStorageKeys.idToken,
  );
  if (tokenClaims(token)['sub'] case final String id when id.isNotEmpty) {
    final bytes = Uint8List.fromList(
      sha512.convert(utf8.encode('preconnect-backup:$id')).bytes,
    );
    return (
      cipher: bytes.sublist(0, 32),
      check: Hmac(sha256, bytes.sublist(32)),
    );
  }
  throw const FormatException('Sign in again to use backup.');
}

Future<String> sealForAccount(String text) async {
  final keys = await _accountKeys();
  final random = Random.secure();
  final iv = Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
  final body =
      iv +
      await systemCipher(
        GZipEncoder().encodeBytes(utf8.encode(text)),
        key: keys.cipher,
        iv: iv,
        encrypt: true,
      );
  return base64.encode(keys.check.convert(body).bytes + body);
}

Future<Map<String, dynamic>> openForAccount(String code) async {
  final keys = await _accountKeys();
  try {
    final bytes = base64.decode(code.trim());
    final body = bytes.sublist(32);
    if (keys.check.convert(body) != Digest(bytes.sublist(0, 32))) {
      throw const FormatException();
    }
    final packed = await systemCipher(
      body.sublist(16),
      key: keys.cipher,
      iv: body.sublist(0, 16),
      encrypt: false,
    );
    return jsonDecode(utf8.decode(GZipDecoder().decodeBytes(packed)))
        as Map<String, dynamic>;
  } catch (_) {
    throw const FormatException(
      'This backup is damaged or from another account.',
    );
  }
}
