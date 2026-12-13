import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:http/http.dart' as http;
import 'package:preconnect/tools/sse_client.dart';

final RegExp _placeholderPattern = RegExp(r'\{\:([\w\-\.]+)\}');

typedef SubscriptionFunc = void Function(SseMessage e);
typedef UnsubscribeFunc = Future<void> Function();

class ClientException implements Exception {
  ClientException({
    this.url,
    this.isAbort = false,
    this.statusCode = 0,
    this.response = const {},
    this.originalError,
  });

  final Uri? url;
  final bool isAbort;
  final int statusCode;
  final Map<String, dynamic> response;
  final dynamic originalError;

  @override
  String toString() {
    final errorData = <String, dynamic>{
      'url': url,
      'isAbort': isAbort,
      'statusCode': statusCode,
      'response': response,
      'originalError': originalError,
    };
    return 'ClientException: $errorData';
  }
}

class RecordModel {
  RecordModel([Map<String, dynamic>? data]) : data = data ?? {};

  static RecordModel fromJson(Map<String, dynamic> json) => RecordModel(json);

  Map<String, dynamic> data;

  String get id => getStringValue('id');

  String get collectionId => getStringValue('collectionId');

  String get collectionName => getStringValue('collectionName');

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(data);

  String getStringValue(String fieldNameOrPath, [String? defaultValue]) {
    final value = _extract(fieldNameOrPath, defaultValue);
    if (value == null) return '';
    return value is String ? value : value.toString();
  }

  bool getBoolValue(String fieldNameOrPath, [bool? defaultValue]) {
    final value = _extract(fieldNameOrPath, defaultValue);
    if (value == null) return false;
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      return !const <String>['', 'false', '0'].contains(value.toLowerCase());
    }
    if (value is Iterable) return value.isNotEmpty;
    if (value is Map) return value.isNotEmpty;
    return false;
  }

  int getIntValue(String fieldNameOrPath, [int? defaultValue]) {
    final value = _extract(fieldNameOrPath, defaultValue);
    if (value == null) return 0;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    if (value is bool) return value ? 1 : 0;
    if (value is Iterable) return value.length;
    if (value is Map) return value.length;
    return 0;
  }

  dynamic _extract(String path, dynamic defaultValue) {
    dynamic result = data;
    for (final part in path.split('.')) {
      if (result is Iterable) {
        result = <String, dynamic>{
          for (var i = 0; i < result.length; i++)
            i.toString(): result.elementAt(i),
        };
      }
      if (result is! Map || !result.containsKey(part)) return defaultValue;
      result = result[part];
    }
    return result;
  }

  @override
  String toString() => jsonEncode(data);
}

class ResultList<M> {
  ResultList({
    this.page = 0,
    this.perPage = 0,
    this.totalItems = 0,
    this.totalPages = 0,
    this.items = const [],
  });

  int page;
  int perPage;
  int totalItems;
  int totalPages;
  List<M> items;
}

class RecordSubscriptionEvent {
  RecordSubscriptionEvent({this.action = '', this.record});

  static RecordSubscriptionEvent fromJson(Map<String, dynamic> json) =>
      RecordSubscriptionEvent(
        action: json['action'] as String? ?? '',
        record: json['record'] == null
            ? null
            : RecordModel.fromJson(json['record'] as Map<String, dynamic>),
      );

  String action;
  RecordModel? record;
}

class SseMessage {
  SseMessage({this.event = 'message', this.data = ''});

  final String event;
  final String data;

  Map<String, dynamic> jsonData() {
    if (data.isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        return decoded is Map<String, dynamic> ? decoded : {'data': decoded};
      } catch (_) {}
      return {'data': data};
    }
    return {};
  }
}

class AuthStore {
  String _token = '';
  RecordModel? _record;

  String get token => _token;

  RecordModel? get record => _record;

  bool get isValid {
    final parts = token.split('.');
    if (parts.length != 3) return false;
    final tokenPart = base64.normalize(parts[1]);
    final data =
        jsonDecode(utf8.decode(base64Decode(tokenPart)))
            as Map<String, dynamic>;
    final exp = data['exp'] is int
        ? data['exp'] as int
        : (int.tryParse(data['exp'].toString()) ?? 0);
    return exp > (DateTime.now().millisecondsSinceEpoch / 1000);
  }

