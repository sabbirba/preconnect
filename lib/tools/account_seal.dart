import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/token_refresh.dart';
import 'package:preconnect/tools/token_storage.dart';

Future<String> _accountId() async {
  final token = await TokenStorage.instance.read(
    key: PreConnectStorageKeys.idToken,
  );
  if (tokenClaims(token)['sub'] case final String id when id.isNotEmpty) {
    return id;
  }
  throw const FormatException('Sign in again to use backup.');
}

Future<String> sealForAccount(String text) async {
  final archive = Archive()..add(ArchiveFile.string('data', text));
  return base64.encode(
    ZipEncoder(
      password: await _accountId(),
    ).encodeBytes(archive, level: DeflateLevel.bestCompression),
  );
}

Future<Map<String, dynamic>> openForAccount(String code) async {
  final password = await _accountId();
  try {
    final archive = ZipDecoder().decodeBytes(
      base64.decode(code.trim()),
      password: password,
    );
    return jsonDecode(utf8.decode(archive.single.readBytes()!))
        as Map<String, dynamic>;
  } on ArchivePasswordException {
    throw const FormatException('This backup is from another account.');
  } catch (_) {
    throw const FormatException('This backup code is not valid.');
  }
}
