import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

const int printChunkBytes = 1024 * 1024;
const Duration printUploadStall = Duration(minutes: 2);
const Duration _requestTimeout = Duration(seconds: 60);
const Duration _resumeDelay = Duration(seconds: 1);

String newPrintUploadId([Random? random]) {
  final source = random ?? Random.secure();
  final bytes = List<int>.generate(24, (_) => source.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

int _offsetOf(http.Response response) =>
    ((jsonDecode(response.body) as Map)['offset'] as num).toInt();

Future<http.Response> uploadPrintJob({
  required http.Client client,
  required Uri uploadUri,
  required Uint8List body,
  required Map<String, String> headers,
  Duration stall = printUploadStall,
  Duration resumeDelay = _resumeDelay,
}) async {
  final length = '${body.length}';
  var offset = 0;
  var lastProgress = DateTime.now();
  var resync = false;
  while (true) {
    try {
      if (resync) {
        final status = await client.get(uploadUri).timeout(_requestTimeout);
        if (status.statusCode != 200) return status;
        offset = _offsetOf(status);
        resync = false;
      }
      while (offset < body.length) {
        final end = min(offset + printChunkBytes, body.length);
        final response = await client
            .put(
              uploadUri,
              headers: <String, String>{
                'Content-Type': 'application/octet-stream',
                'Upload-Offset': '$offset',
                'Upload-Length': length,
              },
              body: Uint8List.sublistView(body, offset, end),
            )
            .timeout(_requestTimeout);
        if (response.statusCode != 200 && response.statusCode != 409) {
          return response;
        }
        offset = _offsetOf(response);
        lastProgress = DateTime.now();
      }
      final finished = await client
          .post(
            uploadUri,
            headers: <String, String>{...headers, 'Upload-Length': length},
          )
          .timeout(_requestTimeout);
      if (finished.statusCode != 409 ||
          DateTime.now().difference(lastProgress) > stall) {
        return finished;
      }
      resync = true;
    } on Exception {
      if (DateTime.now().difference(lastProgress) > stall) rethrow;
      resync = true;
      await Future<void>.delayed(resumeDelay);
    }
  }
}
