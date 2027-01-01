import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/widgets/ui/ui_dialog.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/screens/settings_screen.dart';
import 'package:rarm/models/home_index.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/library_folders.dart';
import 'package:rarm/services/play_view.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/phone_header.dart';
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
  });

  Widget host(Widget child) =>
      MaterialApp(
        theme: uiTheme(UiTokens.standard),
        // The app root's own wrapper.
        builder: (_, child) => PhoneFormTheme(child: child!),
        home: child,
      );

  Future<void> pumpWide(WidgetTester tester) async {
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
    await pumpWide(tester);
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

  // The Data buttons say what they do but not what it costs, so each one
  // carries its description on the same row. Written as a sweep so an action
  // that loses its line turns this red.
  testWidgets('every Data action has its description beside it', (
    tester,
  ) async {
    await pumpWide(tester);

    const pairs = {
      SettingsStrings.backupButton: SettingsStrings.backupTooltip,
      SettingsStrings.restoreButton: SettingsStrings.restoreTooltip,
      SettingsStrings.deleteDataButton: SettingsStrings.deleteDataTooltip,
      SettingsStrings.setupWizardButton: SettingsStrings.setupHelp,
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

  testWidgets('each mode has its own choices', (tester) async {
    await initPlayView();
    addTearDown(() {
      appModeListenable.value = AppMode.cleaning;
      cleaningViewListenable.value = PlayView.all;
      playViewListenable.value = const PlayView();
    });
    await pumpWide(tester);

    Finder duplicates() => find.descendant(
          of: find
              .ancestor(
                  of: find.text(SettingsStrings.duplicatesSwitch),
                  matching: find.byType(Wrap))
              .first,
          matching: find.byType(UiSwitch),
        );
    bool on() => tester.widget<UiSwitch>(duplicates()).value;

    expect(on(), isTrue);
    await tester.tap(duplicates());
    await tester.pump();
    expect(on(), isFalse);

    await tester.tap(find.text('Kiosk'));
    await tester.pump();
    await tester.tap(duplicates());
    await tester.pump();
    expect(on(), isTrue);
    expect(cleaningViewListenable.value.duplicates, isFalse);
  });

  testWidgets('the header switch flips between General and Systems', (
    tester,
  ) async {
    await pumpWide(tester);
    expect(find.text(SettingsStrings.changesSave), findsOneWidget);
    expect(find.byType(SystemSettingsSection), findsNothing);

    await tester.tap(find.text(SettingsStrings.systems));
    await tester.pump();
    expect(find.byType(SystemSettingsSection), findsOneWidget);
    expect(find.text(SettingsStrings.accountsTitle), findsNothing);
  });

  // Overflow stripes don't show in a profile build, so each desktop width is
  // pumped. The scroll view spans the whole pane (the wheel works over the
  // margins), Reset sits at the end of its row, the Kiosk switches share one
  // right edge with the Layout control, and paired Data buttons line up.
  for (final width in const [900.0, 1440.0, 2576.0]) {
    testWidgets('General lays out at ${width.toInt()}px', (tester) async {
      tester.view.physicalSize = Size(width, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(const SettingsScreen()));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(SingleChildScrollView).first).width,
        width,
      );

      // The test font is wide enough to wrap Reset under its label at 900.
      if (width > 900) {
        final extensions = tester.getRect(
          find.ancestor(
            of: find.text(SettingsStrings.resetExtensionsButton),
            matching: find.byType(Wrap),
          ),
        );
        expect(
          tester
              .getRect(find.text(SettingsStrings.resetExtensionsButton))
              .right,
          extensions.right,
        );
      }

      final layoutRight = tester
          .getRect(find.text(SettingsStrings.layoutGrid).last)
          .right;
      for (final label in [
        SettingsStrings.achievementCountSwitch,
        SettingsStrings.fileTagsSwitch,
      ]) {
        final row = find.ancestor(
          of: find.text(label),
          matching: find.byType(Wrap),
        );
        final switchRect = tester.getRect(
          find.descendant(of: row.first, matching: find.byType(UiSwitch)),
        );
        // The test font wraps the Layout control under its label at 900.
        if (width > 900) {
          expect(switchRect.right, closeTo(layoutRight, 16), reason: label);
        }
      }

      // Below 900 the cards stack and the Data actions take one column.
      if (width > 900) {
        expect(
          tester.getTopLeft(find.text(SettingsStrings.backupButton)).dy,
          tester.getTopLeft(find.text(SettingsStrings.restoreButton)).dy,
        );
      }
    });
  }

  for (final size in const [Size(360, 800), Size(800, 360), Size(700, 900)]) {
    testWidgets('a phone gets thumb-sized full-width controls and phone words '
        'at ${size.width.toInt()}px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(const SettingsScreen()));
      await tester.pumpAndSettle();

      expect(find.text(SettingsStrings.changesSave), findsNothing);
      // The switch sits in the header beside the title.
      expect(
        find.descendant(
          of: find.byType(PhoneHeader),
          matching: find.text(SettingsStrings.generalTab),
        ),
        findsOneWidget,
      );
      // One field per row, each tall enough for a thumb.
      final fields = find.byType(TextField);
      expect(
        tester.getRect(fields.at(1)).top,
        greaterThan(tester.getRect(fields.at(0)).bottom),
      );
      expect(tester.getSize(fields.first).height, 44);
      expect(find.text(SettingsStrings.romTapTitlePhone), findsOneWidget);
      expect(find.text(SettingsStrings.romTapTitle), findsNothing);
      // Delete comes last of the Data buttons.
      double top(String label) => tester.getTopLeft(find.text(label)).dy;
      expect(
        top(SettingsStrings.deleteDataButton),
        greaterThan(top(SettingsStrings.setupWizardButton)),
      );
      final button = find.widgetWithText(
        OutlinedButton,
        SettingsStrings.backupButton,
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));

      await tester.tap(find.text(SettingsStrings.systems));
      await tester.pump();
      expect(find.byType(SystemSettingsSection), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
