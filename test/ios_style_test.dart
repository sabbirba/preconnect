import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/ui_kit.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 360, child: child)),
  ),
);

void main() {
  testWidgets(
    'segments report the tapped option once and skip the current one',
    (tester) async {
      var selected = 'All';
      final picks = <String>[];
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => AppSegments(
              options: const [
                ('Lost', 'Lost'),
                ('Found', 'Found'),
                ('All', 'All'),
              ],
              selected: selected,
              onSelected: (value) {
                picks.add(value);
                setState(() => selected = value);
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('All'));
      expect(picks, isEmpty);
      await tester.tap(find.text('Found'));
      await tester.pumpAndSettle();
      expect(picks, ['Found']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('holding opens the menu and runs the chosen action', (
    tester,
  ) async {
    final chosen = <String>[];
    await tester.pumpWidget(
      _host(
        AppHoldMenu(
          items: (_) => [
            AppMenuItem(
              label: 'Open',
              icon: Icons.open_in_new_rounded,
              onSelected: () => chosen.add('open'),
            ),
            AppMenuItem(
              label: 'Delete',
              icon: Icons.delete_outline_rounded,
              destructive: true,
              onSelected: () => chosen.add('delete'),
            ),
          ],
          child: AppActionCard(title: 'File', onTap: () => chosen.add('tap')),
        ),
      ),
    );
    await tester.longPress(find.text('File'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(chosen, ['delete']);
    await tester.tap(find.text('File'));
    expect(chosen, ['delete', 'tap']);
  });

  testWidgets('swiping asks to delete and keeps the row until it is removed', (
    tester,
  ) async {
    var asked = 0;
    Widget row({required bool enabled}) => _host(
      AppSwipeDelete(
        key: const ValueKey('row'),
        enabled: enabled,
        onDelete: () async => asked++,
        child: const AppCard(child: Text('Row')),
      ),
    );
    await tester.pumpWidget(row(enabled: true));
    await tester.drag(find.text('Row'), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(asked, 0);
    await tester.drag(find.text('Row'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(find.text('Row'), findsOneWidget);
    await tester.pumpWidget(row(enabled: false));
    await tester.drag(find.text('Row'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(asked, 1);
  });

  testWidgets('Android lists start below the header and slide under it', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.padding = FakeViewPadding(
      top: 40 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AppPageScaffold(
          title: 'Page',
          subtitle: 'Test',
          body: AppRefreshList(
            controller: controller,
            onRefresh: () async {},
            children: [
              for (var i = 0; i < 40; i++)
                SizedBox(height: 60, child: Text('Item $i')),
            ],
          ),
        ),
      ),
    );
    final header = tester.getRect(find.text('Page'));
    expect(header.top, greaterThan(40));
    expect(tester.getTopLeft(find.text('Item 0')).dy, 40 + 48 + 8);
    controller.jumpTo(60);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Item 0')).dy, 36);
    expect(tester.getRect(find.text('Page')), header);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('sheets shrink to short content and keep their size for long', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    Future<double> open(int rows) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppBottomSheet<void>(
                context,
                title: 'Sheet',
                builder: (_, _, _) => SheetListView(
                  children: [
                    for (var i = 0; i < rows; i++)
                      SizedBox(height: 50, child: Text('Row $i')),
                  ],
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final height = 600 - tester.getTopLeft(find.text('Sheet')).dy;
      Navigator.of(tester.element(find.text('Sheet'))).pop();
      await tester.pumpAndSettle();
      return height;
    }

    final short = await open(3);
    final long = await open(30);
    expect(short, lessThan(300));
    expect(long, greaterThan(420));
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });
}
