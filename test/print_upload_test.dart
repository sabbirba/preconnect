import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:preconnect/tools/print_upload.dart';

class _Outage {
  const _Outage(this.start, this.length, {this.down = false});

  final Duration start;
  final Duration length;
  final bool down;

  Duration get end => start + length;
}

class _Link {
  _Link({
    required this.bytesPerSecond,
    required this.latency,
    required this.outages,
    required this.now,
  }) : _start = now();

  final double bytesPerSecond;
  final Duration latency;
  final List<_Outage> outages;
  final DateTime Function() now;
  final DateTime _start;

  Duration get _t => now().difference(_start);

  _Outage? _current() {
    final t = _t;
    for (final outage in outages) {
      if (t >= outage.start && t < outage.end) return outage;
    }
    return null;
  }

  Duration? _untilNext() {
    final t = _t;
    Duration? best;
    for (final outage in outages) {
      if (outage.start > t && (best == null || outage.start - t < best)) {
        best = outage.start - t;
      }
    }
    return best;
  }

  Future<void> carry(int bytes) async {
    var left = bytes.toDouble();
    var latencyLeft = latency;
    while (true) {
      final outage = _current();
      if (outage != null) {
        if (outage.down) {
          throw http.ClientException('Network is unreachable');
        }
        await Future<void>.delayed(outage.end - _t);
        continue;
      }
      final need =
          latencyLeft +
          Duration(microseconds: (left / bytesPerSecond * 1e6).ceil());
      if (need == Duration.zero) return;
      final next = _untilNext();
      if (next == null || need <= next) {
        await Future<void>.delayed(need);
        return;
      }
      await Future<void>.delayed(next);
      var spent = next;
      if (spent >= latencyLeft) {
        spent -= latencyLeft;
        latencyLeft = Duration.zero;
        left = (left - bytesPerSecond * spent.inMicroseconds / 1e6).clamp(
          0,
          double.infinity,
        );
      } else {
        latencyLeft -= spent;
      }
    }
  }
}

class _FakeServer {
  _FakeServer({this.link});

  final _Link? link;
  bool _committed = false;
  final BytesBuilder saved = BytesBuilder(copy: false);
  final List<String> calls = <String>[];
  final List<int> putSizes = <int>[];
  int dropPutAt = -1;
  int finishes = 0;

  Future<void> _wait(int bytes) => link?.carry(bytes) ?? Future<void>.value();

  late final MockClient client = MockClient((request) async {
    calls.add('${request.method} ${request.headers['Upload-Offset'] ?? ''}');
    switch (request.method) {
      case 'GET':
        await _wait(0);
        return http.Response(jsonEncode({'offset': saved.length}), 200);
      case 'PUT':
        final offset = int.parse(request.headers['Upload-Offset']!);
        final body = request.bodyBytes;
        await _wait(body.length);
        if (offset == dropPutAt) {
          dropPutAt = -1;
          throw http.ClientException('Connection closed while sending');
        }
        if (offset != saved.length) {
          return http.Response(jsonEncode({'offset': saved.length}), 409);
        }
        putSizes.add(body.length);
        saved.add(body);
        return http.Response(jsonEncode({'offset': saved.length}), 200);
      default:
        await _wait(0);
        if (_committed) {
          return http.Response(jsonEncode({'success': true, 'id': '7'}), 200);
        }
        if ('${saved.length}' != request.headers['Upload-Length']) {
          return http.Response(jsonEncode({'offset': saved.length}), 409);
        }
        _committed = true;
        finishes++;
        return http.Response(jsonEncode({'success': true, 'id': '7'}), 200);
    }
  });
}

Uint8List _body(int length) {
  final body = Uint8List(length);
  for (var i = 0; i < length; i++) {
    body[i] = i % 251;
  }
  return body;
}

class _Run {
  _Run(this.server, this.took, this.total);

  final _FakeServer server;
  final Duration? took;
  final int total;
}

_Run _upload({
  required double bytesPerSecond,
  required Duration latency,
  List<_Outage> outages = const <_Outage>[],
  int megabytes = 100,
  Duration budget = const Duration(hours: 12),
}) {
  final body = _body(megabytes * 1024 * 1024);
  final progress = <int>[];
  late _FakeServer server;
  http.Response? response;
  Duration? took;
  fakeAsync((fake) {
    final clock = fake.getClock(DateTime(2026, 12, 14));
    server = _FakeServer(
      link: _Link(
        bytesPerSecond: bytesPerSecond,
        latency: latency,
        outages: outages,
        now: clock.now,
      ),
    );
    uploadPrintJob(
      client: server.client,
      uploadUri: Uri.parse('https://api.test/print/upload/abc'),
      body: body,
      headers: const {},
      onProgress: (sent, total) => progress.add(sent),
      now: clock.now,
    ).then((value) {
      response = value;
      took = fake.elapsed;
    });
    fake.elapse(budget);
  });
  expect(response?.statusCode, 200);
  expect(server.finishes, 1);
  expect(server.saved.length, body.length);
  expect(server.saved.toBytes(), body);
  expect(progress.first, 0);
  expect(progress.last, body.length);
  for (var i = 1; i < progress.length; i++) {
    expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
  }
  return _Run(server, took, body.length);
}

int _resyncs(_Run run) =>
    run.server.calls.where((c) => c.startsWith('GET')).length;

Duration _ideal(_Run run, double bytesPerSecond) =>
    Duration(microseconds: (run.total / bytesPerSecond * 1e6).round());

