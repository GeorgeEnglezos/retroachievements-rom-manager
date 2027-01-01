import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rarm/services/new_files_notice.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/side_menu.dart';
import 'package:rarm/services/update_check.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/widgets/app_shell.dart';
import 'package:rarm/widgets/side_menu.dart';

/// find.byTooltip goes by the screen-reader text, which these icons leave out.
Finder _byHint(String text) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == text);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScanProgress.instance.stop();
    newFilesNoticeListenable.value = null;
    sideMenuHiddenListenable.value = false;
  });
  tearDown(() {
    ScanProgress.instance.stop();
    newFilesNoticeListenable.value = null;
    sideMenuHiddenListenable.value = false;
  });

  Future<void> pumpMenu(
    WidgetTester tester, {
    List<int>? nav,
    ReleaseUpdate? update,
    VoidCallback? onDismissUpdate,
    ValueChanged<int>? onSelect,
    int active = 0,
    Size size = const Size(900, 600),
    bool iconsOnly = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SideMenu(
                dests: kShellDests,
                nav: nav ?? shellNavFor(AppMode.cleaning),
                active: active,
                onSelect: onSelect ?? (_) {},
                version: 'v9.9.9+1',
                update: update,
                onDismissUpdate: onDismissUpdate ?? () {},
                iconsOnly: iconsOnly,
              ),
              const Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('cleaning shows both groups; gaming keeps the reduced set', (
    tester,
  ) async {
    await pumpMenu(tester);
    for (final t in [
      'Play',
      'Home',
      'Library',
      'Play next',
      'Maintenance',
      'Cull',
      'Storage',
      'Logs',
      'Settings',
      'v9.9.9+1',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }

    await pumpMenu(tester, nav: shellNavFor(AppMode.gaming));
    for (final t in ['Maintenance', 'Cull', 'Storage', 'Logs']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('tapping an item reports its destination index', (tester) async {
    int? picked;
    await pumpMenu(tester, onSelect: (i) => picked = i);
    await tester.tap(find.text('Storage'));
    expect(picked, 4);
    await tester.tap(find.text('Settings'));
    expect(picked, 6);
  });

  testWidgets('the button shrinks the menu and the app icon expands it', (
    tester,
  ) async {
    await pumpMenu(tester);
    // The key shows on hover only.
    expect(find.text('Ctrl+B'), findsNothing);
    await tester.tap(find.byTooltip('Shrink menu to icons (Ctrl+B)'));
    await tester.pump();
    expect(sideMenuHiddenListenable.value, isTrue);

    await pumpMenu(tester, iconsOnly: true);
    expect(find.byIcon(Icons.view_sidebar_outlined), findsNothing);
    expect(find.byTooltip('Expand menu (Ctrl+B)'), findsOneWidget);
    await tester.tap(find.byType(Image));
    await tester.pump();
    expect(sideMenuHiddenListenable.value, isFalse);
  });

  testWidgets('icons only: every tab of the mode, no text, still clickable', (
    tester,
  ) async {
    int? picked;
    for (final nav in AppMode.values.map(shellNavFor)) {
      await pumpMenu(
        tester,
        nav: nav,
        iconsOnly: true,
        onSelect: (i) => picked = i,
      );
      expect(find.byType(Text), findsNothing);
      for (var i = 0; i < kShellDests.length; i++) {
        final icon = find.byIcon(kShellDests[i].$2);
        if (!nav.contains(i)) {
          expect(icon, findsNothing);
          continue;
        }
        expect(
          _byHint(i == 6 ? 'Settings (v9.9.9+1)' : kShellDests[i].$1),
          findsOneWidget,
        );
        expect(tester.getCenter(icon).dx, closeTo(SideMenu.iconsWidth / 2, 1));
        await tester.tap(icon);
        expect(picked, i);
      }
    }
  });

  testWidgets('icons only: notices show their numbers and open in full', (
    tester,
  ) async {
    var cancels = 0, fetched = 0, dismissed = 0;
    ScanProgress.instance.publish(
      running: true,
      value: 41 / 74,
      done: 41,
      total: 74,
      label: 'System 3 of 12: Test Console',
      onCancel: () => cancels++,
    );
    newFilesNoticeListenable.value = (count: 37, onFetch: () => fetched++);
    await pumpMenu(
      tester,
      iconsOnly: true,
      update: const ReleaseUpdate(
        version: '1.5.0',
        url: 'https://example.test/release',
      ),
      onDismissUpdate: () => dismissed++,
    );
    expect(tester.takeException(), isNull);
    for (final number in ['41/74', '37', '1.5.0']) {
      expect(find.text(number), findsOneWidget);
    }
    expect(find.text('Cancel'), findsNothing);

    await tester.tap(find.text('37'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('System 3 of 12: Test Console'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.tap(find.text('Look up'));
    await tester.tap(find.byTooltip('Skip this version'));
    expect((cancels, fetched, dismissed), (1, 1, 1));
  });

  testWidgets('icons only: a hint opens beside its icon, off the next one', (
    tester,
  ) async {
    await pumpMenu(tester, iconsOnly: true);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byIcon(kShellDests[1].$2)));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.getTopLeft(find.text('Library')).dx,
      greaterThan(SideMenu.iconsWidth - 12),
    );
  });

  testWidgets('with nothing active the notices stack is absent', (
    tester,
  ) async {
    await pumpMenu(tester);
    expect(find.byType(SideMenuNotices), findsOneWidget);
    expect(find.text('Updating library'), findsNothing);
    expect(find.textContaining('new files'), findsNothing);
    expect(find.textContaining('is out'), findsNothing);
  });

  testWidgets('a job on the files shows its game and a working Stop', (
    tester,
  ) async {
    var stops = 0, opened = 0;
    ScanProgress.instance.publish(
      running: true,
      value: 0.42,
      title: 'Action 2 of 10',
      label: 'Combining: Moon Quest, 42%',
      short: '2/10',
      onCancel: () => stops++,
      onOpen: () => opened++,
    );
    await pumpMenu(tester);
    await tester.tap(find.text('Action 2 of 10'));
    await tester.tap(find.text('Combining: Moon Quest, 42%'));
    await tester.tap(find.text('Show list'));
    expect((opened, stops), (3, 0));
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(stops, 1);
    expect(find.text('Stopping…'), findsOneWidget);

    await pumpMenu(tester, iconsOnly: true);
    expect(_byHint('Action 2 of 10\nCombining: Moon Quest, 42%'), findsOneWidget);
    await tester.tap(find.text('2/10'));
    expect(opened, 4);
  });

  testWidgets('library update shows its count, step and a working Cancel', (
    tester,
  ) async {
    var cancels = 0;
    ScanProgress.instance.publish(
      running: true,
      value: 41 / 74,
      done: 41,
      total: 74,
      label: 'System 3 of 12: Test Console',
      onCancel: () => cancels++,
    );
    await pumpMenu(tester);

    expect(find.text('Updating library'), findsOneWidget);
    expect(find.text('41/74'), findsOneWidget);
    expect(find.text('System 3 of 12: Test Console'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(cancels, 1);
    expect(find.text('Cancelling…'), findsOneWidget);

    ScanProgress.instance.stop();
    await tester.pump();
    expect(find.text('Updating library'), findsNothing);
  });

  testWidgets('new files offer fetches from the menu', (tester) async {
    var fetched = 0;
    newFilesNoticeListenable.value = (count: 37, onFetch: () => fetched++);
    await pumpMenu(tester);

    expect(
      find.textContaining('37 new files found since the last scan.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Look up'));
    expect(fetched, 1);
  });

  testWidgets('a newer release can be dismissed', (tester) async {
    var dismissed = 0;
    await pumpMenu(
      tester,
      update: const ReleaseUpdate(
        version: '1.5.0',
        url: 'https://example.test/release',
      ),
      onDismissUpdate: () => dismissed++,
    );

    expect(find.textContaining('Version 1.5.0 is out.'), findsOneWidget);
    expect(find.text('Get update'), findsOneWidget);
    await tester.tap(find.byTooltip('Skip this version'));
    expect(dismissed, 1);
  });

  testWidgets('all three notices fit a short desktop window', (tester) async {
    ScanProgress.instance.publish(
      running: true,
      value: 0.5,
      done: 1,
      total: 2,
      label: 'Step text',
    );
    newFilesNoticeListenable.value = (count: 3, onFetch: () {});
    await pumpMenu(
      tester,
      size: const Size(900, 600),
      update: const ReleaseUpdate(
        version: '1.5.0',
        url: 'https://example.test/release',
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Updating library'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });

  // Grey on the selected fill was unreadable, so the version takes the same
  // ink as the Settings label once Settings is the open page.
  testWidgets('the version reads in the selected ink on Settings', (
    tester,
  ) async {
    Color? ink(String text) =>
        tester.widget<Text>(find.text(text)).style?.color;
    await pumpMenu(tester, active: 6);
    expect(ink('v9.9.9+1'), ink('Settings'));

    await pumpMenu(tester);
    expect(ink('v9.9.9+1'), isNot(ink('Settings')));
  });
}
