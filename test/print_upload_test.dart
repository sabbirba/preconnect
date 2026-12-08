import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:preconnect/tools/print_upload.dart';

class _FakeServer {
  final List<int> saved = <int>[];
  final List<String> calls = <String>[];
  int dropPutAt = -1;
  int finishes = 0;

  late final MockClient client = MockClient((request) async {
    calls.add('${request.method} ${request.headers['Upload-Offset'] ?? ''}');
    switch (request.method) {
      case 'GET':
        return http.Response(jsonEncode({'offset': saved.length}), 200);
      case 'PUT':
        final offset = int.parse(request.headers['Upload-Offset']!);
        if (offset == dropPutAt) {
          dropPutAt = -1;
          throw http.ClientException('Connection closed while sending');
        }
        if (offset != saved.length) {
          return http.Response(jsonEncode({'offset': saved.length}), 409);
        }
        saved.addAll(request.bodyBytes);
        return http.Response(jsonEncode({'offset': saved.length}), 200);
      default:
        finishes++;
        if ('${saved.length}' != request.headers['Upload-Length']) {
          return http.Response(jsonEncode({'offset': saved.length}), 409);
        }
        return http.Response(jsonEncode({'success': true, 'id': '7'}), 200);
    }
  });
}

Uint8List _body(int length) =>
    Uint8List.fromList(List<int>.generate(length, (i) => i % 251));

void main() {
  final uri = Uri.parse('https://api.test/print/upload/abc');

  test('upload ids are url safe and long enough for the server', () {
    final id = newPrintUploadId();
    expect(RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(id), isTrue);
  });

  test(
    'a dropped chunk resumes from the saved offset and finishes once',
    () async {
      final server = _FakeServer()..dropPutAt = printChunkBytes;
      final body = _body(printChunkBytes * 2 + 500);
      final response = await uploadPrintJob(
        client: server.client,
        uploadUri: uri,
        body: body,
        headers: const {'X-Control-File': 'Y29udHJvbA=='},
        resumeDelay: Duration.zero,
      );
      expect(response.statusCode, 200);
      expect(server.saved, body);
      expect(server.finishes, 1);
      expect(server.calls, [
        'PUT 0',
        'PUT $printChunkBytes',
        'GET ',
        'PUT $printChunkBytes',
        'PUT ${printChunkBytes * 2}',
        'POST ',
      ]);
    },
  );

  test('a refusal from the server is returned without resending', () async {
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode({'success': false, 'error': 'No active release relay'}),
        503,
      ),
    );
    final response = await uploadPrintJob(
      client: client,
      uploadUri: uri,
      body: _body(10),
      headers: const {},
    );
    expect(response.statusCode, 503);
  });

  test(
    'a connection that never comes back gives up after the stall time',
    () async {
      var attempts = 0;
      final client = MockClient((request) async {
        attempts++;
        throw http.ClientException('offline');
      });
      await expectLater(
        uploadPrintJob(
          client: client,
          uploadUri: uri,
          body: _body(10),
          headers: const {},
          stall: const Duration(milliseconds: 50),
          resumeDelay: const Duration(milliseconds: 10),
        ),
        throwsA(isA<http.ClientException>()),
      );
      expect(attempts, greaterThan(1));
    },
  );
}
