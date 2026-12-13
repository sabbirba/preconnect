import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/api/custom_schedules.dart';
import 'package:preconnect/tools/snapshot_store.dart';
import 'package:preconnect/tools/image_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class RejectingPreferences extends InMemorySharedPreferencesStore {
  RejectingPreferences() : super.empty();
  bool reject = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      reject ? false : super.setValue(valueType, key, value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  final storage = AppStorage.instance;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('preconnect_storage_');
    SharedPreferences.setMockInitialValues({});
    await AppStorage.initialize(cacheDirectory: directory);
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test(
    'failed schedule and snapshot saves report persistence failure',
    () async {
      final backend = RejectingPreferences()..reject = true;
      SharedPreferencesStorePlatform.instance = backend;
      SharedPreferences.resetStatic();
      await AppStorage.initialize(cacheDirectory: directory);
      await expectLater(
        JsonSnapshotStore.write(key: 'test_snapshot', value: {'saved': false}),
        throwsStateError,
      );
      await expectLater(
        CustomSchedulesService().createItem(
          kind: 'event',
          title: 'Example Event',
          startTime: DateTime(2030),
        ),
        throwsStateError,
      );
    },
  );

  test(
    'large values survive reinitialization and small replacements',
    () async {
      final large = 'x' * (256 * 1024 + 1);
      await storage.setString('cache', large);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cache'), '__fscache__:cache');
      await AppStorage.initialize(cacheDirectory: directory);
      expect(await storage.getString('cache'), large);
      await storage.setString('cache', 'small');
      await AppStorage.initialize(cacheDirectory: directory);
      expect(await storage.getString('cache'), 'small');
      expect(await File('${directory.path}/cache.json').exists(), isFalse);
    },
  );

  test('failed file writes preserve the last persisted value', () async {
    await storage.setString('cache', 'previous');
    await Directory('${directory.path}/cache.json').create();
    await expectLater(
      storage.setString('cache', 'x' * (256 * 1024 + 1)),
      throwsA(isA<FileSystemException>()),
    );
    expect(await storage.getString('cache'), 'previous');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('cache'), 'previous');
    await AppStorage.initialize(cacheDirectory: directory);
    expect(await storage.getString('cache'), 'previous');
  });

  test('large values already in preferences move to files', () async {
    final large = 'z' * (64 * 1024);
    SharedPreferences.setMockInitialValues({
      'flutter.big': large,
      'flutter.small': 'tiny',
    });
    SharedPreferences.resetStatic();
    await AppStorage.initialize(cacheDirectory: directory);
    await AppStorage.moveLargeValuesToFiles();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('big'), '__fscache__:big');
    expect(prefs.getString('small'), 'tiny');
    await AppStorage.initialize(cacheDirectory: directory);
    expect(await storage.getString('big'), large);
    expect(storage.getStringSync('big'), large);
    expect(await storage.getString('small'), 'tiny');
  });

  test('remove and clear delete persisted large values', () async {
    await storage.setString('first', 'x' * (256 * 1024 + 1));
    await storage.setString('second', 'y' * (256 * 1024 + 1));
    await storage.remove('first');
    expect(await storage.getString('first'), isNull);
    expect(await File('${directory.path}/first.json').exists(), isFalse);
    await storage.clear();
    await AppStorage.initialize(cacheDirectory: directory);
    expect(await storage.getString('second'), isNull);
    expect(directory.listSync(), isEmpty);
  });

  test('rejected preference writes do not become visible reads', () async {
    final backend = RejectingPreferences();
    SharedPreferencesStorePlatform.instance = backend;
    SharedPreferences.resetStatic();
    await AppStorage.initialize(cacheDirectory: directory);
    backend.reject = true;
    await expectLater(
      storage.setString('setting', 'unsaved'),
      throwsStateError,
    );
    expect(await storage.getString('setting'), isNull);
    expect(storage.getStringSync('setting'), isNull);
    backend.reject = false;
    await storage.setString('setting', 'saved');
    expect(await storage.getString('setting'), 'saved');
  });

  test(
    'overlapping writes and cleanup preserve their invocation order',
    () async {
      await Future.wait([
        storage.setString('cache', 'x' * (256 * 1024 + 1)),
        storage.setString('cache', 'latest'),
      ]);
      await AppStorage.initialize(cacheDirectory: directory);
      expect(await storage.getString('cache'), 'latest');
      await Future.wait([
        storage.setString('cache', 'y' * (256 * 1024 + 1)),
        storage.clear(),
      ]);
      await AppStorage.initialize(cacheDirectory: directory);
      expect(await storage.getString('cache'), isNull);
      expect(directory.listSync(), isEmpty);
    },
  );

  test('native image cache persists file metadata as JSON', () async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    final cache = AppImageCache.instance;
    await cache.putFile(
      'https://example.test/image.png',
      Uint8List.fromList([1, 2, 3]),
      fileExtension: 'png',
    );
    await cache.dispose();
    final metadata = File('${directory.path}/libCachedImageData.json');
    final entries = jsonDecode(await metadata.readAsString()) as List;
    expect(entries.single['url'], 'https://example.test/image.png');
  });
}
