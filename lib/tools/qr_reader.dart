import 'dart:typed_data';

import 'package:zxing2/qrcode.dart';

String? readQrPixels(Uint8List rgba, int width, int height) {
  final source = RGBLuminanceSource(width, height, Int32List.sublistView(rgba));
  final search = DecodeHints()..put(DecodeHintType.tryHarder);
  final pure = DecodeHints()..put(DecodeHintType.pureBarcode);
  for (final (binarizer, hints) in [
    (HybridBinarizer(source), search),
    (GlobalHistogramBinarizer(source), search),
    (GlobalHistogramBinarizer(source), pure),
  ]) {
    try {
      final text = QRCodeReader()
          .decode(BinaryBitmap(binarizer), hints: hints)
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
