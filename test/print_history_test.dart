import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/pages/wifi_printer.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object> _entry(DateTime at) => {
  'fileName': 'Blank Page.pdf',
  'printerHost': 'printer',
  'copies': 1,
  'status': 'Sent',
  'message': 'Sent to campus printer.',
  'createdAt': at.toIso8601String(),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'preconnect_print_',
    );
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppStorage.initialize(cacheDirectory: directory);
  });

  test('keeps every print sent seconds apart', () async {
    final times = [
      DateTime(2026, 12, 14, 12, 58, 22),
      DateTime(2026, 12, 14, 12, 58, 19),
      DateTime(2026, 12, 14, 12, 58, 9),
      DateTime(2026, 12, 14, 12, 58, 4),
      DateTime(2026, 12, 14, 12, 58, 2),
      DateTime(2026, 12, 14, 12, 57, 58),
    ];
    await AppStorage.instance.setString(
      CampusPrinterPage.historyKey,
      jsonEncode(times.map(_entry).toList()),
    );
    expect(await CampusPrinterPage.storedHistoryTimes(), times);
  });

  test('drops only an exact repeat of the same entry', () async {
    final at = DateTime(2026, 12, 14, 12, 58, 2);
    await AppStorage.instance.setString(
      CampusPrinterPage.historyKey,
      jsonEncode([_entry(at), _entry(at)]),
    );
    expect(await CampusPrinterPage.storedHistoryTimes(), [at]);
  });
}
