import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:preconnect/model/materials.dart';
import 'package:preconnect/tools/app_paths.dart';
import 'package:preconnect/tools/http/http_utils.dart';

class MaterialDownload {
  const MaterialDownload({
    required this.source,
    required this.code,
    required this.name,
    required this.path,
    required this.url,
    required this.file,
    required this.size,
    required this.savedAt,
  });

  final String source;
  final String code;
  final String name;
  final String path;
  final String url;
  final String file;
  final int size;
  final DateTime savedAt;

  MaterialFile get material =>
      MaterialFile(name: name, path: path, url: url, source: source);

  Map<String, dynamic> toJson() => {
    'source': source,
    'code': code,
    'name': name,
    'path': path,
    'url': url,
    'file': file,
    'size': size,
    'saved_at': savedAt.toIso8601String(),
  };

  static MaterialDownload? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = json['url']?.toString() ?? '';
    final parts = (json['file']?.toString() ?? '')
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList();
    if (url.isEmpty || parts.length < 2) return null;
    final file = parts.sublist(parts.length - 2).join('/');
    return MaterialDownload(
      source: json['source']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      path: json['path']?.toString() ?? '',
      url: url,
      file: file,
      size: (json['size'] as num?)?.toInt() ?? 0,
      savedAt:
          DateTime.tryParse(json['saved_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

class MaterialDownloads extends ChangeNotifier {
  MaterialDownloads({Future<Directory> Function()? root, http.Client? client})
    : _root = root ?? _defaultRoot,
      _client = client;

  static final MaterialDownloads instance = MaterialDownloads();

  static const _linkExtensions = {'youtube', 'drive', 'link'};

  final Future<Directory> Function() _root;
  final http.Client? _client;
  final Map<String, MaterialDownload> _items = {};
  final Map<String, double?> _progress = {};
  Future<void>? _loading;
  String _rootPath = '';
  Future<void> _saving = Future<void>.value();

  static Future<Directory> _defaultRoot() async {
    final documents = await AppPaths.documentsDirectory();
    return Directory('${documents.path}/materials');
  }

  static bool canDownload(MaterialFile file) {
    if (kIsWeb) return false;
    final extension = file.path.split('.').last.toLowerCase();
    if (_linkExtensions.contains(extension)) return false;
    return file.url.startsWith('https://') || file.url.startsWith('http://');
  }

  List<MaterialDownload> get items {
    final list = _items.values.toList();
    list.sort((a, b) {
      final byCode = a.code.compareTo(b.code);
      if (byCode != 0) return byCode;
      final bySource = a.source.compareTo(b.source);
      return bySource != 0 ? bySource : a.name.compareTo(b.name);
    });
    return list;
  }

  int get totalBytes => _items.values.fold(0, (sum, item) => sum + item.size);

  bool isDownloaded(MaterialFile file) => _items.containsKey(file.url);

  bool isActive(MaterialFile file) => _progress.containsKey(file.url);

  double? progress(MaterialFile file) => _progress[file.url];

  MaterialDownload? find(MaterialFile file) => _items[file.url];

  String localPath(MaterialDownload item) => '$_rootPath/${item.file}';

  Future<void> load() => _loading ??= _read();

  Future<void> reload() async {
    await load();
    _items.clear();
    _loading = _read();
    await _loading;
    notifyListeners();
  }

  Future<void> _read() async {
    try {
      final manifest = await _manifest();
      if (!await manifest.exists()) return;
      final decoded = jsonDecode(await manifest.readAsString());
      if (decoded is! List) return;
      for (final entry in decoded) {
        final item = MaterialDownload.fromJson(entry);
        if (item != null && await File(localPath(item)).exists()) {
          _items[item.url] = item;
        }
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<File> _manifest() async {
    final root = await _ensureRoot();
    return File('${root.path}/downloads.json');
  }

  Future<Directory> _ensureRoot() async {
    final root = await _root();
    if (!await root.exists()) await root.create(recursive: true);
    _rootPath = root.path;
    return root;
  }

  Future<void> _save() {
    final next = _saving.then((_) => _write());
    _saving = next.catchError((Object _) {});
    return next;
  }

  Future<void> _write() async {
    final manifest = await _manifest();
    final temp = File('${manifest.path}.part');
    await temp.writeAsString(
      jsonEncode(_items.values.map((item) => item.toJson()).toList()),
    );
    await temp.rename(manifest.path);
  }

  String _fileName(MaterialFile file) {
    final base = file.path.split('/').last.trim();
    final cleaned = base.replaceAll(RegExp(r'[\\:*?"<>|]'), '_');
    return cleaned.isEmpty ? 'file' : cleaned;
  }

  Future<MaterialDownload?> download(
    MaterialFile file, {
    required String source,
    required String code,
  }) async {
    if (!canDownload(file)) return null;
    await load();
    final existing = _items[file.url];
    if (existing != null) return existing;
    if (_progress.containsKey(file.url)) return null;
    _progress[file.url] = null;
    notifyListeners();
    File? part;
    try {
      final root = await _ensureRoot();
      final key = sha1
          .convert(utf8.encode(file.url))
          .toString()
          .substring(0, 16);
      final folder = Directory('${root.path}/$key');
      if (!await folder.exists()) await folder.create(recursive: true);
      final target = File('${folder.path}/${_fileName(file)}');
      part = File('${target.path}.part');
      final response = await (_client ?? HttpUtils.client).send(
        http.Request('GET', Uri.parse(file.url)),
      );
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final total = response.contentLength ?? 0;
      final sink = part.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            _progress[file.url] = received / total;
            notifyListeners();
          }
        }
      } finally {
        await sink.close();
      }
      await part.rename(target.path);
      final item = MaterialDownload(
        source: source,
        code: code,
        name: file.name,
        path: file.path,
        url: file.url,
        file: '$key/${_fileName(file)}',
        size: received,
        savedAt: DateTime.now(),
      );
      _items[file.url] = item;
      await _save();
      return item;
    } catch (_) {
      if (part != null && await part.exists()) await part.delete();
      return null;
    } finally {
      _progress.remove(file.url);
      notifyListeners();
    }
  }

  Future<int> downloadAll(
    List<MaterialFile> files, {
    required String source,
    required String code,
  }) async {
    final queue = files
        .where((file) => canDownload(file) && !isDownloaded(file))
        .toList();
    var saved = 0;
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final file = queue.removeAt(0);
        if (await download(file, source: source, code: code) != null) saved++;
      }
    }

    await Future.wait([worker(), worker()]);
    return saved;
  }

  Future<void> delete(MaterialFile file) => _remove([file.url]);

  Future<void> deleteCourse(String source, String code) => _remove(
    _items.values
        .where((item) => item.source == source && item.code == code)
        .map((item) => item.url)
        .toList(),
  );

  Future<void> deleteAll() => _remove(_items.keys.toList());

  Future<void> _remove(List<String> urls) async {
    await load();
    for (final url in urls) {
      final item = _items.remove(url);
      if (item == null) continue;
      final file = File(localPath(item));
      try {
        if (await file.exists()) await file.delete();
        final folder = file.parent;
        if (await folder.exists() && await folder.list().isEmpty) {
          await folder.delete();
        }
      } catch (_) {}
    }
    await _save();
    notifyListeners();
  }
}
