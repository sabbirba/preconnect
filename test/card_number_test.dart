import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/card_section.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('a changed student ID drops the typed card number', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppStorage.initialize(
      cacheDirectory: await Directory.systemTemp.createTemp('card'),
    );
    await HomeCardPreferences.setCardStudentId('12345678');
    await HomeCardPreferences.setCardNumber(1234567);

    await HomeCardPreferences.setCardStudentId('12345678');
    expect(HomeCardPreferences.cardNumberNotifier.value, 1234567);

    await HomeCardPreferences.setCardStudentId('20101234');
    expect(HomeCardPreferences.cardNumberNotifier.value, isNull);
    expect(
      AppStorage.instance.getIntSync(HomeCardPreferences.cardNumberKey),
      isNull,
    );

    await HomeCardPreferences.setCardNumber(7654321);
    await HomeCardPreferences.setCardStudentId(null);
    expect(HomeCardPreferences.cardNumberNotifier.value, isNull);
  });

  testWidgets('a 10-digit student ID draws a card without errors', (
    tester,
  ) async {
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await AppStorage.initialize(
        cacheDirectory: await Directory.systemTemp.createTemp('card'),
      );
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CardSection(
              profile: {
                'studentId': '1000061452',
                'fullName': 'Sample Student',
              },
              photoUrl: null,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('1000061452'), findsOneWidget);
    final numbers = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<DotMatrixPainter>()
        .map((painter) => painter.text);
    expect(numbers, contains('0012052458 183,59370'));
  });

  testWidgets('the whole card number can be edited', (tester) async {
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await AppStorage.initialize(
        cacheDirectory: await Directory.systemTemp.createTemp('card'),
      );
      await HomeCardPreferences.setCardNumber(null);
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CardSection(
              profile: {'studentId': '25104006', 'fullName': 'Sample Student'},
              photoUrl: null,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    Finder dots() => find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint &&
          widget.painter is DotMatrixPainter &&
          (widget.painter! as DotMatrixPainter).text.contains(','),
    );
    String shown() =>
        (tester.widget<CustomPaint>(dots()).painter! as DotMatrixPainter).text;

    Future<void> save(String typed) async {
      await tester.tap(dots());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), typed);
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
    }

    expect(shown(), '0004764410 072,45818');

    await save('000640351109746519');
    expect(shown(), '0006403511 097,46519');

    await save('000944027909846519');
    expect(shown(), '0006403511 097,46519');

    await save('0009440279');
    expect(shown(), '0009440279 144,03095');
  });
}