  void save(String newToken, RecordModel? newRecord) {
    _token = newToken;
    _record = newRecord;
  }

  void clear() {
    _token = '';
    _record = null;
  }
}

class PocketBase {
  PocketBase(this.baseURL, {http.Client? client}) : _sharedHTTPClient = client {
    files = FileService._(this);
    realtime = RealtimeService._(this);
  }

  String baseURL;
  final String lang = 'en-US';
  final AuthStore authStore = AuthStore();
  late final FileService files;
  late final RealtimeService realtime;
  final http.Client Function() httpClientFactory = http.Client.new;
  final Map<String, RecordService> _recordServices = {};
  final http.Client? _sharedHTTPClient;

  RecordService collection(String collectionIdOrName) =>
      _recordServices.putIfAbsent(
        collectionIdOrName,
        () => RecordService._(this, collectionIdOrName),
      );

  String filter(String expr, [Map<String, dynamic> params = const {}]) {
    if (params.isEmpty) return expr;
    String stringify(dynamic value) {
      if (value == null || value is num || value is bool) {
        return value.toString();
      }
      if (value is DateTime) {
        return jsonEncode(
          value.toUtc().toIso8601String().replaceFirst('T', ' '),
        );
      }
      if (value is String) return jsonEncode(value);
      final stringified = jsonEncode(value);
      if (stringified.startsWith('[') || stringified.startsWith('{')) {
        return jsonEncode(stringified);
      }
      return stringified;
    }

    return expr.replaceAllMapped(_placeholderPattern, (match) {
      final key = match.group(1);
      return params.containsKey(key) ? stringify(params[key]) : match[0]!;
    });
  }

  Uri buildURL(String path, [Map<String, dynamic> queryParameters = const {}]) {
    var url = baseURL + (baseURL.endsWith('/') ? '' : '/');
    if (path.isNotEmpty) {
      url += path.startsWith('/') ? path.substring(1) : path;
    }
    final query = _normalizeQueryParameters(queryParameters);
    return Uri.parse(
      url,
    ).replace(queryParameters: query.isNotEmpty ? query : null);
  }

  Future<T> send<T extends dynamic>(
    String path, {
    String method = 'GET',
    Map<String, String> headers = const {},
    Map<String, dynamic> query = const {},
    Map<String, dynamic> body = const {},
    List<http.MultipartFile> files = const [],
  }) async {
    final url = buildURL(path, query);
    final http.BaseRequest request;
    if (files.isEmpty) {
      final jsonRequest = http.Request(method, url);
      if (body.isNotEmpty) jsonRequest.body = jsonEncode(body);
      if (headers.isNotEmpty) jsonRequest.headers.addAll(headers);
      if (!headers.containsKey('Content-Type')) {
        jsonRequest.headers['Content-Type'] = 'application/json';
      }
      request = jsonRequest;
    } else {
      request = http.MultipartRequest(method, url)
        ..files.addAll(files)
        ..headers.addAll(headers)
        ..fields['@jsonPayload'] = jsonEncode(body);
    }
    if (!headers.containsKey('Authorization')) {
      if (authStore.isValid) {
        request.headers['Authorization'] = authStore.token;
      } else if (authStore.token.isNotEmpty) {
        authStore.clear();
      }
    }
    if (!headers.containsKey('Accept-Language')) {
      request.headers['Accept-Language'] = lang;
    }
    if (kIsWeb) request.persistentConnection = false;
    final requestClient = _sharedHTTPClient ?? httpClientFactory();
    try {
      final response = await requestClient.send(request);
      final responseStr = await response.stream.bytesToString();
      dynamic responseData;
      try {
        responseData = responseStr.isNotEmpty ? jsonDecode(responseStr) : null;
      } catch (_) {
        responseData = responseStr;
      }
      if (response.statusCode >= 400) {
        throw ClientException(
          url: url,
          statusCode: response.statusCode,
          response: responseData is Map<String, dynamic> ? responseData : {},
        );
      }
      return responseData as T;
    } catch (e) {
      if (e is ClientException) {
        if (e.statusCode == 401) authStore.clear();
        rethrow;
      }
      if (e is http.ClientException) {
        throw ClientException(url: e.uri, originalError: e, isAbort: true);
      }
      throw ClientException(url: url, originalError: e);
    } finally {
      if (_sharedHTTPClient == null) requestClient.close();
    }
  }

