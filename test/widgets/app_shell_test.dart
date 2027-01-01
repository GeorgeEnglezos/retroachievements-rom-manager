import 'package:material_ui/material_ui.dart';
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
import 'package:rarm/widgets/phone_header.dart';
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

  Finder nav(String label) => find.widgetWithText(InkWell, label);

  int index(WidgetTester tester) =>
      tester.widget<IndexedStack>(find.byType(IndexedStack).first).index!;

  // Opens the More sheet and picks [label] from it.
  Future<void> pickFromMore(WidgetTester tester, String label) async {
    await tester.tap(nav('More'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(nav(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('phone nav names four tabs and keeps the rest behind More', (
    tester,
  ) async {
    sizePhone(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    for (final name in const ['Home', 'Library', 'Play next', 'Cull', 'More']) {
      expect(nav(name), findsOneWidget, reason: name);
    }
    expect(nav('Storage'), findsNothing);

    for (final (name, i) in const [('Storage', 4), ('Logs', 5), ('Settings', 6)]) {
      await pickFromMore(tester, name);
      expect(index(tester), i);
    }
  });

  testWidgets('Back closes what is open in a tab, then goes Home, then leaves', (
    tester,
  ) async {
    sizePhone(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();
    bool leaves() => (tester.widget(find.byWidgetPredicate((w) => w is PopScope).first)
            as PopScope)
        .canPop;
    expect(leaves(), isTrue);

    await pickFromMore(tester, 'Storage');
    expect(leaves(), isFalse);

    var open = true;
    final own = shellTabBack[kStorageDest];
    shellTabBack[kStorageDest] = () {
      final was = open;
      open = false;
      return was;
    };
    addTearDown(() => own == null
        ? shellTabBack.remove(kStorageDest)
        : shellTabBack[kStorageDest] = own);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(index(tester), kStorageDest);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(index(tester), 0);
    expect(leaves(), isTrue);
  });

  testWidgets('gaming mode shows its four tabs without More', (tester) async {
    sizePhone(tester);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    appModeListenable.value = AppMode.gaming;
    await tester.pump();

    for (final name in const ['Home', 'Library', 'Play next', 'Settings']) {
      expect(nav(name), findsOneWidget, reason: name);
    }
    for (final name in const ['Cull', 'More']) {
      expect(nav(name), findsNothing, reason: name);
    }
  });

  testWidgets('a hidden tab is left behind, and returned to on the way back', (
    tester,
  ) async {
    sizePhone(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    // Cull (index 3) is a cleaning-only destination.
    await tester.tap(nav('Cull'));
    await tester.pump();
    expect(index(tester), 3);

    appModeListenable.value = AppMode.gaming;
    await tester.pump();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);

    appModeListenable.value = AppMode.cleaning;
    await tester.pump();
    expect(index(tester), 3);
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
    addTearDown(() => cleaningViewListenable.value = PlayView.all);
    cleaningViewListenable.value = PlayView.all.copyWith(hot: false);
    await tester.pump();
    final after = tester.widget(find.byType(HomeScreen, skipOffstage: false));

    expect(identical(before, after), isFalse);
  });

  testWidgets('landscape phone shows the rail and drops the page header', (
    tester,
  ) async {
    sizeLandscapePhone(tester);
    await tester.pumpWidget(androidShell());
    await tester.pump();

    expect(find.byKey(const Key('landscape_rail')), findsOneWidget);
    expect(find.widgetWithText(PhoneHeader, 'Home'), findsNothing);

    // Nav still switches destinations from the rail (Library = index 1).
    await tester.tap(find.byTooltip('Library'));
    await tester.pump();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 1);
  });

  testWidgets('every tab fits in the landscape rail without scrolling', (
    tester,
  ) async {
    // The Realme on its side: 360 less the status bar.
    tester.view.physicalSize = const Size(800, 336);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(androidShell());
    await tester.pump();

    final rail = tester.getRect(find.byKey(const Key('landscape_rail')));
    final last = tester.getRect(find.byTooltip('Settings').first);
    expect(last.bottom, lessThanOrEqualTo(rail.bottom));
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

  testWidgets('portrait phone shows the page header and no rail', (
    tester,
  ) async {
    sizePhone(tester);
    await tester.pumpWidget(androidShell());
    await tester.pump();

    expect(find.byKey(const Key('landscape_rail')), findsNothing);
    expect(find.widgetWithText(PhoneHeader, 'Home'), findsOneWidget);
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
    expect(find.byType(PhoneHeader), findsNothing);
  });

  testWidgets('Ctrl+B shrinks the menu, remembers it, and expands it', (
    tester,
  ) async {
    sizeDesktop(tester);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    await press(tester, [LogicalKeyboardKey.controlLeft]);
    expect(tester.getSize(find.byType(SideMenu)).width, SideMenu.iconsWidth);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PrefKeys.sideMenuHidden), isTrue);

    await press(tester, [LogicalKeyboardKey.controlLeft]);
    expect(tester.getSize(find.byType(SideMenu)).width, SideMenu.width);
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
