import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<Uint8List> systemCipher(
  Uint8List data, {
  required Uint8List key,
  required Uint8List iv,
  required bool encrypt,
}) async {
  final subtle = web.window.crypto.subtle;
  final algorithm = {'name': 'AES-CBC', 'iv': iv}.jsify()! as JSObject;
  final cryptoKey = await subtle
      .importKey(
        'raw',
        key.toJS,
        algorithm,
        false,
        ['encrypt'.toJS, 'decrypt'.toJS].toJS,
      )
      .toDart;
  final output =
      await (encrypt
              ? subtle.encrypt(algorithm, cryptoKey, data.toJS)
              : subtle.decrypt(algorithm, cryptoKey, data.toJS))
          .toDart;
  return (output! as JSArrayBuffer).toDart.asUint8List();
}
