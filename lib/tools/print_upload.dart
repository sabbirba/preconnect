import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipEncoder;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

const int printChunkMin = 32 * 1024;
const int printChunkMax = 8 * 1024 * 1024;
const Duration printChunkTarget = Duration(seconds: 8);
const Duration printUploadStall = Duration(minutes: 5);
const Duration _requestFloor = Duration(seconds: 30);
const Duration _retryCap = Duration(seconds: 15);

String newPrintUploadId([Random? random]) {
  final source = random ?? Random.secure();
  final bytes = List<int>.generate(24, (_) => source.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

Future<Uint8List> gzipPrintParts(List<Uint8List> parts) =>
    compute(_gzipParts, parts);

Uint8List _gzipParts(List<Uint8List> parts) {
  final out = BytesBuilder(copy: false);
  if (kIsWeb) {
    parts.forEach(out.add);
    return GZipEncoder().encodeBytes(out.takeBytes(), level: 1);
  }
  final input = GZipCodec(level: 1).encoder.startChunkedConversion(
    ChunkedConversionSink<List<int>>.withCallback(
      (chunks) => chunks.forEach(out.add),
    ),
  );
  parts.forEach(input.add);
  input.close();
  return out.takeBytes();
}

int _offsetOf(http.Response response) =>
    ((jsonDecode(response.body) as Map)['offset'] as num).toInt();

Duration _putTimeout(int bytes, double? bytesPerSecond) {
  final seconds = bytes / max(1024.0, (bytesPerSecond ?? 0) / 4);
  final expected = Duration(microseconds: (seconds * 1e6).round());
  return expected > _requestFloor ? expected : _requestFloor;
}

Future<http.Response> _send(
  http.Client client,
  String method,
  Uri uri,
  Duration timeout, {
  Map<String, String> headers = const <String, String>{},
  Uint8List? body,
}) async {
  final abort = Completer<void>();
  final timer = Timer(timeout, abort.complete);
  final request = http.AbortableRequest(method, uri, abortTrigger: abort.future)
    ..headers.addAll(headers);
  if (body != null) request.bodyBytes = body;
  final result = Future.sync(
    () => client.send(request).then(http.Response.fromStream),
  )..ignore();
  try {
    return await Future.any([
      result,
      abort.future.then<http.Response>(
        (_) => throw TimeoutException('Upload request timed out', timeout),
      ),
    ]);
  } finally {
    timer.cancel();
  }
}

Future<http.Response?> uploadPrintJob({
  required http.Client client,
  required Uri uploadUri,
  required Uint8List body,
  required Map<String, String> headers,
  Future<bool>? commit,
  void Function(int sent, int total)? onProgress,
  Duration stall = printUploadStall,
  Duration resumeDelay = const Duration(seconds: 1),
  DateTime Function() now = DateTime.now,
}) async {
  var aborted = false;
  unawaited(commit?.then((go) => aborted = !go));
  await Future<void>.value();
  final total = body.length;
  final length = '$total';
  void report(int sent) {
    if (!aborted) onProgress?.call(sent, total);
  }

  var offset = 0;
  var chunk = printChunkMin;
  double? rate;
  var lastProgress = now();
  var resync = false;
  var retry = resumeDelay;
  report(0);
  while (true) {
    if (aborted) return null;
    try {
      if (resync) {
        final status = await _send(client, 'GET', uploadUri, _requestFloor);
        if (status.statusCode != 200) return status;
        offset = _offsetOf(status);
        report(offset);
        resync = false;
        retry = resumeDelay;
      }
      while (offset < total) {
        if (aborted) return null;
        final end = min(offset + chunk, total);
        final size = end - offset;
        final started = now();
        final response = await _send(
          client,
          'PUT',
          uploadUri,
          _putTimeout(size, rate),
          headers: <String, String>{
            'Content-Type': 'application/octet-stream',
            'Upload-Offset': '$offset',
            'Upload-Length': length,
          },
          body: Uint8List.sublistView(body, offset, end),
        );
        if (response.statusCode != 200 && response.statusCode != 409) {
          return response;
        }
        final micros = now().difference(started).inMicroseconds;
        if (response.statusCode == 200 && micros > 0) {
          final measured = size * 1e6 / micros;
          rate = rate == null ? measured : (rate + measured) / 2;
          chunk = (rate * printChunkTarget.inSeconds).round().clamp(
            printChunkMin,
            printChunkMax,
          );
        }
        offset = _offsetOf(response);
        lastProgress = now();
        retry = resumeDelay;
        report(offset);
      }
      if (commit != null && !await commit) return null;
      final finished = await _send(
        client,
        'POST',
        uploadUri,
        _requestFloor * 2,
        headers: <String, String>{...headers, 'Upload-Length': length},
      );
      if (finished.statusCode != 409 ||
          now().difference(lastProgress) > stall) {
        return finished;
      }
      resync = true;
    } on Exception {
      if (now().difference(lastProgress) > stall) rethrow;
      chunk = max(printChunkMin, chunk ~/ 2);
      resync = true;
      await Future<void>.delayed(retry);
      retry = retry * 2 > _retryCap ? _retryCap : retry * 2;
    }
  }
}
