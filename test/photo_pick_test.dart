import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:preconnect/pages/chat_room.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('plugins.flutter.io/image_picker');
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'camera comes first and both sources return photos up to the limit',
    () async {
      final directory = await Directory.systemTemp.createTemp('photo_pick_');
      addTearDown(() => directory.delete(recursive: true));
      final photo = await File(
        '${directory.path}/a.jpg',
      ).writeAsBytes([1, 2, 3]);
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add('${call.method} ${(call.arguments as Map)['source'] ?? ''}');
        return call.method == 'pickImage'
            ? photo.path
            : [photo.path, photo.path];
      });

      expect(
        [for (final (_, _, label) in photoSources) label],
        ['Camera', 'Photos'],
      );
      expect(await pickPhotos(ImageSource.camera, limit: 4), [
        [1, 2, 3],
      ]);
      expect(await pickPhotos(ImageSource.gallery, limit: 1), hasLength(1));
      expect(await pickPhotos(ImageSource.camera, limit: 0), isEmpty);
      expect(calls, ['pickImage 0', 'pickMultiImage ']);
    },
  );

  test('cancelled or refused access adds nothing', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await pickPhotos(ImageSource.camera, limit: 4), isEmpty);
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'camera_access_denied'),
    );
    expect(await pickPhotos(ImageSource.camera, limit: 4), isEmpty);
  });
}
