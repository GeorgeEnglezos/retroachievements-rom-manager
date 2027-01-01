import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/library_folders.dart';
import 'package:rarm/screens/home_screen.dart';
import 'package:rarm/screens/setup_wizard.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/credentials.dart';
import 'package:rarm/services/emulator_finder.dart';
import 'package:rarm/services/emulator_store.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:rarm/services/secret_store.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/scan_settings.dart';
import 'package:rarm/services/scraper/frontend_import.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:rarm/widgets/ui/ui_check_row.dart';
import 'package:rarm/widgets/ui/ui_progress_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_screenscraper.dart';

Future<List<EmulatorOffer>> _noEmulators() async => const [];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    SecretStore.resetForTest();
  });

  // The wizard is a modal, so every test opens it the way the app does: over
  // a live route it pops back to when finished.
  Future<void> open(
    WidgetTester tester, [
    SetupWizard wizard = const SetupWizard(findEmulators: _noEmulators),
  ]) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: uiTheme(UiTokens.standard),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSetupWizard(context, wizard),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
  }

  // The default test window gets the phone page; this one gets the modal.
  void desktop(WidgetTester tester) {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  // Continue is disabled by a null onPressed.
  bool continueEnabled(WidgetTester tester) =>
      tester
          .widget<UiButton>(find.widgetWithText(UiButton, 'Continue'))
          .onPressed !=
      null;

  testWidgets('skipping marks setup done so it never shows again', (
    tester,
  ) async {
    await open(tester);
    await tester.pump();

    await tester.tap(find.text('Skip setup'));
    await tester.pumpAndSettle();

    expect(find.byType(SetupWizard), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PrefKeys.setupDone), isTrue);
  });

  testWidgets('starts on the welcome step and can advance', (tester) async {
    await open(tester);
    await tester.pump();

    expect(
      find.text('Welcome to RARM'),
      findsOneWidget,
    );

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Username'), findsOneWidget);
  });

  testWidgets('the library step needs a folder', (tester) async {
    await open(tester, const SetupWizard(initialStep: 2));
    await tester.pumpAndSettle();
    expect(continueEnabled(tester), isFalse);
  });

  testWidgets('back returns to the previous step', (tester) async {
    await open(tester);
    await tester.pump();

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();

    expect(
      find.text('Welcome to RARM'),
      findsOneWidget,
    );
  });

  Finder button(String label) => find.widgetWithText(UiButton, label);

  Future<void> signIn(WidgetTester tester, String key) async {
    await tester.enterText(find.byType(TextField).first, 'player');
    await tester.enterText(find.byType(TextField).last, key);
    await tester.pump();
    await tester.tap(find.text(ArtworkStrings.signIn));
    await tester.pumpAndSettle();
  }

  testWidgets('the accounts step goes on with an account and without one',
      (tester) async {
    desktop(tester);
    await open(
      tester,
      SetupWizard(
        initialStep: 1,
        verifyCredentials: (u, k) async => k == 'good'
            ? '/UserPic/Player.png'
            : throw const RaHttpException(401),
      ),
    );
    await tester.pumpAndSettle();

    await signIn(tester, 'wrong');
    expect(find.text(WizardStrings.credentialsRejected), findsOneWidget);
    expect(await savedCredentials(), isNull);
    expect(button('Continue'), findsNothing);
    expect(button(WizardStrings.continueWithoutAccount), findsOneWidget);

    await signIn(tester, 'good');
    expect(await savedCredentials(), ('player', 'good'));
    expect(button(WizardStrings.continueWithoutAccount), findsNothing);
    expect(button('Continue'), findsOneWidget);

    await tester.tap(find.text(ArtworkStrings.signOut));
    await tester.pumpAndSettle();
    await tester.tap(button(WizardStrings.continueWithoutAccount));
    await tester.pumpAndSettle();
    expect(find.text('Your library'), findsOneWidget);
  });

  testWidgets('ScreenScraper can be signed in to during setup', (tester) async {
    desktop(tester);
    final site = FakeScreenScraper();
    await open(
      tester,
      SetupWizard(
        initialStep: 1,
        downloads: ArtworkDownloads(screenScraper: site),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(ArtworkStrings.optional), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(2), 'player');
    await tester.enterText(find.byType(TextField).at(3), 'secret');
    await tester.pump();
    await tester.tap(find.text(ArtworkStrings.signIn).last);
    await tester.pumpAndSettle();
    expect(site.ready, isTrue);
    // It is for artwork only, so there is still no account for achievements.
    expect(button(WizardStrings.continueWithoutAccount), findsOneWidget);
  });

  group('emulators', () {
    EmulatorOffer offer(String kind, String path, {Emulator? moved}) =>
        EmulatorOffer(FoundEmulator(kind, path), path, moved: moved);
    bool ticked(WidgetTester tester, String title) => tester
        .widget<UiCheckRow>(find.widgetWithText(UiCheckRow, title).first)
        .value!;

    testWidgets('Continue adds the ticked ones, one of each kind to start with',
        (tester) async {
      desktop(tester);
      await open(
        tester,
        SetupWizard(
          initialStep: 3,
          findEmulators: () async =>
              [offer('xemu', 'a'), offer('xemu', 'b'), offer('cemu', 'c')],
        ),
      );
      await tester.pumpAndSettle();
      expect(
          [for (final t in 'abc'.split('')) ticked(tester, t)],
          [true, false, true]);

      await tester.tap(find.text('b').first);
      await tester.pump();
      expect(button(WizardStrings.addAndContinue(3)), findsOneWidget);
      await tester.tap(find.text('a').first);
      await tester.pump();
      expect(await EmulatorStore.emulators(), isEmpty);

      await tester.tap(button(WizardStrings.addAndContinue(2)));
      await tester.pumpAndSettle();
      expect([for (final e in await EmulatorStore.emulators()) e.exePath],
          ['b', 'c']);
      expect(find.text('Pick a style'), findsOneWidget);
    });

    testWidgets('a moved one takes its new path, a second copy stays unticked',
        (tester) async {
      desktop(tester);
      final gone = Emulator(
          id: 'kept', name: 'Mine', exePath: 'old', kindId: 'xemu');
      final here = Emulator(
          id: 'here', name: 'Cemu', exePath: 'c1', kindId: 'cemu');
      await EmulatorStore.addEmulator(gone);
      await EmulatorStore.addEmulator(here);
      await open(
        tester,
        SetupWizard(
          initialStep: 3,
          findEmulators: () async =>
              [offer('xemu', 'new', moved: gone), offer('cemu', 'c2')],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(WizardStrings.emulatorsAdded), findsOneWidget);
      expect(ticked(tester, 'Mine'), isTrue);
      expect(ticked(tester, 'c2'), isFalse);
      await tester.tap(button(WizardStrings.addAndContinue(1)));
      await tester.pumpAndSettle();
      expect(
          {for (final e in await EmulatorStore.emulators()) e.id: e.exePath},
          {'kept': 'new', 'here': 'c1'});
    });

    testWidgets('finding none, or a search that fails, does not stop setup',
        (tester) async {
      desktop(tester);
      await open(
        tester,
        SetupWizard(
            initialStep: 3, findEmulators: () async => throw Exception('no')),
      );
      await tester.pumpAndSettle();
      expect(
          find.text(SettingsStrings.noNewEmulatorsInstalled), findsOneWidget);
      await tester.tap(button('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Pick a style'), findsOneWidget);
    });
  });

  testWidgets('the last step says what a scan does without an account',
      (tester) async {
    await open(
      tester,
      SetupWizard(
        initialStep: 5,
        downloads: ArtworkDownloads(
            screenScraper: FakeScreenScraper(user: 'player')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(WizardStrings.readyWithoutAccount(const [])),
        findsOneWidget);
    expect(find.text(WizardStrings.readyCovers), findsOneWidget);
  });

  testWidgets('the last step speaks of achievements with an account',
      (tester) async {
    await saveAccount('player', 'good', '/UserPic/Player.png');
    await open(tester, const SetupWizard(initialStep: 5));
    await tester.pumpAndSettle();
    expect(find.text(WizardStrings.readyBody(const [])), findsOneWidget);
  });

  testWidgets('correcting a console mapping persists an override', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('setup_wizard_test');
    libraryFoldersListenable.value = [root.path];
    addTearDown(() => libraryFoldersListenable.value = const []);
    addTearDown(() => root.deleteSync(recursive: true));
    Directory(p.join(root.path, 'Mystery System')).createSync();

    // The step lists real directories, and dart:io futures only complete on the
    // real event loop; outside runAsync the folder walk never finishes. Poll
    // rather than sleeping a fixed span, which races a loaded CI box.
    await tester.runAsync(() async {
      await open(
        tester,
        SetupWizard(
          verifyCredentials: (u, k) async => '/UserPic/Player.png',
          initialStep: 2,
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (find.text('Mystery System').evaluate().isEmpty) {
        if (DateTime.now().isAfter(deadline)) {
          fail('folder row never appeared');
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    expect(find.text('Mystery System'), findsOneWidget);

    // Pick an explicit console for the folder the name-matcher can't place.
    await tester.tap(find.byKey(const Key('console-Mystery System')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Game Boy').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Game Boy').last);
    await tester.pumpAndSettle();

    final overrides = await ScanSettings.folderConsoleOverrides();
    expect(overrides['Mystery System'], 4); // Game Boy
  });

  testWidgets('excluding a folder persists and can be undone', (tester) async {
    final root = Directory.systemTemp.createTempSync('setup_wizard_exclude');
    libraryFoldersListenable.value = [root.path];
    addTearDown(() => libraryFoldersListenable.value = const []);
    addTearDown(() => root.deleteSync(recursive: true));
    Directory(p.join(root.path, 'BIOS')).createSync();

    await tester.runAsync(() async {
      await open(
        tester,
        SetupWizard(
          verifyCredentials: (u, k) async => '/UserPic/Player.png',
          initialStep: 2,
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (find.text('BIOS').evaluate().isEmpty) {
        if (DateTime.now().isAfter(deadline)) fail('folder row never appeared');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    // Ticked means "scan this folder", so a fresh folder starts checked.
    bool checked() =>
        tester.widget<Checkbox>(find.byKey(const Key('exclude-BIOS'))).value!;
    expect(checked(), isTrue);

    await tester.tap(find.byKey(const Key('exclude-BIOS')));
    await tester.pumpAndSettle();

    expect(await ScanSettings.ignoredFolders(), ['BIOS']);
    expect(checked(), isFalse);
    // Still listed, so the exclusion is not a one-way door.
    expect(find.text('BIOS'), findsOneWidget);
    expect(find.text('Excluded, not scanned'), findsOneWidget);

    await tester.tap(find.byKey(const Key('exclude-BIOS')));
    await tester.pumpAndSettle();

    expect(await ScanSettings.ignoredFolders(), isEmpty);
    expect(checked(), isTrue);
  });

  testWidgets('re-enabling a folder counts its ROMs again', (tester) async {
    final root = Directory.systemTemp.createTempSync('setup_wizard_recount');
    libraryFoldersListenable.value = [root.path];
    addTearDown(() => libraryFoldersListenable.value = const []);
    addTearDown(() => root.deleteSync(recursive: true));
    final system = Directory(p.join(root.path, 'Game Boy'))..createSync();
    File(p.join(system.path, 'demo.gb')).writeAsStringSync('x');

    await tester.runAsync(() async {
      await open(
        tester,
        SetupWizard(
          verifyCredentials: (u, k) async => '/UserPic/Player.png',
          initialStep: 2,
          findArtwork: (r, paths) async => const [],
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (find.text('1 ROM').evaluate().isEmpty) {
        if (DateTime.now().isAfter(deadline)) fail('initial count never landed');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }

      await tester.tap(find.byKey(const Key('exclude-Game Boy')));
      await tester.pumpAndSettle();
      expect(find.text('Excluded, not scanned'), findsOneWidget);

      // Re-enabling must walk the folder again. Without that the row keeps the
      // cleared count and sits on "counting..." forever.
      await tester.tap(find.byKey(const Key('exclude-Game Boy')));
      final recount = DateTime.now().add(const Duration(seconds: 5));
      while (find.text('1 ROM').evaluate().isEmpty) {
        if (DateTime.now().isAfter(recount)) fail('count stuck after re-enable');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    expect(find.text('1 ROM'), findsOneWidget);
    expect(find.text('counting…'), findsNothing);
  });

  testWidgets('artwork from other apps is listed during setup and imported '
      'only on the button', (tester) async {
    final root = Directory.systemTemp.createTempSync('setup_wizard_artwork');
    libraryFoldersListenable.value = [root.path];
    addTearDown(() => libraryFoldersListenable.value = const []);
    addTearDown(() => root.deleteSync(recursive: true));
    final system = Directory(p.join(root.path, 'Game Boy'))..createSync();
    final rom = File(p.join(system.path, 'demo.gb'))..writeAsStringSync('x');

    // Finding and matching have their own tests; what matters here is that the
    // wizard hands over the ROMs the walk found, before any scan has run.
    List<String>? seenRoots;
    Set<String>? seenPaths;
    final stored = <String>[];
    await tester.runAsync(() async {
      await open(
        tester,
        SetupWizard(
          verifyCredentials: (u, k) async => '/UserPic/Player.png',
          initialStep: 2,
          findArtwork: (r, paths) async {
            seenRoots = r;
            seenPaths = paths;
            return const [
              FrontendImport(
                frontendId: 'es-de',
                name: 'ES-DE',
                folders: [],
                games: [ScrapedGame(romPath: 'demo.gb', title: 'Demo')],
                systems: {'Game Boy'},
              ),
            ];
          },
          storeArtwork: (i) async => stored.addAll(i.map((e) => e.frontendId)),
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (find.text('ES-DE').evaluate().isEmpty) {
        if (DateTime.now().isAfter(deadline)) fail('the list never appeared');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    expect(seenRoots, [root.path]);
    expect(seenPaths, contains(rom.path));
    expect(stored, isEmpty);

    await tester.ensureVisible(find.text(ArtworkStrings.importFrom(const ['ES-DE'])));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ArtworkStrings.importFrom(const ['ES-DE'])));
    await tester.pumpAndSettle();
    expect(stored, ['es-de']);
    expect(find.text(ArtworkStrings.imported(1)), findsOneWidget);
    expect(find.text('ES-DE'), findsNothing);
  });

  testWidgets('starting the first scan queues it for the home screen', (
    tester,
  ) async {
    firstScanRequest.value = false;
    addTearDown(() => firstScanRequest.value = false);

    await open(tester, const SetupWizard(initialStep: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start scan'));
    await tester.pump();

    expect(firstScanRequest.value, isTrue);
  });

  testWidgets('choosing later finishes setup without queuing a scan', (
    tester,
  ) async {
    firstScanRequest.value = false;
    addTearDown(() => firstScanRequest.value = false);

    await open(tester, const SetupWizard(initialStep: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Later'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(firstScanRequest.value, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PrefKeys.setupDone), isTrue);
  });

  testWidgets('finishing closes the modal back onto the page under it', (
    tester,
  ) async {
    addTearDown(() => firstScanRequest.value = false);

    await open(tester, const SetupWizard(initialStep: 5));
    await tester.pumpAndSettle();
    expect(find.text('Ready for the first scan'), findsOneWidget);

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();

    expect(find.byType(SetupWizard), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  // Done steps are filled and ticked, the current one filled and bold, the
  // rest empty.
  testWidgets('the step bar shows the steps done so far', (tester) async {
    desktop(tester);
    await open(tester, const SetupWizard(initialStep: 2));
    await tester.pumpAndSettle();

    expect(find.text('Step 3 of 6'), findsOneWidget);
    final bar = find.byType(WizardStepBar);
    expect(find.descendant(of: bar, matching: find.byIcon(Icons.check)),
        findsNWidgets(2));
    expect(
        tester.widget<UiProgressBar>(
            find.descendant(of: bar, matching: find.byType(UiProgressBar))).value,
        3 / 6);
    final current = tester.widget<Text>(
        find.descendant(of: bar, matching: find.text('Library')));
    expect(current.style?.fontWeight, FontWeight.w700);
  });

  testWidgets('the first step has no Back', (tester) async {
    await open(tester);
    await tester.pumpAndSettle();
    expect(find.text('Back'), findsNothing);
  });

  testWidgets('picking Kiosk on the style step saves the mode', (tester) async {
    addTearDown(() => appModeListenable.value = AppMode.cleaning);

    await open(tester, const SetupWizard(initialStep: 4));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kiosk'));
    await tester.pumpAndSettle();

    expect(appModeListenable.value, AppMode.gaming);
  });

  testWidgets('the scan step swaps Continue for the scan choices', (
    tester,
  ) async {
    await open(tester, const SetupWizard(initialStep: 5));
    await tester.pumpAndSettle();

    // One set of actions, in the footer: no dead Continue beside them.
    expect(find.text('Continue'), findsNothing);
    expect(find.text('Start scan'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
  });

  testWidgets('restore on the welcome step asks before replacing anything', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Restore from backup'));
    await tester.pumpAndSettle();
    expect(find.text('Restore from backup?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Restore from backup?'), findsNothing);
    expect(find.byType(SetupWizard), findsOneWidget);
  });

  testWidgets('a phone gets a full page naming this step and the next', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    await tester.pumpAndSettle();

    expect(find.text('Step 1 of 6, next: Accounts'), findsOneWidget);
    expect(find.text('Style'), findsNothing);
    final go = tester.getRect(find.widgetWithText(UiButton, 'Continue'));
    expect((go.left, go.right, go.bottom), (16, 344, 784));
    expect(tester.takeException(), isNull);
  });

  // Every step on a small phone, upright and on its side, with no overflow.
  for (final size in const [Size(360, 640), Size(800, 360)]) {
    for (var step = 0; step < 6; step++) {
      testWidgets('step $step fits ${size.width.toInt()} wide', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await open(
          tester,
          SetupWizard(
            initialStep: step,
            downloads: ArtworkDownloads(screenScraper: FakeScreenScraper()),
            findEmulators: () async => [
              for (final kind in ['xemu', 'cemu'])
                EmulatorOffer(
                    FoundEmulator(kind, '/a/long/way/down/to/the/$kind'), kind),
            ],
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('device Back goes one step back, then closes', (tester) async {
    await open(tester, const SetupWizard(initialStep: 1));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Welcome to RARM'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SetupWizard), findsNothing);
  });

  // The folder table stacks name over
  // count there, and an excluded row must still fit.
  testWidgets('the folder step lays out on a phone', (tester) async {
    tester.view.physicalSize = const Size(380, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('setup_wizard_phone');
    libraryFoldersListenable.value = [root.path];
    addTearDown(() => libraryFoldersListenable.value = const []);
    addTearDown(() => root.deleteSync(recursive: true));
    Directory(p.join(root.path, 'Handheld')).createSync();

    await tester.runAsync(() async {
      await open(
        tester,
        SetupWizard(
          initialStep: 2,
          findArtwork: (r, paths) async => const [],
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (find.text('Handheld').evaluate().isEmpty) {
        if (DateTime.now().isAfter(deadline)) fail('folder row never appeared');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('exclude-Handheld')));
    await tester.pumpAndSettle();
    expect(find.text('Excluded, not scanned'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // The full page covers the app's own message area.
  testWidgets('a message shows on top of the phone page', (tester) async {
    ScanProgress.instance.publish(running: true, title: 'Scanning');
    addTearDown(ScanProgress.instance.stop);
    await open(tester, const SetupWizard(initialStep: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text(LibraryFolderStrings.add));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar).hitTestable(), findsOneWidget);
  });

  // The modal hugs a short step instead of stretching to the window, and a
  // long folder list scrolls inside it rather than overflowing. Overflow
  // stripes don't show in a profile build, so each width is pumped.
  for (final width in const [900.0, 1440.0, 2576.0]) {
    testWidgets('the modal hugs its step at ${width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await open(tester);
      await tester.pumpAndSettle();
      final welcome = tester.getRect(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first);
      expect(welcome.height, lessThan(900 * 0.85));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long folder list scrolls inside the modal at '
        '${width.toInt()}px', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final root = Directory.systemTemp.createTempSync('setup_wizard_widths');
    libraryFoldersListenable.value = [root.path];
    addTearDown(() => libraryFoldersListenable.value = const []);
      addTearDown(() => root.deleteSync(recursive: true));
      for (var i = 0; i < 30; i++) {
        Directory(p.join(root.path, 'Console $i')).createSync();
      }

      await tester.runAsync(() async {
        await open(
          tester,
          SetupWizard(
            initialStep: 2,
            findArtwork: (r, paths) async => const [],
          ),
        );
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (find.text('Console 0').evaluate().isEmpty) {
          if (DateTime.now().isAfter(deadline)) fail('folders never appeared');
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first).bottom, lessThan(900));
      expect(find.text('Continue'), findsOneWidget);
      expect(tester.getRect(find.text('Continue')).bottom, lessThan(900));
    });
  }

  testWidgets('tapping outside does not dismiss it', (tester) async {
    await open(tester);
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();

    expect(find.byType(SetupWizard), findsOneWidget);
  });
}
