import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:preconnect/model/materials.dart';
import 'package:preconnect/tools/material_downloads.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('material_downloads_test');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  const pdf = MaterialFile(
    name: 'Intro',
    path: 'slides/Intro.pdf',
    url: 'https://api.preconnect.app/materials/raw/org/cse220/main/Intro.pdf',
  );
  const notes = MaterialFile(
    name: 'Notes',
    path: 'Notes.txt',
    url: 'https://api.preconnect.app/materials/raw/org/cse220/main/Notes.txt',
  );

  MaterialDownloads store(http.Client client) =>
      MaterialDownloads(root: () async => root, client: client);

  test('links are not downloadable', () {
    expect(MaterialDownloads.canDownload(pdf), isTrue);
    expect(
      MaterialDownloads.canDownload(
        const MaterialFile(
          name: 'Playlist',
          path: 'Playlist.youtube',
          url: 'https://www.youtube.com/playlist?list=x',
        ),
      ),
      isFalse,
    );
    expect(
      MaterialDownloads.canDownload(
        const MaterialFile(
          name: 'Folder',
          path: 'Folder.drive',
          url: 'https://drive.google.com/x',
        ),
      ),
      isFalse,
    );
  });

  test('downloads, persists and deletes a file', () async {
    final downloads = store(
      MockClient((request) async => http.Response('pdf-bytes', 200)),
    );
    final saved = await downloads.download(pdf, source: 'org', code: 'CSE220');
    expect(saved, isNotNull);
    final path = downloads.localPath(saved!);
    expect(await File(path).readAsString(), 'pdf-bytes');
    expect(path.startsWith(root.path), isTrue);
    expect(saved.file.endsWith('/Intro.pdf'), isTrue);
    expect(saved.file.startsWith('/'), isFalse);
    expect(downloads.isDownloaded(pdf), isTrue);
    expect(saved.size, 9);

    final reloaded = store(MockClient((_) async => http.Response('', 500)));
    await reloaded.load();
    expect(reloaded.isDownloaded(pdf), isTrue);
    expect(reloaded.items.single.code, 'CSE220');

    await reloaded.deleteFiles([pdf]);
    expect(reloaded.isDownloaded(pdf), isFalse);
    expect(await File(path).exists(), isFalse);
  });

  test('a failed download leaves nothing behind', () async {
    final downloads = store(MockClient((_) async => http.Response('', 404)));
    expect(
      await downloads.download(pdf, source: 'org', code: 'CSE220'),
      isNull,
    );
    expect(downloads.items, isEmpty);
    expect(downloads.isActive(pdf), isFalse);
    final leftovers = await root
        .list(recursive: true)
        .where((entity) => entity.path.endsWith('.part'))
        .toList();
    expect(leftovers, isEmpty);
  });

  test('an older absolute path still resolves after the app moves', () {
    final item = MaterialDownload.fromJson({
      'url': pdf.url,
      'file': '/old/container/materials/abc123/Intro.pdf',
      'size': 3,
    });
    expect(item?.file, 'abc123/Intro.pdf');
  });

  test('reload drops files removed from disk', () async {
    final downloads = store(
      MockClient((request) async => http.Response('bytes', 200)),
    );
    final saved = await downloads.download(pdf, source: 'org', code: 'CSE220');
    await File(downloads.localPath(saved!)).delete();
    await downloads.reload();
    expect(downloads.isDownloaded(pdf), isFalse);
  });

  test('downloads a folder and deletes everything', () async {
    final downloads = store(
      MockClient((request) async => http.Response(request.url.path, 200)),
    );
    final saved = await downloads.downloadAll(
      [pdf, notes],
      source: 'org',
      code: 'CSE220',
    );
    expect(saved, 2);
    expect(downloads.items.length, 2);

    await downloads.deleteAll();
    expect(downloads.items, isEmpty);
  });

  test('deletes only the chosen files', () async {
    final downloads = store(
      MockClient((request) async => http.Response(request.url.path, 200)),
    );
    await downloads.downloadAll([pdf, notes], source: 'org', code: 'CSE220');

    await downloads.deleteFiles([notes]);
    expect(downloads.isDownloaded(pdf), isTrue);
    expect(downloads.isDownloaded(notes), isFalse);
  });
}
