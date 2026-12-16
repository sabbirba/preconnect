import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/features/schedule/application/today_widget.dart';
import 'package:preconnect/pages/home.dart';
import 'package:preconnect/pages/home_tab.dart';
import 'app.dart';

import 'tools/app_log.dart';
import 'tools/app_storage.dart';
import 'tools/native_shell.dart';
import 'tools/token_storage.dart';
import 'tools/wifi_tile.dart';

@pragma('vm:entry-point')
Future<void> homeWidgetBackground(Uri? uri) async {
  if (WifiTile.handles(uri)) {
    await WifiTile.run(uri!);
  }
}

@pragma('vm:entry-point')
Future<void> todayWidgetRefresh() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await TodayWidget.initialize();
  await syncTodayWidgetInBackground();
  await TodayWidget.finishBackgroundRefresh();
}

Future<void> _initStorage() async {
  try {
    await AppStorage.initialize();
  } catch (error, stackTrace) {
    unawaited(
      AppLog.write('AppStorage initialization failed: $error\n$stackTrace'),
    );
  }
}

Future<void> _initWidgets() async {
  if (!TodayWidget.isSupported) return;
  await TodayWidget.initialize();
  if (defaultTargetPlatform != TargetPlatform.android) return;
  unawaited(HomeWidget.registerInteractivityCallback(homeWidgetBackground));
}

Future<void> main() async {
  final oldDebugPrint = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (!kReleaseMode) {
      oldDebugPrint(message, wrapWidth: wrapWidth);
    }
  };

  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      FlutterError.onError = (details) {
        unawaited(
          AppLog.write(
            'Flutter error: ${details.exceptionAsString()}\n${details.stack}',
          ),
        );
        if (!kReleaseMode) {
          FlutterError.presentError(details);
        }
      };
      PlatformDispatcher.instance.onError = (error, stackTrace) {
        unawaited(AppLog.write('Platform error: $error\n$stackTrace'));
        return true;
      };

      await Future.wait<void>([
        _initStorage(),
        _initWidgets(),
        NativeShell.init(),
        AppContent.loadBundled(),
      ]);

      unawaited(CaptiveLoginStore.instance.publishTileReady());

      PaintingBinding.instance.imageCache.maximumSize = 200;
      PaintingBinding.instance.imageCache.maximumSizeBytes = 100 << 20;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

      AppBootstrapState initialState;
      try {
        initialState = MyApp.bootstrapSync();
      } catch (error, stackTrace) {
        unawaited(AppLog.write('Bootstrap sync failed: $error\n$stackTrace'));
        initialState = AppBootstrapState(
          themeMode: ThemeMode.system,
          isLoggedIn: false,
          canOpenOffline: false,
          initialHomeTab: HomeTab.dashboard,
        );
      }

      runApp(MyApp(bootstrapState: initialState));
      unawaited(
        WidgetsBinding.instance.waitUntilFirstFrameRasterized.then(
          (_) => Future<void>.delayed(
            const Duration(seconds: 8),
            AppStorage.moveLargeValuesToFiles,
          ),
        ),
      );
    },
    (error, stackTrace) {
      unawaited(AppLog.write('Uncaught zone error: $error\n$stackTrace'));
    },
    zoneSpecification: ZoneSpecification(
      print: (Zone self, ZoneDelegate parent, Zone zone, String line) {
        if (!kReleaseMode) {
          parent.print(zone, line);
        }
      },
    ),
  );
}
