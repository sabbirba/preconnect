import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:chrome_extension/runtime.dart';
import 'package:chrome_extension/tabs.dart';
import 'package:preconnect/tools/runtime_web.dart';
import 'package:web/web.dart' as web;

Future<void> openPdfInBrowser({
  required Uint8List bytes,
  required String fileName,
}) async {
  const type = 'application/pdf';
  if (isSafariExtension() && web.window.navigator.maxTouchPoints > 0) {
    return _shareOrDownload(bytes.toJS, type, fileName);
  }
  final blob = _blob(bytes.toJS, type);
  if (await _openSafariTab(blob, fileName)) return;
  final objectUrl = _temporaryUrl(blob);
  if (web.window.open(objectUrl, '_blank') == null) {
    _download(objectUrl, fileName);
  }
}

Future<void> openImageInBrowser({
  required Uint8List bytes,
  required String fileName,
}) => _shareOrDownload(bytes.toJS, 'image/png', fileName);

Future<void> shareTextOrFile({
  required String text,
  required String subject,
  required String fileName,
}) => _shareOrDownload(
  text.toJS,
  'text/plain',
  fileName,
  title: subject,
  text: text,
);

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
    } catch (error) {
      if ('$error'.contains('AbortError')) return;
    }
  }
  if (text != null) {
    try {
      await navigator.clipboard.writeText(text).toDart;
    } catch (_) {}
  }
  final blob = _blob(part, type);
  if (await _openSafariTab(blob, fileName)) return;
  _download(_temporaryUrl(blob), fileName);
}

web.Blob _blob(JSAny part, String type) =>
    web.Blob([part].toJS, web.BlobPropertyBag(type: type));

String _temporaryUrl(web.Blob blob) {
  final objectUrl = web.URL.createObjectURL(blob);
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(objectUrl));
  return objectUrl;
}

void _download(String objectUrl, String fileName) {
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = objectUrl
    ..download = fileName;
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
}

Future<bool> _openSafariTab(web.Blob blob, String fileName) async {
  if (!isSafariExtension()) return false;
  final cache = await web.window.caches.open('file').toDart;
  await cache
      .put('https://preconnect.app/file'.toJS, web.Response(blob))
      .toDart;
  await chrome.tabs.create(
    CreateProperties(
      url: chrome.runtime.getURL('file.html?${Uri.encodeComponent(fileName)}'),
    ),
  );
  return true;
}
