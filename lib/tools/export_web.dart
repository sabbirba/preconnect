import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<void> openImageInBrowser({
  required Uint8List bytes,
  required String fileName,
}) => _shareOrDownload(bytes.toJS, 'image/png', fileName);

Future<void> shareTextOrFile({
  required String text,
  required String subject,
  required String fileName,
}) async {
  try {
    await web.window.navigator.clipboard.writeText(text).toDart;
  } catch (_) {}
  await _shareOrDownload(
    text.toJS,
    'text/plain',
    fileName,
    title: subject,
    text: text,
  );
}

Future<void> _shareOrDownload(
  JSAny part,
  String type,
  String fileName, {
  String? title,
  String? text,
}) async {
  final navigator = web.window.navigator;
  final shareData = web.ShareData(
    files: [
      web.File([part].toJS, fileName, web.FilePropertyBag(type: type)),
    ].toJS,
  );
  if (title != null) shareData.title = title;
  if (text != null) shareData.text = text;
  if (navigator.canShare(shareData)) {
    try {
      await navigator.share(shareData).toDart;
      return;
    } catch (_) {}
  }
  final objectUrl = web.URL.createObjectURL(
    web.Blob([part].toJS, web.BlobPropertyBag(type: type)),
  );
  try {
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = objectUrl
      ..download = fileName;
    web.document.body?.appendChild(anchor);
    anchor.click();
    web.document.body?.removeChild(anchor);
  } finally {
    web.URL.revokeObjectURL(objectUrl);
  }
}
