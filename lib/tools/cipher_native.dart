import 'dart:ffi';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:preconnect/tools/platform_channels.dart';

@Native<
  Int32 Function(
    Uint32,
    Uint32,
    Uint32,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
    Pointer<Uint64>,
  )
>(symbol: 'CCCrypt', isLeaf: true)
external int _commonCrypt(
  int operation,
  int algorithm,
  int options,
  Pointer<Uint8> key,
  int keyLength,
  Pointer<Uint8> iv,
  Pointer<Uint8> input,
  int inputLength,
  Pointer<Uint8> output,
  int outputLength,
  Pointer<Uint64> written,
);

Future<Uint8List> systemCipher(
  Uint8List data, {
  required Uint8List key,
  required Uint8List iv,
  required bool encrypt,
}) async {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return (await const MethodChannel(
      PlatformChannels.cipher,
    ).invokeMethod<Uint8List>(encrypt ? 'encrypt' : 'decrypt', {
      'data': data,
      'key': key,
      'iv': iv,
    }))!;
  }
  final output = Uint8List(data.length + 16);
  final written = Uint64List(1);
  final status = _commonCrypt(
    encrypt ? 0 : 1,
    0,
    1,
    key.address,
    key.length,
    iv.address,
    data.address,
    data.length,
    output.address,
    output.length,
    written.address,
  );
  if (status != 0) throw StateError('CCCrypt $status');
  return Uint8List.sublistView(output, 0, written[0]);
}
