import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/tools/platform_channels.dart';

void mockCipher() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel(PlatformChannels.cipher), (
        call,
      ) async {
        final {
          'data': Uint8List data,
          'key': Uint8List key,
          'iv': Uint8List iv,
        } = call.arguments as Map;
        return Uint8List.fromList([
          for (final (index, byte) in data.indexed)
            byte ^ key[index % 32] ^ iv[index % 16],
        ]);
      });
}
