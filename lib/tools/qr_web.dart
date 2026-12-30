import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:preconnect/tools/picker_web.dart';
import 'package:preconnect/tools/qr_reader.dart';
import 'package:web/web.dart' as web;

Future<String?> pickQrFromSystemImage() async {
  final picked = await pickSystemImage();
  if (picked == null) return null;

  final objectUrl = web.URL.createObjectURL(
    web.Blob([Uint8List.fromList(picked.bytes).toJS].toJS),
  );
  try {
    final image = web.HTMLImageElement()..src = objectUrl;
    await image.decode().toDart;
    final scale = min(1, 2000 / max(image.naturalWidth, image.naturalHeight));
    final width = (image.naturalWidth * scale).round();
    final height = (image.naturalHeight * scale).round();
    final canvas = web.HTMLCanvasElement()
      ..width = width
      ..height = height;
    final context = canvas.getContext('2d') as web.CanvasRenderingContext2D
      ..fillStyle = 'white'.toJS
      ..fillRect(0, 0, width, height)
      ..drawImage(image, 0, 0, width, height);
    final pixels = context.getImageData(0, 0, width, height).data.toDart;
    return readQrPixels(Uint8List.sublistView(pixels), width, height) ?? '';
  } finally {
    web.URL.revokeObjectURL(objectUrl);
  }
}
