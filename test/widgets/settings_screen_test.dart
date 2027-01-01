import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/widgets/ui/ui_dialog.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/screens/settings_screen.dart';
import 'package:rarm/models/home_index.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/library_folders.dart';
import 'package:rarm/services/play_view.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/phone_header.dart';
import 'package:rarm/widgets/settings_pages.dart';
import 'package:rarm/widgets/system_settings_section.dart';
import 'package:rarm/widgets/ui/ui_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Library extends Library {
  final _systems = <SystemSummary>[];

  void scanned(String name, int games) {
    _systems.add(SystemSummary(
        systemPath: p.join('roms', name),
        systemId: name,
        name: name,
        consoleId: null,
        totalGames: games,
        gamesScanned: 0,
        gamesWithAchievements: 0,
        totalSizeBytes: 0,
        lastScanned: null));
    notifyListeners();
  }

  // The made-up folder would count as unplugged.
  @override
  Future<void> refreshMissingSystems() async {}

  @override
  Future<List<SystemSummary>> summaries() async => _systems;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    settingsPageListenable.value = null;
  });

  Widget host(Widget child) =>
      MaterialApp(
        theme: uiTheme(UiTokens.standard),
        // The app root's own wrapper.
        builder: (_, child) => PhoneFormTheme(child: child!),
        home: child,
      );

  Future<void> pumpWide(WidgetTester tester, [SettingsPage? page]) async {
    settingsPageListenable.value = page;
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(const SettingsScreen()));
    await tester.pump();
  }

  // Settings stays mounted behind the other tabs, so a scan has to reach it.
  testWidgets('a scan updates the game count and the Systems tab',
      (tester) async {
    libraryFoldersListenable.value = ['roms'];
    addTearDown(() => libraryFoldersListenable.value = const []);
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final library = _Library();
    settingsPageListenable.value = SettingsPage.library;
    await tester.pumpWidget(host(SettingsScreen(library: library)));
    await tester.pumpAndSettle();

    library.scanned('snes', 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text(LibraryFolderStrings.counts(1, 1)), findsOneWidget);

    await tester.tap(find.text(SettingsStrings.systems));
    await tester.pumpAndSettle();
    library.scanned('zz-new', 1200);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('zz-new'), findsWidgets);
  });

  testWidgets('deleting and restoring data wait for a running job', (
    tester,
  ) async {
    await pumpWide(tester, SettingsPage.data);
    ScanProgress.instance.publish(running: true, title: 'Combining');
    addTearDown(ScanProgress.instance.stop);
    for (final button in [
      SettingsStrings.deleteDataButton,
      SettingsStrings.restoreButton,
    ]) {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(find.byType(UiDialog), findsNothing);
      expect(find.text(StorageStrings.waitForOther), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.text(button))).clearSnackBars();
      await tester.pumpAndSettle();
    }
  });

  // Each Data button says what it costs on the same row.
  testWidgets('every Data action has its description beside it', (
    tester,
  ) async {
    await pumpWide(tester, SettingsPage.data);

    const pairs = {
      SettingsStrings.backupButton: SettingsStrings.backupTooltip,
      SettingsStrings.restoreButton: SettingsStrings.restoreTooltip,
      SettingsStrings.deleteDataButton: SettingsStrings.deleteDataTooltip,
    };
    for (final MapEntry(key: label, value: description) in pairs.entries) {
      final row = find
          .ancestor(of: find.text(description), matching: find.byType(Row))
          .first;
      expect(
        find.descendant(of: row, matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }
    expect(find.textContaining('Import scraped'), findsNothing);
    expect(find.text('Remove missing systems'), findsNothing);
  });

  testWidgets('each mode has its own choices, side by side', (tester) async {
    await initPlayView();
    addTearDown(() {
      cleaningViewListenable.value = PlayView.all;
      playViewListenable.value = const PlayView();
    });
    await pumpWide(tester, SettingsPage.modes);

    final switches = find.descendant(
      of: find
          .ancestor(
              of: find.text(SettingsStrings.duplicatesSwitch),
              matching: find.byType(Row))
          .first,
      matching: find.byType(UiSwitch),
    );
    bool on(int i) => tester.widget<UiSwitch>(switches.at(i)).value;
    expect([on(0), on(1)], [true, false]);

    await tester.tap(switches.at(0));
    await tester.pump();
    expect([on(0), on(1)], [false, false]);

    await tester.tap(switches.at(1));
    await tester.pump();
    expect([on(0), on(1)], [false, true]);
    expect(cleaningViewListenable.value.duplicates, isFalse);
    expect(playViewListenable.value.duplicates, isTrue);
  });

  testWidgets('a wide window keeps the list beside the page', (tester) async {
    await pumpWide(tester);
    expect(find.byType(SystemSettingsSection), findsNothing);
    // The first page is open: its name is in the list and over the page.
    expect(find.text(SettingsPage.accounts.label), findsNWidgets(2));

    await tester.tap(find.text(SettingsPage.systems.label));
    await tester.pump();
    expect(find.byType(SystemSettingsSection), findsOneWidget);
    expect(find.text(SettingsPage.accounts.label), findsOneWidget);
  });

  // Overflow stripes don't show in a profile build, so each page is pumped at
  // the widths it has to fit.
  for (final size in const [
    Size(900, 700),
    Size(1440, 900),
    Size(2576, 1400),
    Size(360, 800),
    Size(800, 360),
    Size(700, 900),
  ]) {
    testWidgets('every page fits at ${size.width.toInt()}px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(const SettingsScreen()));
      for (final page in SettingsPage.values) {
        settingsPageListenable.value = page;
        // Not settled: a page can still be showing its spinner.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: page.name);
      }
    });
  }

  testWidgets('a phone opens a page from the list and goes back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(const SettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text(SettingsStrings.changesSave), findsNothing);

    await tester.tap(find.text(SettingsPage.library.label));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(PhoneHeader),
        matching: find.text(SettingsPage.library.label),
      ),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(TextField).first).height,
        greaterThanOrEqualTo(44));

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text(SettingsPage.data.label), findsOneWidget);
    expect(find.text(SettingsStrings.setupWizardButton), findsOneWidget);
  });
}
