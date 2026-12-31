import 'dart:typed_data';

import 'package:zxing2/qrcode.dart';

String? readQrPixels(Uint8List rgba, int width, int height) {
  final source = RGBLuminanceSource(width, height, Int32List.sublistView(rgba));
  for (final (binarizer, hint) in [
    (HybridBinarizer(source), DecodeHintType.tryHarder),
    (GlobalHistogramBinarizer(source), DecodeHintType.tryHarder),
    (GlobalHistogramBinarizer(source), DecodeHintType.pureBarcode),
  ]) {
    try {
      final text = QRCodeReader()
          .decode(BinaryBitmap(binarizer), hints: DecodeHints()..put(hint))
          .text
          .trim();
      if (text.isNotEmpty) return text;
    } on ReaderException {
      continue;
    } on Error {
      continue;
    }
  }
  return null;
}
