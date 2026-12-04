import 'dart:typed_data';

import 'package:image/image.dart' as img;

class JpegPixels {
  const JpegPixels(this.width, this.height, this.rgba, this.quality);

  final int width;
  final int height;
  final Uint8List rgba;
  final int quality;
}

Uint8List encodeJpegPixels(JpegPixels pixels) => img.encodeJpg(
  img.Image.fromBytes(
    width: pixels.width,
    height: pixels.height,
    bytes: pixels.rgba.buffer,
    bytesOffset: pixels.rgba.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  ),
  quality: pixels.quality,
);
