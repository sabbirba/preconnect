import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:preconnect/tools/jpeg_encoder.dart';
import 'package:preconnect/tools/photo_print.dart';

const int chatImageMaxSide = 1280;
const int chatImageQuality = 75;
const int chatImageMaxBytes = 600 * 1024;

const FormatException _unsupported = FormatException(
  'This file is not a supported image.',
);

bool _startsWith(Uint8List bytes, List<int> signature, [int offset = 0]) {
  if (bytes.length < offset + signature.length) return false;
  for (var i = 0; i < signature.length; i++) {
    if (bytes[offset + i] != signature[i]) return false;
  }
  return true;
}

bool _isSupported(Uint8List bytes) =>
    _startsWith(bytes, const [0xFF, 0xD8]) ||
    _startsWith(bytes, const [0x89, 0x50, 0x4E, 0x47]) ||
    _startsWith(bytes, const [0x57, 0x45, 0x42, 0x50], 8);

Future<Uint8List> compressChatImage(Uint8List bytes) async {
  if (!_isSupported(bytes)) throw _unsupported;
  final photo = await UprightPhoto.read(bytes);
  if (photo == null) throw _unsupported;
  try {
    final longest = math.max(photo.width, photo.height);
    var side = chatImageMaxSide;
    var quality = chatImageQuality;
    Future<JpegPixels> render() async {
      final scale = math.min(1.0, side / longest);
      final width = math.max(1, (photo.width * scale).round());
      final height = math.max(1, (photo.height * scale).round());
      return JpegPixels(
        width,
        height,
        await photo.pixels(width, height, scale),
        quality,
      );
    }

    var pixels = await render();
    var encoded = await compute(encodeJpegPixels, pixels);
    while (encoded.length > chatImageMaxBytes) {
      if (quality > 45) {
        quality -= 10;
        pixels = JpegPixels(pixels.width, pixels.height, pixels.rgba, quality);
      } else {
        side = (side * 0.8).round();
        pixels = await render();
      }
      encoded = await compute(encodeJpegPixels, pixels);
    }
    return encoded;
  } finally {
    photo.dispose();
  }
}