  Map<String, dynamic> _normalizeQueryParameters(
    Map<String, dynamic> parameters,
  ) {
    final result = <String, dynamic>{};
    parameters.forEach((key, value) {
      final normalizedValue = <String>[];
      final values = value is Iterable ? value : [value];
      for (final v in values) {
        if (v == null) continue;
        normalizedValue.add(v.toString());
      }
      if (normalizedValue.isNotEmpty) result[key] = normalizedValue;
    });
    return result;
  }
}

class FileService {
  FileService._(this._client);

  final PocketBase _client;

  Future<String> getToken() => _client
      .send<Map<String, dynamic>>('/api/files/token', method: 'POST')
      .then((data) => data['token'] as String);
}

class RecordService {
  RecordService._(this._client, this._collectionIdOrName);

  final PocketBase _client;
  final String _collectionIdOrName;

  String get _path =>
      '/api/collections/${Uri.encodeComponent(_collectionIdOrName)}/records';

  Future<List<RecordModel>> getFullList({
    int batch = 1000,
    String? expand,
    String? filter,
    String? sort,
    String? fields,
  }) async {
    final result = <RecordModel>[];
    for (var page = 1; ; page++) {
      final list = await getList(
        skipTotal: true,
        page: page,
        perPage: batch,
        filter: filter,
        sort: sort,
        fields: fields,
        expand: expand,
      );
      result.addAll(list.items);
      if (list.items.length != list.perPage) return result;
    }
  }

  Future<ResultList<RecordModel>> getList({
    int page = 1,
    int perPage = 30,
    bool skipTotal = false,
    String? expand,
    String? filter,
    String? sort,
    String? fields,
  }) async {
    final data = await _client.send<Map<String, dynamic>>(
      _path,
      query: <String, dynamic>{
        'page': page,
        'perPage': perPage,
        'filter': filter,
        'sort': sort,
        'expand': expand,
        'fields': fields,
        'skipTotal': skipTotal,
      },
    );
    return ResultList<RecordModel>(
      page: (data['page'] as num?)?.toInt() ?? 0,
      perPage: (data['perPage'] as num?)?.toInt() ?? 0,
      totalItems: (data['totalItems'] as num?)?.toInt() ?? 0,
      totalPages: (data['totalPages'] as num?)?.toInt() ?? 0,
      items:
          (data['items'] as List<dynamic>?)
              ?.map(
                (item) => RecordModel.fromJson(item as Map<String, dynamic>),
              )
              .toList() ??
          const [],
    );
  }

  Future<RecordModel> getOne(
    String id, {
    String? expand,
    String? fields,
  }) async {
    if (id.isEmpty) {
      throw ClientException(
        url: _client.buildURL('$_path/'),
        statusCode: 404,
        response: <String, dynamic>{
          'code': 404,
          'message': 'Missing required record id.',
          'data': <String, dynamic>{},
        },
      );
    }
    return RecordModel.fromJson(
      await _client.send<Map<String, dynamic>>(
        '$_path/${Uri.encodeComponent(id)}',
        query: <String, dynamic>{'expand': expand, 'fields': fields},
      ),
    );
  }

  Future<RecordModel> getFirstListItem(
    String filter, {
    String? expand,
    String? fields,
  }) async {
    final result = await getList(
      perPage: 1,
      skipTotal: true,
      filter: filter,
      expand: expand,
      fields: fields,
    );
    if (result.items.isEmpty) {
      throw ClientException(
        statusCode: 404,
        response: <String, dynamic>{
          'code': 404,
          'message': "The requested resource wasn't found.",
          'data': <String, dynamic>{},
        },
      );
    }
    return result.items.first;
  }

  Future<RecordModel> create({
    Map<String, dynamic> body = const {},
    List<http.MultipartFile> files = const [],
    String? expand,
    String? fields,
  }) async => RecordModel.fromJson(
    await _client.send<Map<String, dynamic>>(
      _path,
      method: 'POST',
      body: body,
      query: <String, dynamic>{'expand': expand, 'fields': fields},
      files: files,
    ),
  );