List<_Outage> _flaky2g() => [
  for (var cycle = 0; cycle < 40; cycle++) ...[
    _Outage(Duration(minutes: cycle * 10 + 2), const Duration(seconds: 20)),
    _Outage(Duration(minutes: cycle * 10 + 5), const Duration(seconds: 45)),
    _Outage(
      Duration(minutes: cycle * 10 + 8),
      const Duration(seconds: 90),
      down: true,
    ),
  ],
  const _Outage(
    Duration(minutes: 61),
    Duration(minutes: 4, seconds: 30),
    down: true,
  ),
];

const List<_Outage> _flaky5g = [
  _Outage(Duration(seconds: 1), Duration(seconds: 2)),
  _Outage(Duration(seconds: 4), Duration(seconds: 3), down: true),
  _Outage(Duration(seconds: 6), Duration(seconds: 40)),
  _Outage(Duration(seconds: 50), Duration(seconds: 20), down: true),
  _Outage(Duration(seconds: 75), Duration(seconds: 1)),
  _Outage(Duration(seconds: 77), Duration(seconds: 1), down: true),
];

Duration _outageTime(List<_Outage> outages, Duration within) => outages
    .where((o) => o.start < within)
    .fold(Duration.zero, (sum, o) => sum + o.length);

void main() {
  final uri = Uri.parse('https://api.test/print/upload/abc');

  test('upload ids are url safe and long enough for the server', () {
    final id = newPrintUploadId();
    expect(RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(id), isTrue);
  });

  test(
    'a dropped chunk resumes from the saved offset and finishes once',
    () async {
      final server = _FakeServer()..dropPutAt = printChunkMin;
      final body = _body(printChunkMin * 2 + 500);
      final response = await uploadPrintJob(
        client: server.client,
        uploadUri: uri,
        body: body,
        headers: const {'X-Control-File': 'Y29udHJvbA=='},
        resumeDelay: Duration.zero,
      );
      expect(response!.statusCode, 200);
      expect(server.saved.toBytes(), body);
      expect(server.finishes, 1);
      expect(server.calls.first, 'PUT 0');
      expect(server.calls, contains('PUT $printChunkMin'));
      expect(server.calls, contains('GET '));
      expect(server.calls.last, 'POST ');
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
    expect(response!.statusCode, 503);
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

  test('nothing is queued when the printer was reached directly', () async {
    final server = _FakeServer();
    final response = await uploadPrintJob(
      client: server.client,
      uploadUri: uri,
      body: _body(1000),
      headers: const {},
      commit: Future<bool>.value(false),
    );
    expect(response, isNull);
    expect(server.calls, isEmpty);
  });

  test('the job is queued only after the direct attempt has failed', () async {
    final server = _FakeServer();
    final decision = Completer<bool>();
    var done = false;
    final upload = uploadPrintJob(
      client: server.client,
      uploadUri: uri,
      body: _body(1000),
      headers: const {},
      commit: decision.future,
    ).whenComplete(() => done = true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(server.saved.length, 1000);
    expect(server.finishes, 0);
    expect(done, isFalse);
    decision.complete(true);
    final response = await upload;
    expect(response!.statusCode, 200);
    expect(server.finishes, 1);
  });

  test(
    'gzip off the main thread matches one gzip of the joined parts',
    () async {
      final parts = [
        Uint8List.fromList(utf8.encode('@PJL ENTER LANGUAGE = PDF\r\n')),
        _body(300000),
        Uint8List.fromList(utf8.encode('\x1B%-12345X')),
      ];
      final packed = await gzipPrintParts(parts);
      expect(gzip.decode(packed), [for (final part in parts) ...part]);
    },
  );

  group('network conditions with a 100 MB file', () {
    const fiveG = 12.0 * 1024 * 1024;
    const twoG = 15.0 * 1024;

    test('5G stays close to the line speed with few requests', () {
      final run = _upload(
        bytesPerSecond: fiveG,
        latency: const Duration(milliseconds: 15),
      );
      final ideal = _ideal(run, fiveG);
      expect(run.took!, lessThan(ideal * 1.2));
      expect(run.server.putSizes, contains(printChunkMax));
      expect(
        run.server.calls.where((c) => c.startsWith('PUT')).length,
        lessThan(25),
      );
      printOnFailure('5G took ${run.took} ideal $ideal');
    });

    test('5G that pauses and drops out still finishes once', () {
      final run = _upload(
        bytesPerSecond: fiveG,
        latency: const Duration(milliseconds: 15),
        outages: _flaky5g,
        budget: const Duration(hours: 1),
      );
      final ideal = _ideal(run, fiveG);
      final lost = _outageTime(_flaky5g, run.took!);
      expect(
        run.took!,
        lessThan(ideal * 1.3 + lost + const Duration(minutes: 2)),
      );
      expect(_resyncs(run), lessThan(20));
      printOnFailure('flaky 5G took ${run.took} ideal $ideal outages $lost');
    });

    test('2G gets the whole file through', () {
      final run = _upload(
        bytesPerSecond: twoG,
        latency: const Duration(milliseconds: 800),
      );
      final ideal = _ideal(run, twoG);
      expect(run.took!, lessThan(ideal * 1.15));
      printOnFailure('2G took ${run.took} ideal $ideal');
    });

    test('2G that keeps pausing and dropping out still finishes once', () {
      final outages = _flaky2g();
      final run = _upload(
        bytesPerSecond: twoG,
        latency: const Duration(milliseconds: 800),
        outages: outages,
        budget: const Duration(hours: 24),
      );
      final ideal = _ideal(run, twoG);
      final lost = _outageTime(outages, run.took!);
      expect(
        run.took!,
        lessThan(ideal * 1.3 + lost + const Duration(minutes: 10)),
      );
      expect(_resyncs(run), lessThan(300));
      printOnFailure('flaky 2G took ${run.took} ideal $ideal outages $lost');
    });
  });
}
