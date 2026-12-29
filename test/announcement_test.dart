import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/api/notification.dart';
import 'package:preconnect/pages/home_sections/announcement_slider.dart';
import 'package:preconnect/pages/notifications.dart';
import 'package:preconnect/pages/notifications_sections/list_widgets.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  List<Map<String, String>> rows(String name, int count) => [
    for (var day = count; day >= 1; day--)
      {
        'title': '$name $day',
        'message': 'Details of $name $day',
        'published_date': '2026-12-${'$day'.padLeft(2, '0')}T10:00:00',
      },
  ];

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('preconnect_news_');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'synthetic_access',
    });
    await AppStorage.initialize(cacheDirectory: directory);
    ApiClient.testOverride = ApiClient.testing(
      MockClient((request) async {
        final path = request.url.path;
        return http.Response(
          jsonEncode(
            path.contains('announcements')
                ? rows('Notice', 12)
                : path.contains('news')
                ? rows('Story', 2)
                : path.endsWith('/recent')
                ? {
                    'new': 2,
                    'items': [
                      for (final (id, day) in [(1, '09'), (2, '05')])
                        {
                          'id': id,
                          'title': 'Alert $id',
                          'module': 'FIN',
                          'createdOn': '2026-12-${day}T12:00:00',
                          'seen': false,
                        },
                    ],
                  }
                : <String, Object>{},
          ),
          200,
        );
      }),
    );
    await NotificationService().getFeedItems();
    await NotificationsPage.preloadData();
  });

  tearDownAll(() async {
    ApiClient.testOverride = null;
    await directory.delete(recursive: true);
  });

  test('reading a Connect alert clears its dot and its count', () async {
    await NotificationService().markConnectSeen(1);
    await NotificationService().markConnectSeen(1);
    final data = await NotificationsPage.latestData();
    expect(data.connect?.newCount, 1);
    expect(
      [
        for (final item in data.items)
          if (item.connectItem != null) (item.title, item.seen),
      ],
      [('Alert 1', true), ('Alert 2', false)],
    );
  });

  test('the home section is on until it is turned off', () async {
    expect(HomeCardPreferences.loadSync().showAnnouncements, isTrue);
    await HomeCardPreferences.setShowAnnouncements(false);
    expect(HomeCardPreferences.loadSync().showAnnouncements, isFalse);
  });

  List<String> titles(WidgetTester tester) => [
    for (final card in tester.widgetList<NotificationCardItem>(
      find.byType(NotificationCardItem),
    ))
      card.item.title,
  ];

  testWidgets('tabs show only their own notifications', (tester) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> open(String tab) async {
      await tester.ensureVisible(find.text(tab));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const MaterialApp(home: NotificationsPage()));
    await tester.pump();
    expect(titles(tester), contains('Notice 12'));

    await open('News');
    expect(titles(tester), ['Story 2', 'Story 1']);

    await open('Announcements');
    expect(titles(tester), everyElement(startsWith('Notice')));

    await open('Connect');
    expect(titles(tester), ['Alert 1', 'Alert 2']);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('home loops through the latest ten at ${scale}x text', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(body: AnnouncementSlider()),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Announcements'), findsNothing);
      expect(find.textContaining('December'), findsNothing);
      Rect card(String title) => tester.getRect(
        find.ancestor(of: find.text(title), matching: find.byType(AppCard)),
      );
      final first = card('Notice 12');
      expect(first.left, 0);
      expect(first.width, tester.getSize(find.text('Notice 12')).width + 30);
      expect(card('Notice 11').left, first.right + 8);

      Future<void> scrollTo(String title, double dx) => tester.dragUntilVisible(
        find.text(title),
        find.byType(CustomScrollView),
        Offset(dx, 0),
      );
      for (final title in ['Alert 1', 'Notice 6', 'Alert 2', 'Notice 5']) {
        await scrollTo(title, -40);
      }
      await scrollTo('Notice 12', -40);
      expect(find.text('Notice 4'), findsNothing);
      await tester.drag(find.byType(CustomScrollView), const Offset(-4000, 0));
      await tester.pumpAndSettle();
      expect(find.byType(AppCard), findsWidgets);
      await tester.drag(find.byType(CustomScrollView), const Offset(9000, 0));
      await tester.pumpAndSettle();
      expect(find.byType(AppCard), findsWidgets);
      expect(tester.takeException(), isNull);
      expect(find.text('Story 2'), findsNothing);
    });
  }

  for (final width in [250.0, 368.0]) {
    testWidgets('tab labels keep their size at $width wide', (tester) async {
      var selected = 'All';
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: width,
              child: StatefulBuilder(
                builder: (context, setState) => AppSegments(
                  options: [
                    for (final label in [
                      'All',
                      'Announcements',
                      'Connect',
                      'News',
                    ])
                      (label, label),
                  ],
                  selected: selected,
                  onSelected: (value) => setState(() => selected = value),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FittedBox), findsNothing);
      final bar = tester.getRect(find.byType(AppSegments<String>));
      for (final label in ['Announcements', 'Connect', 'News', 'All']) {
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(selected, label);
        final text = tester.getRect(find.text(label));
        expect(text.left, greaterThanOrEqualTo(bar.left));
        expect(text.right, lessThanOrEqualTo(bar.right));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tab bar that scrolls always shows part of the next tab', (
    tester,
  ) async {
    for (var width = 160.0; width < 700; width += 7) {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: AppSegments(
                options: const [
                  (0, 'All'),
                  (1, 'Announcements'),
                  (2, 'Connect'),
                  (3, 'News'),
                ],
                selected: 0,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scroll = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      );
      if (scroll.controller!.position.maxScrollExtent <= 0) continue;
      final labels = [
        for (final label in ['All', 'Announcements', 'Connect', 'News'])
          tester.getRect(find.text(label)),
      ];
      expect(
        labels.any((rect) => rect.left < width - 3 && rect.right > width - 3),
        isTrue,
        reason: 'width $width',
      );
    }
  });
}