  Future<RecordModel> update(
    String id, {
    Map<String, dynamic> body = const {},
    List<http.MultipartFile> files = const [],
    String? expand,
    String? fields,
  }) async => RecordModel.fromJson(
    await _client.send<Map<String, dynamic>>(
      '$_path/${Uri.encodeComponent(id)}',
      method: 'PATCH',
      body: body,
      query: <String, dynamic>{'expand': expand, 'fields': fields},
      files: files,
    ),
  );

  Future<void> delete(String id) async {
    await _client.send('$_path/${Uri.encodeComponent(id)}', method: 'DELETE');
    final record = _client.authStore.record;
    if (record != null &&
        record.id == id &&
        [
          record.collectionId,
          record.collectionName,
        ].contains(_collectionIdOrName)) {
      _client.authStore.clear();
    }
  }
}

class RealtimeService {
  RealtimeService._(this._client);

  final PocketBase _client;
  final Map<String, List<SubscriptionFunc>> _subscriptions = {};
  late final SseClient _sse = SseClient(
    name: 'chat',
    request: () async => http.Request('GET', _client.buildURL('/api/realtime')),
    onEvent: _onEvent,
    persist: () => true,
    silence: const Duration(seconds: 315),
    minDelay: const Duration(milliseconds: 200),
    maxDelay: const Duration(seconds: 5),
  );
  String _clientId = '';
  List<String> _sentTopics = const [];
  Completer<void>? _connected;
  Future<void> _queue = Future<void>.value();

  Future<UnsubscribeFunc> subscribe(
    String topic,
    SubscriptionFunc listener, {
    Map<String, dynamic> query = const {},
  }) async {
    var key = topic;
    if (query.isNotEmpty) {
      final encoded =
          'options=${Uri.encodeQueryComponent(jsonEncode({'query': query}))}';
      key += (key.contains('?') ? '&' : '?') + encoded;
    }
    _subscriptions.putIfAbsent(key, () => []).add(listener);
    await _sync();
    return () => unsubscribeByTopicAndListener(topic, listener);
  }

  Future<void> unsubscribe([String topic = '']) {
    if (topic.isEmpty) {
      _subscriptions.clear();
    } else {
      _matching(topic).forEach(_subscriptions.remove);
    }
    return _sync();
  }

  Future<void> unsubscribeByTopicAndListener(
    String topic,
    SubscriptionFunc listener,
  ) {
    for (final key in _matching(topic)) {
      _subscriptions[key]?.removeWhere((fn) => fn == listener);
    }
    return _sync();
  }

  List<String> _matching(String topic) {
    final prefix = topic.contains('?') ? topic : '$topic?';
    return [
      for (final key in _subscriptions.keys)
        if ('$key?'.startsWith(prefix)) key,
    ];
  }

  void _onEvent(String event, String data) {
    if (event == 'PB_CONNECT') {
      final message = SseMessage(event: event, data: data).jsonData();
      _clientId = '${message['clientId'] ?? ''}';
      _sentTopics = const [];
      final connected = _connected;
      _connected = null;
      unawaited(
        _post().then(
          (_) => connected?.complete(),
          onError: (Object error) => connected?.completeError(error),
        ),
      );
      return;
    }
    final listeners = _subscriptions[event];
    if (listeners == null) return;
    final message = SseMessage(event: event, data: data);
    for (final fn in List<SubscriptionFunc>.of(listeners)) {
      fn(message);
    }
  }

  Future<void> _sync() {
    final next = _queue.then((_) => _apply());
    _queue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _apply() async {
    _subscriptions.removeWhere((_, listeners) => listeners.isEmpty);
    if (_subscriptions.isEmpty) {
      _sse.stop();
      _clientId = '';
      _sentTopics = const [];
      _connected?.complete();
      _connected = null;
      return;
    }
    if (_clientId.isEmpty) {
      final connected = _connected ??= Completer<void>();
      _sse.start();
      return connected.future;
    }
    return _post();
  }

  Future<void> _post() async {
    final topics = _subscriptions.keys.toList();
    if (_clientId.isEmpty || listEquals(topics, _sentTopics)) return;
    await _client.send(
      '/api/realtime',
      method: 'POST',
      body: {'clientId': _clientId, 'subscriptions': topics},
    );
    _sentTopics = topics;
  }
}
