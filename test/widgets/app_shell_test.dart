import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/play_view.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:rarm/services/side_menu.dart';
import 'package:rarm/screens/home_screen.dart';
import 'package:rarm/screens/setup_wizard.dart';
import 'package:rarm/widgets/app_shell.dart';
import 'package:rarm/widgets/side_menu.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appModeListenable.value = AppMode.cleaning;
    sideMenuHiddenListenable.value = false;
  });
  tearDown(() {
    appModeListenable.value = AppMode.cleaning;
    sideMenuHiddenListenable.value = false;
    playViewListenable.value = const PlayView();
  });

  void sizePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  // A phone held sideways: short side < 600 and wider than tall.
  void sizeLandscapePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  // The landscape rail is Android-only; the shell reads Theme.platform, so
  // tests pick the platform here instead of touching foundation debug vars.
  Widget androidShell() => MaterialApp(
    theme: ThemeData(platform: TargetPlatform.android),
    home: const AppShell(),
  );

  testWidgets('phone nav names every destination for a screen reader', (
    tester,
  ) async {
    // The bottom bar is icon-only, so the destination name exists nowhere on
    // screen. Without these labels it is seven unnamed buttons under TalkBack.
    final semantics = tester.ensureSemantics();
    sizePhone(tester);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    for (final name in const [
      'Home',
      'Library',
      'Play next',
      'Cull',
      'Storage',
      'Logs',
      'Settings',
    ]) {
      expect(find.bySemanticsLabel(name), findsWidgets, reason: name);
    }
    semantics.dispose();
  });

  testWidgets('gaming mode drops the maintenance destinations', (tester) async {
    final semantics = tester.ensureSemantics();
    sizePhone(tester);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    appModeListenable.value = AppMode.gaming;
    await tester.pump();

    for (final name in const ['Home', 'Library', 'Play next', 'Settings']) {
      expect(find.bySemanticsLabel(name), findsWidgets, reason: name);
    }
    for (final name in const ['Cull', 'Storage', 'Logs']) {
      expect(find.bySemanticsLabel(name), findsNothing, reason: name);
    }
    semantics.dispose();
  });

  testWidgets('a hidden tab is left behind, and returned to on the way back', (
    tester,
  ) async {
    sizePhone(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    // Tap Logs (index 5), a cleaning-only destination.
    await tester.tap(find.byIcon(Icons.article_outlined));
    await tester.pump();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 5);

    appModeListenable.value = AppMode.gaming;
    await tester.pump();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);

    appModeListenable.value = AppMode.cleaning;
    await tester.pump();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 5);
  });

  testWidgets('a settings change rebuilds the screens under the shell', (
    tester,
  ) async {
    // The screens live in an IndexedStack and are never popped, so the only
    // thing that carries a mode or play-view change down to them is this
    // rebuild. Const children would be canonicalized to one instance and
    // Element.updateChild would skip the whole subtree.
    sizePhone(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    final before = tester.widget(find.byType(HomeScreen, skipOffstage: false));
    playViewListenable.value = const PlayView(hot: false);
    await tester.pump();
    final after = tester.widget(find.byType(HomeScreen, skipOffstage: false));

    expect(identical(before, after), isFalse);
  });

  testWidgets('landscape phone shows the rail and drops the top title bar', (
    tester,
  ) async {
    sizeLandscapePhone(tester);
    await tester.pumpWidget(androidShell());
    await tester.pump();

    expect(find.byKey(const Key('landscape_rail')), findsOneWidget);
    // The tab-title strip belongs to the portrait layout; landscape drops it.
    expect(find.byKey(const Key('top_title')), findsNothing);

    // Nav still switches destinations from the rail (Library = index 1).
    await tester.tap(find.byTooltip('Library'));
    await tester.pump();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 1);
  });

  testWidgets('first run opens setup as a modal over the shell', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AppShell(showSetup: true)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(SetupWizard), findsOneWidget);
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('portrait phone keeps the top title and shows no rail', (
    tester,
  ) async {
    sizePhone(tester);
    await tester.pumpWidget(androidShell());
    await tester.pump();

    expect(find.byKey(const Key('landscape_rail')), findsNothing);
    expect(find.byKey(const Key('top_title')), findsOneWidget);
  });

  void sizeDesktop(WidgetTester tester) {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> press(WidgetTester tester, List<LogicalKeyboardKey> mods) async {
    for (final m in mods) {
      await tester.sendKeyDownEvent(m);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    for (final m in mods.reversed) {
      await tester.sendKeyUpEvent(m);
    }
    await tester.pump();
  }

  testWidgets('desktop shows the side menu instead of the phone bars', (
    tester,
  ) async {
    sizeDesktop(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    expect(find.byType(SideMenu), findsOneWidget);
    expect(find.byKey(const Key('top_title')), findsNothing);
  });

  testWidgets('Ctrl+B hides the menu, remembers it, and brings it back', (
    tester,
  ) async {
    sizeDesktop(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    await press(tester, [LogicalKeyboardKey.controlLeft]);
    expect(find.byType(SideMenu), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PrefKeys.sideMenuHidden), isTrue);

    await press(tester, [LogicalKeyboardKey.controlLeft]);
    expect(find.byType(SideMenu), findsOneWidget);
  });

  testWidgets('Ctrl+Alt+B is left to the filter panel', (tester) async {
    sizeDesktop(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    await press(tester, [
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
    ]);
    expect(find.byType(SideMenu), findsOneWidget);
    expect(sideMenuHiddenListenable.value, isFalse);
  });

  testWidgets('Ctrl+B does nothing on a phone layout', (tester) async {
    sizePhone(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    await press(tester, [LogicalKeyboardKey.controlLeft]);
    expect(sideMenuHiddenListenable.value, isFalse);
  });
}
