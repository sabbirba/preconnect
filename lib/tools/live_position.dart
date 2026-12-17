import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

typedef LivePosition = ({
  double? latitude,
  double? longitude,
  double accuracy,
  double? heading,
});

abstract final class LivePositionSource {
  static bool get supported =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
      }.contains(defaultTargetPlatform);

  static Stream<LivePosition> watch() async* {
    if (defaultTargetPlatform == TargetPlatform.android) {
      await Permission.locationWhenInUse.request();
    }
    yield* const EventChannel(
      'preconnect/position',
    ).receiveBroadcastStream().map((event) {
      final values = event as Map;
      return (
        latitude: values['latitude'] as double?,
        longitude: values['longitude'] as double?,
        accuracy: values['accuracy'] as double? ?? 0,
        heading: values['heading'] as double?,
      );
    });
  }
}
