import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/rom_version.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/n3ds_files.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/widgets/game_detail_dialog.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:rarm/widgets/phone_header.dart';
import 'package:rarm/widgets/ui/ui_progress_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';
import '../support/switch_image.dart';

RomResult _disc(String name) =>
    RomResult(filePath: 'psx/$name', fileName: name)
      ..status = RomStatus.notFetched;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('a 3DS file is looked at again on return to the app',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('n3dslive');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => dir.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      clearN3dsFiles();
      dir.deleteSync(recursive: true);
    });

    // A cartridge image with one game, whose label and data say [readable].
    final cci = File(p.join(dir.path, 'Sample Quest.cci'));
    void write({required bool readable}) {
      final b = ByteData(0x600);
      final bytes = b.buffer.asUint8List();
      bytes.setAll(0x100, 'NCSD'.codeUnits);
      b.setUint32(0x108, 0x100, Endian.little);
      b.setUint32(0x10C, 0x00040000, Endian.little);
      b.setUint32(0x120, 1, Endian.little);
      bytes.setAll(0x300, 'NCCH'.codeUnits);
      b.setUint8(0x38F, readable ? 4 : 0);
      cci.writeAsBytesSync(bytes);
      cci.setLastModifiedSync(DateTime(2020));
    }

    final notice = find.byKey(const Key('n3dsNotice'));
    Future<void> settle(bool Function() done) => tester.runAsync(() async {
          for (var i = 0; i < 100 && !done(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
          }
        });

    write(readable: false);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: GameDetailDialog(
                rom: RomResult(filePath: cci.path, fileName: 'Sample Quest.cci')
                  ..status = RomStatus.localOnly))));
    await settle(() => notice.evaluate().isNotEmpty);
    expect(find.text(N3dsStrings.encryptedBody), findsOneWidget);

    write(readable: true);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(() => notice.evaluate().isEmpty);
    expect(notice, findsNothing);
  });

  test('a 3DS file that won\'t start has a page to say why', () {
    addTearDown(clearN3dsFiles);
    bool opens(String name, N3dsContent content) {
      seedN3dsFile(name, N3dsFile(titleId: '0004000000000100', content: content));
      return canOpenDetail(RomResult(filePath: name, fileName: name)
        ..status = RomStatus.error);
    }

    expect(opens('a.cci', N3dsContent.mislabelled), isTrue);
    expect(opens('b.cci', N3dsContent.encrypted), isTrue);
    expect(opens('c.cia', N3dsContent.readable), isTrue);
    expect(opens('d.cci', N3dsContent.readable), isFalse);
  });

  testWidgets('a 3DS game says why the picked file won\'t start', (tester) async {
    addTearDown(clearN3dsFiles);
    RomResult file(String name, String id, N3dsContent content) {
      seedN3dsFile('3ds/$name', N3dsFile(titleId: id, content: content));
      return RomResult(filePath: '3ds/$name', fileName: name)
        ..status = RomStatus.localOnly;
    }

    final files = [
      file('Sample Quest.cci', '0004000000000100', N3dsContent.readable),
      file('Sample Quest.3ds', '0004000000000100', N3dsContent.mislabelled),
      file('Sample Quest (Europe).cia', '0004000000000100',
          N3dsContent.encrypted),
      file('Sample Quest Update v1.2.cia', '0004000E00000100',
          N3dsContent.readable),
      file('Sample Quest Update v1.3.cia', '0004000E00000100',
          N3dsContent.mislabelled),
    ];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: GameDetailDialog(rom: files.first, discs: files))));
    await tester.pump();
    expect(find.text('Sample Quest'), findsOneWidget);
    expect(find.byKey(const Key('n3dsNotice')), findsNothing);
    for (final (tile, label, notice) in [
      ('Game', 'Base .3ds', N3dsStrings.mislabelledBody),
      ('Game', 'Base .cia', N3dsStrings.encryptedBody),
      ('Update', 'Update 1.2', N3dsStrings.installPartBody),
      // RARM can't correct a package, so Storage offers no Fix for it.
      ('Update', 'Update 1.3', N3dsStrings.mislabelledPackageBody),
    ]) {
      await tester.ensureVisible(find.text(tile));
      await tester.tap(find.text(tile));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text(notice), findsOneWidget);
      await tester.tap(find.byTooltip('Close').last);
      await tester.pumpAndSettle();
    }
    expect(find.text('1.3, 2 files'), findsOneWidget);
    expect(find.text('None here'), findsOneWidget, reason: 'no DLC');

    // Kiosk mode has no Storage page to send anyone to.
    appModeListenable.value = AppMode.gaming;
    addTearDown(() => appModeListenable.value = AppMode.cleaning);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: GameDetailDialog(rom: files[1], discs: [files[1]]))));
    await tester.pump();
    expect(find.text(N3dsStrings.mislabelledKioskBody), findsOneWidget);
  });

  group('achievementTypeLabel', () {
    test('the marked RA types are labelled', () {
      // These exact strings are RA's `Type` values; the highlight keys off them.
      expect(achievementTypeLabel('win_condition'), 'Win condition');
      expect(achievementTypeLabel('progression'), 'Progression');
      expect(achievementTypeLabel('missable'), 'Missable');
      // Standard and legacy-null achievements get no marker.
      expect(achievementTypeLabel(null), isNull);
      expect(achievementTypeLabel(''), isNull);
    });
  });

  testWidgets('multi-disc dialog switches the selected disc', (tester) async {
    final discs = [_disc('FF7 (Disc 1).chd'), _disc('FF7 (Disc 2).chd')];
    await tester.pumpWidget(
      MaterialApp(
        home: GameDetailDialog(rom: discs.first, discs: discs),
      ),
    );
    await tester.pump();

    expect(find.text('FF7 (Disc 1).chd'), findsNothing);
    await tester.tap(find.byTooltip('Choose the disc Play starts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disc 2'));
    await tester.pumpAndSettle();
    expect(find.text('Play disc 2'), findsOneWidget);

    await tester.ensureVisible(find.text('Files'));
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('FF7 (Disc 1).chd'), findsOneWidget);
    expect(find.text('FF7 (Disc 2).chd'), findsOneWidget);
    expect(find.text('Disc 2, Play starts this'), findsOneWidget);
  });

  for (final phone in [false, true]) {
    testWidgets('a Switch game shows its files as tiles, phone: $phone', (tester) async {
      tester.view.physicalSize = phone ? const Size(360, 800) : const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dir = Directory.systemTemp.createTempSync('switchpage');
      addTearDown(() => dir.deleteSync(recursive: true));
      final files = {
        'Moon Quest [0100AAA0BBBC4000][v0].nsp': nsp(title(1)),
        'Moon Quest [0100AAA0BBBC4800][v65536].nsp': nsp(title(2)),
      };
      final roms = [
        for (final MapEntry(key: name, value: bytes) in files.entries)
          RomResult(
              filePath: (File(p.join(dir.path, name))..writeAsBytesSync(bytes)).path,
              fileName: name)
            ..status = RomStatus.localOnly,
      ];
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: GameDetailDialog(rom: roms.first, discs: roms))));
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && find.text('Combine into one file').evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      expect(find.text('Combine into one file'), findsOneWidget);
      expect(find.text('v1'), findsOneWidget);
      expect(find.text('None here'), findsOneWidget);
      expect(find.text(files.keys.last), findsNothing);
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(find.text(files.keys.last), findsOneWidget);
      expect(find.textContaining(dir.path), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Switch game in one file still shows its name and folder', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('switchpage');
    addTearDown(() => dir.deleteSync(recursive: true));
    const name = 'Moon Quest [0100AAA0BBBC4000][v0].nsp';
    final file = File(p.join(dir.path, name))..writeAsBytesSync(nsp(title(1)));
    final rom = RomResult(filePath: file.path, fileName: name)
      ..status = RomStatus.localOnly
      ..gameTitle = 'Moon Quest';
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: GameDetailDialog(rom: rom))));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    expect(find.text(name), findsOneWidget);
    expect(find.textContaining(dir.path), findsOneWidget);
    expect(find.text('Files'), findsNothing);
  });

  testWidgets('single-ROM dialog shows no disc switcher', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: GameDetailDialog(rom: _disc('Solo (USA).chd'))),
    );
    await tester.pump();
    expect(find.byTooltip('Choose the disc Play starts'), findsNothing);
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('local-only dialog shows local info but no RA sections', (
    tester,
  ) async {
    final rom = RomResult(filePath: 'ps3/game.iso', fileName: 'game.iso')
      ..status = RomStatus.localOnly
      ..consoleId = -3
      ..consoleName = 'PlayStation 3';
    await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
    await tester.pump();

    // Local info kept.
    expect(find.text('game.iso'), findsNWidgets(2)); // title and file line
    // RA-only sections hidden (no achievement/player stats).
    expect(find.text('Achievements'), findsNothing);
    expect(find.text('Players'), findsNothing);
  });

  testWidgets('scraped values fill RA gaps in the meta rows', (tester) async {
    final rom = RomResult(filePath: 'ps3/racer.iso', fileName: 'racer.iso')
      ..status = RomStatus.localOnly
      ..gameTitle = 'Some Racer'
      ..publisher = ''; // empty RA field must fall through to scraped
    const scraped = ScrapedGame(
      romPath: 'ps3/racer.iso',
      title: 'Some Racer',
      publisher: 'Scraped Pub',
      genre: 'Racing',
      players: '1-2',
      rating: '0.85',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: GameDetailDialog(rom: rom, scraped: scraped),
      ),
    );
    await tester.pump();

    expect(find.text('Scraped Pub'), findsOneWidget); // gap-filled publisher
    expect(find.text('Racing'), findsOneWidget); // gap-filled genre
    expect(find.text('1-2'), findsOneWidget); // players row rendered
    expect(find.text('0.85'), findsOneWidget); // rating row rendered
  });

  testWidgets('See it large opens an imported image in the fullscreen viewer', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('dialog_zoom');
    addTearDown(() => dir.deleteSync(recursive: true));
    final art = File(p.join(dir.path, 'shot.png'))..writeAsBytesSync(kTinyPng);

    final rom = RomResult(filePath: 'ps3/racer.iso', fileName: 'racer.iso')
      ..status = RomStatus.unsupported
      ..gameTitle = 'Some Racer';
    await tester.pumpWidget(
      MaterialApp(
        home: GameDetailDialog(
          rom: rom,
          scraped: ScrapedGame(
            romPath: 'ps3/racer.iso',
            title: 'Some Racer',
            images: {'screenshot': art.path},
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(IconStrings.view));
    await tester.pump(); // start the dialog route
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  for (final (version, body) in [
    (RomVersion.wrong, RomVersionStrings.wrongBody),
    (RomVersion.untested, RomVersionStrings.untestedBody),
    (RomVersion.needsPatch, RomVersionStrings.needsPatchBody),
  ]) {
    for (final size in const [Size(1200, 900), Size(360, 800)]) {
      testWidgets('$version at $size says why nothing can be earned', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final rom = RomResult(filePath: 'md/courier.md', fileName: 'courier.md')
          ..status = RomStatus.supported
          ..version = version
          ..gameId = 42
          ..gameTitle = 'Star Courier'
          ..achievementCount = 45
          ..earnedAchievements = 5;
        await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
        await tester.pump();

        expect(find.text(RomVersionStrings.title), findsOneWidget);
        expect(find.text(body), findsOneWidget);
        expect(find.text(RomVersionStrings.seeVersions), findsOneWidget);
        expect(find.text(RomVersionStrings.checkAgain), findsOneWidget);
        expect(
          find.text('45 achievements with a supported version'),
          findsOneWidget,
        );
        // No progress towards a set this file can't earn.
        expect(find.text(GameStrings.yourProgress), findsNothing);
        expect(find.byType(UiProgressBar), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a supported file has no version notice', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rom = RomResult(filePath: 'md/courier.md', fileName: 'courier.md')
      ..status = RomStatus.supported
      ..gameId = 42
      ..gameTitle = 'Star Courier';
    await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
    await tester.pump();
    expect(find.byKey(const Key('versionNotice')), findsNothing);
  });

  testWidgets('wide window splits the dialog into two panels', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final rom = RomResult(filePath: 'psx/ff7.chd', fileName: 'ff7.chd')
      ..status = RomStatus.supported
      ..gameId = 123
      ..gameTitle = 'Final Fantasy VII';
    await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
    await tester.pump();

    expect(find.byKey(const Key('gameDetailPanel')), findsOneWidget);
    expect(find.byKey(const Key('gameAchievementsPanel')), findsOneWidget);
  });

  testWidgets('a narrow window folds the two panels into one column', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final rom = RomResult(filePath: 'psx/ff7.chd', fileName: 'ff7.chd')
      ..status = RomStatus.supported
      ..gameId = 123
      ..gameTitle = 'Final Fantasy VII';
    await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
    await tester.pump();

    expect(find.byKey(const Key('gameDetailPanel')), findsNothing);
    expect(find.byKey(const Key('gameAchievementsPanel')), findsNothing);
  });

  testWidgets('a phone gets a full page: progress before the facts, whole '
      'labels, Back closes it', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final rom = RomResult(filePath: 'psp/zeta.chd', fileName: 'zeta.chd')
      ..status = RomStatus.supported
      ..gameId = 123
      ..gameTitle = 'Zeta Trek'
      ..developer = 'Some Studio'
      ..achievementCount = 39
      ..earnedAchievements = 26
      ..points = 515
      ..numPlayersCasual = 12605;
    // Pumped by hand: the achievements spinner never settles without a network.
    var synced = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => GameDetailDialog(
                rom: rom,
                store: PlaylistStore(),
                onFetch: () => synced++,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.widgetWithText(PhoneHeader, 'Game details'), findsOneWidget);
    expect(tester.getSize(find.byType(PhoneHeader)).width, 360);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Play'), lessThan(top('Your progress')));
    expect(top('Your progress'), lessThan(top('About this game')));
    expect(top('About this game'), lessThan(top('Search Google')));
    // Figures and labels stay on one line.
    expect(tester.getSize(find.text('Players on RA')).height, lessThan(24));

    // Favoriting keeps the page open and shows the new state.
    await tester.tap(find.text('Favorite'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Favorited'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(GameDetailDialog), findsNothing);

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.text('Sync progress'));
    await tester.tap(find.text('Sync progress'));
    expect(synced, 1);
  });

  for (final (name, size, offered) in [
    ('a phone', const Size(360, 800), true),
    ('a desktop window', const Size(1600, 1000), false),
  ]) {
    testWidgets('$name without a fetch from its caller '
        '${offered ? 'syncs by itself' : 'offers no sync'}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final rom = RomResult(filePath: 'psp/zeta.chd', fileName: 'zeta.chd')
        ..status = RomStatus.supported
        ..gameId = 123
        ..gameTitle = 'Zeta Trek';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => GameDetailDialog(rom: rom),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final sync = find.text('Sync progress');
      expect(sync, offered ? findsOneWidget : findsNothing);
      if (!offered) return;

      // It closes the page and, signed out, asks for the account.
      await tester.ensureVisible(sync);
      await tester.tap(sync);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(GameDetailDialog), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  }

  testWidgets('a landscape phone keeps both panels and fills the screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final rom = RomResult(filePath: 'psx/ff7.chd', fileName: 'ff7.chd')
      ..status = RomStatus.supported
      ..gameId = 123
      ..gameTitle = 'Final Fantasy VII';
    await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
    await tester.pump();

    // Both panels reach the screen edges (8dp inset a side) and the same height.
    final left = tester.getRect(find.byKey(const Key('gameDetailPanel')));
    final right = tester.getRect(
      find.byKey(const Key('gameAchievementsPanel')),
    );
    expect(left.left, 8);
    expect(right.right, 792);
    expect(left.height, right.height);
    expect(left.height, greaterThan(300));
  });

  testWidgets('a landscape phone shows Play without scrolling', (tester) async {
    tester.view.physicalSize = const Size(800, 336);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final rom = RomResult(filePath: 'psx/a.chd', fileName: 'a.chd')
      ..status = RomStatus.supported
      ..gameId = 123
      ..consoleId = 12
      ..consoleName = 'PlayStation'
      ..gameTitle = 'Invented Quest';
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: GameDetailDialog(rom: rom),
      ),
    );
    await tester.pump();

    final play = find.widgetWithIcon(UiButton, Icons.play_arrow);
    expect(play.hitTestable(), findsOneWidget);
    expect(tester.getRect(play).bottom, lessThan(328));
  });

  testWidgets(
    'a desktop window centres the pair instead of filling the screen',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final rom = RomResult(filePath: 'psx/ff7.chd', fileName: 'ff7.chd')
        ..status = RomStatus.supported
        ..gameId = 123
        ..gameTitle = 'Final Fantasy VII';
      await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
      await tester.pump();

      final left = tester.getRect(find.byKey(const Key('gameDetailPanel')));
      expect(left.left, (1600 - 1146) / 2); // capped at 1146 wide and centred
      expect(left.width, 400);
    },
  );

  testWidgets('the game column reads like the board: readable dates, the '
      'file under the facts', (tester) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final rom =
        RomResult(
            filePath: 'roms/gb/Cave Quest (World).gb',
            fileName: 'Cave Quest (World).gb',
          )
          ..status = RomStatus.supported
          ..gameId = 9
          ..gameTitle = 'Cave Quest'
          ..consoleName = 'Pocket'
          ..released = '1998-09-12'
          ..setCreated = DateTime(2014, 1, 14)
          ..fileSize = 1024 * 1024;
    await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
    await tester.pump();

    expect(find.text('Sep 12, 1998'), findsOneWidget);
    expect(find.text('Set created'), findsOneWidget);
    expect(find.text('Jan 14, 2014'), findsOneWidget);
    expect(find.text('1.0 MB in roms/gb'), findsOneWidget);
    expect(find.text('Your progress'), findsOneWidget);
  });

  // Disc art used to wrap below the box and push the file actions out of the
  // dialog. Every image now shares the column beside the box, so the actions
  // stay on screen at each window size. Overflow stripes don't show in a
  // profile build, so each width is pumped.
  for (final width in const [900.0, 1440.0, 2576.0]) {
    testWidgets('all imported art and the actions fit at ${width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final dir = Directory.systemTemp.createTempSync('dialog_art');
      addTearDown(() => dir.deleteSync(recursive: true));
      String art(String name) =>
          (File(p.join(dir.path, '$name.png'))..writeAsBytesSync(kTinyPng))
              .path;

      final rom = RomResult(filePath: 'psx/quest.chd', fileName: 'quest.chd')
        ..status = RomStatus.unsupported
        ..gameTitle = 'Some Quest';
      await tester.pumpWidget(
        MaterialApp(
          home: GameDetailDialog(
            rom: rom,
            scraped: ScrapedGame(
              romPath: 'psx/quest.chd',
              title: 'Some Quest',
              images: {
                'boxart': art('box'),
                'disc': art('disc'),
                'screenshot': art('shot'),
                'wheel': art('wheel'),
                'title': art('title'),
                'box3d': art('box3d'),
                'media': art('media'),
                'fanart': art('fanart'),
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      // The icon plus the others, none a thin strip.
      final pictures = find.byType(Image);
      expect(pictures, findsNWidgets(8));
      for (var i = 0; i < 8; i++) {
        expect(tester.getSize(pictures.at(i)).height, greaterThan(40));
      }
      for (final label in [
        GameActionStrings.reveal,
        GameActionStrings.copyPath,
      ]) {
        final rect = tester.getRect(find.text(label));
        expect(rect.bottom, lessThanOrEqualTo(900), reason: label);
        expect(rect.right, lessThanOrEqualTo(width), reason: label);
      }
    });
  }

  // A 1440x900 window leaves the dialog shorter than the board's: the last
  // row of actions used to sit under the pinned delete.
  testWidgets('the close button keeps the corner when the header wraps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1240, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rom = RomResult(filePath: 'gb/quest.gb', fileName: 'quest.gb')
      ..status = RomStatus.supported
      ..gameId = 9
      ..gameTitle = 'Cave Quest'
      ..achievementCount = 39
      ..earnedAchievements = 26
      ..highestAward = RaAward.beatenSoftcore
      ..lastPlayed = DateTime(2024, 9, 7);
    await tester.pumpWidget(
      MaterialApp(
        home: Dialog(child: GameDetailDialog(rom: rom, onFetch: () async {})),
      ),
    );
    await tester.pump();

    final title = tester.getRect(find.text('Your progress'));
    final sync = tester.getRect(find.text('Sync progress'));
    final close = tester.getRect(find.byIcon(Icons.close));
    expect(sync.top, greaterThan(title.bottom), reason: 'the header wrapped');
    expect((close.center.dy - title.center.dy).abs(), lessThan(10));
    expect(close.left, greaterThan(sync.right));
  });

  testWidgets('every action stays above the delete row on a short window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 862);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final rom =
        RomResult(filePath: 'gb/quest.gb', fileName: 'quest.gb')
          ..status = RomStatus.supported
          ..gameId = 9
          ..gameTitle = 'Cave Quest'
          ..consoleName = 'Pocket'
          ..developer = 'Studio'
          ..publisher = 'House'
          ..genre = 'RPG'
          ..released = '1998-09-12'
          ..setCreated = DateTime(2014, 1, 14)
          ..setUpdated = DateTime(2020, 1, 14)
          ..fileSize = 1024 * 1024;
    await tester.pumpWidget(
      MaterialApp(
        home: GameDetailDialog(rom: rom, store: PlaylistStore()),
      ),
    );
    await tester.pump();

    final delete = find.byIcon(Icons.delete_outline);
    expect(
      tester.getRect(find.text(GameActionStrings.addToPlaylistShort)).bottom,
      lessThanOrEqualTo(tester.getRect(delete).top),
    );
  });

  testWidgets('free-text release dates are shown as given', (tester) async {
    final rom = RomResult(filePath: 'ps3/racer.iso', fileName: 'racer.iso')
      ..status = RomStatus.supported
      ..released = 'Fall 1998';
    await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
    await tester.pump();
    expect(find.text('Fall 1998'), findsOneWidget);
  });

  testWidgets('the one column frame closes from its X too', (tester) async {
    final rom = RomResult(filePath: 'ps3/racer.iso', fileName: 'racer.iso')
      ..status = RomStatus.localOnly;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => GameDetailDialog(rom: rom),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(GameDetailDialog), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(GameDetailDialog), findsNothing);
  });

  testWidgets('wide window keeps one column when there are no achievements', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final rom = RomResult(filePath: 'ps3/racer.iso', fileName: 'racer.iso')
      ..status = RomStatus.localOnly
      ..gameTitle = 'Some Racer';
    await tester.pumpWidget(MaterialApp(home: GameDetailDialog(rom: rom)));
    await tester.pump();

    expect(find.byKey(const Key('gameAchievementsPanel')), findsNothing);
  });

  testWidgets('mastery pulse plays when a refresh completes the set', (
    tester,
  ) async {
    final rom = RomResult(filePath: 'snes/zeta.sfc', fileName: 'zeta.sfc')
      ..status = RomStatus.supported
      ..gameTitle = 'Zeta Trek'
      ..achievementCount = 50
      ..earnedAchievements = 49;
    Widget dialog() => MaterialApp(home: GameDetailDialog(rom: rom));
    double scale() => tester
        .widget<ScaleTransition>(
          find
              .ancestor(
                of: find.byType(UiProgressBar),
                matching: find.byType(ScaleTransition),
              )
              .first,
        )
        .scale
        .value;

    await tester.pumpWidget(dialog());
    await tester.pump(const Duration(milliseconds: 100));
    expect(scale(), 1.0); // 49/50: no pulse

    rom.earnedAchievements = 50; // a fetch finished the set
    await tester.pumpWidget(dialog());
    await tester.pump(const Duration(milliseconds: 100));
    expect(scale(), greaterThan(1.0));
  });
}
