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
import 'package:rarm/widgets/ui/ui_progress_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    SetupWizard wizard = const SetupWizard(),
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

  testWidgets('a rejected key blocks the step and saves nothing', (
    tester,
  ) async {
    desktop(tester);
    await open(
      tester,
      SetupWizard(
        verifyCredentials: (u, k) async => throw Exception('HTTP 401'),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('setup-username')), 'player');
    await tester.enterText(find.byKey(const Key('setup-apikey')), 'wrong');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    expect(find.textContaining("Couldn't sign in"), findsOneWidget);
    expect(continueEnabled(tester), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PrefKeys.raUsername), isNull);
    expect(await readApiKey(), '');
  });

  testWidgets('a verified key saves username, key and avatar path', (
    tester,
  ) async {
    desktop(tester);
    await open(
      tester,
      SetupWizard(verifyCredentials: (u, k) async => '/UserPic/Player.png'),
    );
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('setup-username')), 'player');
    await tester.enterText(find.byKey(const Key('setup-apikey')), 'good');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    expect(continueEnabled(tester), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PrefKeys.raUsername), 'player');
    // Checked before readApiKey(), which would migrate a plaintext write away
    // and hide it. Reading the key back is not enough on its own.
    expect(
      prefs.getString(PrefKeys.raApiKey),
      isNull,
      reason: 'the key must never touch the plaintext pref on the way in',
    );
    expect(await readApiKey(), 'good');
    // RA's media host is case-sensitive, so the authoritative path is stored
    // rather than one rebuilt from the typed username.
    expect(prefs.getString(PrefKeys.raAvatarPath), '/UserPic/Player.png');
  });

  testWidgets('credentials entered before skipping are kept', (tester) async {
    desktop(tester);
    await open(
      tester,
      SetupWizard(verifyCredentials: (u, k) async => '/UserPic/Player.png'),
    );
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('setup-username')), 'player');
    await tester.enterText(find.byKey(const Key('setup-apikey')), 'good');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Skip setup'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PrefKeys.raUsername), 'player');
    expect(prefs.getBool(PrefKeys.setupDone), isTrue);
  });

  testWidgets('editing a field after verifying locks Continue again', (
    tester,
  ) async {
    desktop(tester);
    await open(
      tester,
      SetupWizard(verifyCredentials: (u, k) async => '/UserPic/Player.png'),
    );
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('setup-username')), 'player');
    await tester.enterText(find.byKey(const Key('setup-apikey')), 'good');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();
    expect(continueEnabled(tester), isTrue);

    // Typing over a verified name must not carry the old confirmation
    // forward, otherwise the screen says "Signed in as <whatever is typed>"
    // and Continue stays unlocked for a pair that was never checked.
    await tester.enterText(find.byKey(const Key('setup-username')), 'typo');
    await tester.pumpAndSettle();

    expect(continueEnabled(tester), isFalse);
    expect(find.textContaining('Signed in as'), findsNothing);
  });

  testWidgets('the re-lock survives leaving and returning to the step', (
    tester,
  ) async {
    desktop(tester);
    await open(
      tester,
      SetupWizard(verifyCredentials: (u, k) async => '/UserPic/Player.png'),
    );
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('setup-username')), 'player');
    await tester.enterText(find.byKey(const Key('setup-apikey')), 'good');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    // Dropping focus lets the PageView discard the step's state, so anything
    // the step remembered about being verified is gone on the way back.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();

    // Still verified: the text matches the pair that passed.
    expect(continueEnabled(tester), isTrue);
    expect(find.textContaining('Signed in as player'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('setup-username')), 'typo');
    await tester.pumpAndSettle();

    expect(continueEnabled(tester), isFalse);
    expect(find.textContaining('Signed in as'), findsNothing);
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

    await open(tester, const SetupWizard(initialStep: 4));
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

    await open(tester, const SetupWizard(initialStep: 4));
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

    await open(tester, const SetupWizard(initialStep: 4));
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

    expect(find.text('Step 3 of 5'), findsOneWidget);
    final bar = find.byType(WizardStepBar);
    expect(find.descendant(of: bar, matching: find.byIcon(Icons.check)),
        findsNWidgets(2));
    expect(
        tester.widget<UiProgressBar>(
            find.descendant(of: bar, matching: find.byType(UiProgressBar))).value,
        3 / 5);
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

    await open(tester, const SetupWizard(initialStep: 3));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kiosk'));
    await tester.pumpAndSettle();

    expect(appModeListenable.value, AppMode.gaming);
  });

  testWidgets('the scan step swaps Continue for the scan choices', (
    tester,
  ) async {
    await open(tester, const SetupWizard(initialStep: 4));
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

    expect(find.text('Step 1 of 5, next: Account'), findsOneWidget);
    expect(find.text('Style'), findsNothing);
    final go = tester.getRect(find.widgetWithText(UiButton, 'Continue'));
    expect((go.left, go.right, go.bottom), (16, 344, 784));
    expect(tester.takeException(), isNull);
  });

  // Every step on a small phone, upright and on its side, with no overflow.
  for (final size in const [Size(360, 640), Size(800, 360)]) {
    for (var step = 0; step < 5; step++) {
      testWidgets('step $step fits ${size.width.toInt()} wide', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await open(tester, SetupWizard(initialStep: step));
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
