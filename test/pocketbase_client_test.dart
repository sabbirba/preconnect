import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:preconnect/api/pocketbase_client.dart';

String _token(int exp) {
  String part(Map<String, dynamic> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'exp': exp})}.sig';
}

void main() {
  test('filter escapes values the same way as the SDK', () {
    final pb = PocketBase('https://pb.test');
    expect(
      pb.filter('a = {:s} && b = {:n} && c = {:b} && d = {:x} && e = {:m}', {
        's': 'it"s',
        'n': 3,
        'b': true,
        'x': null,
        'd': DateTime.utc(2026, 1, 2, 3, 4, 5),
      }),
      'a = "it\\"s" && b = 3 && c = true && d = null && e = {:m}',
    );
    expect(
      pb.filter('t > {:d}', {'d': DateTime.utc(2026, 1, 2, 3, 4, 5)}),
      't > "2026-01-02 03:04:05.000Z"',
    );
    expect(
      pb.filter('x = {:l}', {
        'l': ['a'],
      }),
      'x = "[\\"a\\"]"',
    );
  });

  test('record values cast like the SDK', () {
    final record = RecordModel.fromJson({
      'id': 'r1',
      'muted': 'false',
      'on': 1,
      'count': '7',
      'nested': {'name': 'N'},
    });
    expect(record.id, 'r1');
    expect(record.getBoolValue('muted'), isFalse);
    expect(record.getBoolValue('on'), isTrue);
    expect(record.getIntValue('count'), 7);
    expect(record.getStringValue('missing'), '');
    expect(record.getStringValue('nested.name'), 'N');
    expect(record.toJson()['id'], 'r1');
  });

  test('requests carry auth, query and paging like the SDK', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      final page = int.parse(request.url.queryParameters['page']!);
      final items = page == 1
          ? [
              {'id': 'a'},
              {'id': 'b'},
            ]
          : [
              {'id': 'c'},
            ];
      return http.Response(
        jsonEncode({'page': page, 'perPage': 2, 'items': items}),
        200,
      );
    });
    final token = _token(DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600);
    final records = await http.runWithClient(() async {
      final pb = PocketBase('https://pb.test/');
      pb.authStore.save(token, RecordModel.fromJson({'id': 'me'}));
      return pb
          .collection('chat_rooms')
          .getFullList(batch: 2, sort: '-active', filter: 'x = 1');
    }, () => client);
    expect(records.map((r) => r.id), ['a', 'b', 'c']);
    expect(requests, hasLength(2));
    final first = requests.first;
    expect(first.url.path, '/api/collections/chat_rooms/records');
    expect(first.url.queryParameters, {
      'page': '1',
      'perPage': '2',
      'filter': 'x = 1',
      'sort': '-active',
      'skipTotal': 'true',
    });
    expect(first.headers['Authorization'], token);
    expect(first.headers['Accept-Language'], 'en-US');
  });

  test('errors keep status and server message, 401 clears auth', () async {
    final client = MockClient(
      (request) async =>
          http.Response(jsonEncode({'message': 'Failed to create'}), 401),
    );
    final token = _token(DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600);
    await http.runWithClient(() async {
      final pb = PocketBase('https://pb.test');
      pb.authStore.save(token, null);
      await expectLater(
        pb.collection('chat_messages').create(body: {'text': 'hi'}),
        throwsA(
          isA<ClientException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having(
                (e) => e.response['message'],
                'message',
                'Failed to create',
              ),
        ),
      );
      expect(pb.authStore.token, isEmpty);
    }, () => client);
  });

  test('expired tokens are not sent', () async {
    String? auth;
    final client = MockClient((request) async {
      auth = request.headers['Authorization'];
      return http.Response('{}', 200);
    });
    await http.runWithClient(() async {
      final pb = PocketBase('https://pb.test');
      pb.authStore.save(_token(1), null);
      await pb.send('/api/chat/unread');
      expect(pb.authStore.token, isEmpty);
    }, () => client);
    expect(auth, isNull);
  });

  test('realtime messages parse like the SDK', () {
    final event = RecordSubscriptionEvent.fromJson(
      SseMessage(
        data: jsonEncode({
          'action': 'update',
          'record': {'id': 'm1', 'room': 'r1'},
        }),
      ).jsonData(),
    );
    expect(event.action, 'update');
    expect(event.record?.getStringValue('room'), 'r1');
    expect(SseMessage(data: 'plain').jsonData(), {'data': 'plain'});
    expect(SseMessage().jsonData(), isEmpty);
  });

  test('realtime connects, subscribes and delivers events', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final posted = <Map<String, dynamic>>[];
    final stream = Completer<HttpResponse>();
    final firstPost = Completer<void>();
    final emptied = Completer<void>();
    server.listen((request) async {
      if (request.method == 'GET' && request.uri.path == '/api/realtime') {
        final response = request.response
          ..bufferOutput = false
          ..headers.contentType = ContentType('text', 'event-stream');
        response.write(
          'id:client1\nevent:PB_CONNECT\ndata:{"clientId":"client1"}\n\n',
        );
        await response.flush();
        if (!stream.isCompleted) stream.complete(response);
        return;
      }
      if (request.method == 'POST' && request.uri.path == '/api/realtime') {
        posted.add(
          jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>,
        );
        request.response.statusCode = 204;
        await request.response.close();
        if (!firstPost.isCompleted) firstPost.complete();
        return;
      }
      request.response.statusCode = 404;
      await request.response.close();
    });
    final pb = PocketBase('http://127.0.0.1:${server.port}');
    final received = <RecordSubscriptionEvent>[];
    void listener(SseMessage message) =>
        received.add(RecordSubscriptionEvent.fromJson(message.jsonData()));
    final query = {
      'filter': pb.filter('room = {:room}', {'room': 'r1'}),
    };
    await pb.realtime.subscribe('chat_messages/*', listener, query: query);
    await firstPost.future;
    final key =
        'chat_messages/*?options=${Uri.encodeQueryComponent(jsonEncode({'query': query}))}';
    expect(posted.single, {
      'clientId': 'client1',
      'subscriptions': [key],
    });
    final response = await stream.future;
    response.write(
      'id:e1\nevent:$key\ndata:${jsonEncode({
        'action': 'create',
        'record': {'id': 'm1', 'room': 'r1'},
      })}\n\n',
    );
    await response.flush();
    for (var i = 0; i < 50 && received.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(received.single.action, 'create');
    expect(received.single.record?.id, 'm1');
    unawaited(
      pb.realtime
          .unsubscribe('chat_messages/*')
          .then((_) => emptied.complete()),
    );
    await emptied.future;
    expect(posted, hasLength(1));
    await response.close().catchError((_) {});
    await server.close(force: true);
  });
}
