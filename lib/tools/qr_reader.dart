import 'dart:typed_data';

import 'package:zxing2/qrcode.dart';

String? readQrPixels(Uint8List rgba, int width, int height) {
  final source = RGBLuminanceSource(width, height, Int32List.sublistView(rgba));
  final hints = DecodeHints()..put(DecodeHintType.tryHarder);
  for (final binarizer in [
    HybridBinarizer(source),
    GlobalHistogramBinarizer(source),
  ]) {
    try {
      final text = QRCodeReader()
          .decode(BinaryBitmap(binarizer), hints: hints)
          .text
          .trim();
      if (text.isNotEmpty) return text;
    } on ReaderException {
      continue;
    }
  }
  return null;
}
