import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/rom_version.dart';
import 'package:rarm/models/rom_row.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/play_view.dart';
import 'package:rarm/services/member_key.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/services/rom_tap.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/services/storage_treemap.dart' show TreemapItem;
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/game_detail_dialog.dart';
import 'package:rarm/widgets/rom_row_tile.dart';
import 'package:rarm/widgets/row_display.dart';
import 'package:rarm/widgets/ui/ui_checkbox.dart';
import 'package:rarm/widgets/ui/ui_progress_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: ListView(children: [child])),
  );

  Widget hostRow(
    RomRow row, {
    RowDisplay display = RowDisplay.roms,
    VoidCallback? onFetch,
  }) => host(
    RomRowTile(
      row: row,
      display: display,
      store: PlaylistStore(),
      onFetch: onFetch,
    ),
  );

  Widget hostRom(RomResult rom) => hostRow(RomRow.fromRom(rom));

  RomResult rom(String name, {RomStatus status = RomStatus.supported}) =>
      RomResult(filePath: 'C:\\roms\\snes\\$name', fileName: name)
        ..status = status;

  group('content', () {
    for (final (version, label) in [
      (RomVersion.wrong, RomVersionStrings.wrong),
      (RomVersion.untested, RomVersionStrings.untested),
      (RomVersion.needsPatch, RomVersionStrings.needsPatch),
    ]) {
      for (final width in [360.0, 1200.0]) {
        testWidgets('$version at $width warns and names the set', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            hostRom(
              rom('courier.sfc')
                ..version = version
                ..gameId = 42
                ..gameTitle = 'Star Courier'
                ..achievementCount = 45
                ..earnedAchievements = 5,
            ),
          );
          expect(find.text('Star Courier'), findsOneWidget);
          final line = tester.widget<Text>(find.text(label));
          final ui = tester.element(find.text(label)).ui;
          expect(line.style!.color, ui.warning);
          expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
          expect(find.text('45 achievements'), findsOneWidget);
          expect(find.byType(UiProgressBar), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('storage folder row shows title + chevron, no progress', (
      tester,
    ) async {
      final row = RomRow.fromTreemap(
        TreemapItem('GBA', 5000, path: r'C:\ROMs\GBA'),
        fraction: 1.0,
        isFolder: true,
      );
      await tester.pumpWidget(hostRow(row, display: RowDisplay.storage));
      expect(find.text('GBA'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });

    testWidgets('storage row shows its note beside the name and its size', (
      tester,
    ) async {
      final row = RomRow.fromTreemap(
        TreemapItem('fbneo', 5000, path: r'C:\ROMs\fbneo'),
        fraction: 0.5,
        isFolder: true,
        title: 'Arcade',
        subtitle: 'fbneo',
      );
      await tester.pumpWidget(hostRow(row, display: RowDisplay.storage));
      expect(find.text('Arcade'), findsOneWidget);
      expect(find.text('fbneo'), findsOneWidget);
      expect(find.text(row.sizeLabel!), findsOneWidget);
    });

    testWidgets('shows the score label when present', (tester) async {
      await tester.pumpWidget(
        hostRow(const RomRow(title: 'Block Stacker', scoreLabel: '128')),
      );
      expect(find.text('128'), findsOneWidget);
    });

    testWidgets('local-only row shows filename + size, no "Not looked up"', (
      tester,
    ) async {
      final r = RomResult(filePath: 'ps3/game.iso', fileName: 'game.iso')
        ..status = RomStatus.localOnly
        ..consoleId = -3
        ..fileSize = 1024;
      await tester.pumpWidget(hostRom(r));
      await tester.pump();

      expect(find.text('game.iso'), findsOneWidget);
      expect(find.text('Not looked up'), findsNothing);
      expect(find.text('1.0 KB'), findsOneWidget);
    });

    testWidgets('local-only row is tappable and opens the detail dialog', (
      tester,
    ) async {
      final r = RomResult(filePath: 'ps3/game.iso', fileName: 'game.iso')
        ..status = RomStatus.localOnly
        ..consoleId = -3
        ..consoleName = 'PlayStation 3';
      await tester.pumpWidget(hostRom(r));
      await tester.pump();

      await tester.tap(find.byType(RomRowTile));
      await tester.pump();
      expect(find.byType(Dialog), findsOneWidget);
    });

    testWidgets(
      'unmatched row with imported metadata opens the detail dialog',
      (tester) async {
        ScrapedStore.instance.seed(
          const ScrapedGame(romPath: 'snes/imported.sfc', title: 'Imported'),
        );
        final r = RomResult(
          filePath: 'snes/imported.sfc',
          fileName: 'imported.sfc',
        )..status = RomStatus.unsupported;
        await tester.pumpWidget(hostRom(r));
        await tester.pump();

        await tester.tap(find.byType(RomRowTile));
        await tester.pump();
        expect(find.byType(Dialog), findsOneWidget);
      },
    );

    testWidgets('unmatched row without imported metadata stays inert', (
      tester,
    ) async {
      await tester.pumpWidget(
        hostRom(rom('Mystery.sfc', status: RomStatus.unsupported)),
      );
      await tester.pump();

      await tester.tap(find.byType(RomRowTile));
      await tester.pump();
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('play tap action launches instead of opening the details', (
      tester,
    ) async {
      romTapListenable.value = RomTapAction.play;
      addTearDown(() => romTapListenable.value = RomTapAction.detail);
      final r = rom('Block Stacker.sfc')..consoleId = 3;
      await tester.pumpWidget(hostRom(r));
      await tester.pump();

      await tester.tap(find.byType(RomRowTile));
      await tester.pumpAndSettle();
      // No emulator is set in this profile, so the launch stops at the
      // set-emulator prompt: proof the tap went to Play, not to the details.
      expect(find.textContaining('Set emulator for'), findsOneWidget);
      expect(find.byType(GameDetailDialog), findsNothing);
    });

    testWidgets('play tap action beats a screen-supplied onTap', (
      tester,
    ) async {
      romTapListenable.value = RomTapAction.play;
      addTearDown(() => romTapListenable.value = RomTapAction.detail);
      var opened = false;
      final r = rom('Block Stacker.sfc')..consoleId = 3;
      await tester.pumpWidget(
        hostRow(RomRow.fromRom(r, onTap: () => opened = true)),
      );
      await tester.pump();

      await tester.tap(find.byType(RomRowTile));
      await tester.pumpAndSettle();
      expect(opened, isFalse);
      expect(find.textContaining('Set emulator for'), findsOneWidget);
    });

    testWidgets('chip strip wraps instead of overflowing on a narrow row', (
      tester,
    ) async {
      // Many chips (region + several language tags + a hack tag) on a narrow
      // mobile-width row used to overflow the subtitle Row.
      final r =
          RomResult(
              filePath: 'snes/game.zip',
              fileName: 'Game (Europe) (En,Fr,De,Es,It,Pt) [Hack].zip',
            )
            ..status = RomStatus.supported
            ..achievementCount = 120;

      // List width where the chips exceed the subtitle Row; unbounded height
      // (scroll view) so the chips wrap vertically instead of the test hitting
      // an unrelated viewport-height overflow.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: SingleChildScrollView(
                child: RomRowTile(
                  row: RomRow.fromRom(r),
                  display: RowDisplay.roms,
                  store: PlaylistStore(),
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });

  group('phone row', () {
    testWidgets('one line of tags, languages folded into +N, then the file', (
      tester,
    ) async {
      usePhoneViewport(tester, textScale: 1);
      final r = rom('Neon Drift (Europe) (En,Fr,De,Es,It).chd')
        ..gameTitle = 'Neon Drift'
        ..achievementCount = 145;
      await tester.pumpWidget(hostRom(r));
      expect(find.text('EUR'), findsOneWidget);
      expect(find.text('+5'), findsOneWidget);
      expect(find.text('ENG'), findsNothing);
      expect(find.text('0/145'), findsOneWidget);
      expect(find.byType(UiCheckbox), findsNothing);
      expect(tester.getSize(find.byType(RomRowTile)).height, 64);
      final tag = tester.getCenter(find.text('EUR')).dy;
      expect(tester.getCenter(find.text(r.fileName)).dy, closeTo(tag, 1));
    });

    testWidgets('an unfetched game says so once, where the count goes', (
      tester,
    ) async {
      usePhoneViewport(tester, textScale: 1);
      await tester.pumpWidget(
        hostRom(rom('Neon Drift (USA).chd', status: RomStatus.notFetched)),
      );
      expect(find.text('Not looked up'), findsOneWidget);
      // No title yet: the bare name, with the whole file name under it.
      expect(find.text('Neon Drift'), findsOneWidget);
      expect(find.text('Neon Drift (USA).chd'), findsOneWidget);
    });

    testWidgets('Kiosk has no selection, so a long press opens the menu', (
      tester,
    ) async {
      usePhoneViewport(tester, textScale: 1);
      await tester.pumpWidget(hostRom(rom('Neon Drift.chd')..gameId = 7));
      await tester.longPress(find.byType(RomRowTile));
      await tester.pumpAndSettle();
      expect(find.text('Search Google'), findsOneWidget);
    });
  });

  group('scraped box art', () {
    /// Seeds the scraped store with a real on-disk image for [romPath] and
    /// returns its path.
    String seedArt(String romPath, String tmpPrefix) {
      final dir = Directory.systemTemp.createTempSync(tmpPrefix);
      addTearDown(() => dir.deleteSync(recursive: true));
      final art = File(p.join(dir.path, 'game.png'))
        ..writeAsBytesSync(kTinyPng);
      ScrapedStore.instance.seed(
        ScrapedGame(
          romPath: romPath,
          title: 'Tile',
          images: {'boxart': art.path},
        ),
      );
      return art.path;
    }

    testWidgets('localOnly row falls back to the scraped box art thumbnail', (
      tester,
    ) async {
      final artPath = seedArt('ps3/tile.iso', 'tile_thumb');
      final r = RomResult(filePath: 'ps3/tile.iso', fileName: 'tile.iso')
        ..status = RomStatus.localOnly;
      await tester.pumpWidget(
        host(
          RomRowTile(
            row: RomRow.fromRom(r),
            display: RowDisplay.roms,
            store: PlaylistStore(),
          ),
        ),
      );

      // cacheWidth wraps the FileImage in a ResizeImage.
      final provider =
          (tester.widget<Image>(find.byType(Image)).image as ResizeImage)
              .imageProvider;
      expect((provider as FileImage).file.path, artPath);
    });

    testWidgets('storage display suppresses the scraped thumbnail', (
      tester,
    ) async {
      seedArt('ps3/noart.iso', 'tile_thumb_off');
      final r = RomResult(filePath: 'ps3/noart.iso', fileName: 'noart.iso')
        ..status = RomStatus.localOnly;
      await tester.pumpWidget(
        host(
          RomRowTile(
            row: RomRow.fromRom(r),
            display: RowDisplay.storage,
            store: PlaylistStore(),
          ),
        ),
      );

      expect(find.byType(Image), findsNothing);
    });
  });

  group('context menu', () {
    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byType(RomRowTile), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
    }

    testWidgets('right-click opens menu with file actions', (tester) async {
      await tester.pumpWidget(hostRom(rom('Blahblah.sfc')..gameId = 42));
      await openMenu(tester);

      expect(find.text('Show in folder'), findsOneWidget);
      expect(find.text('Copy path'), findsOneWidget);
      expect(find.text('Search Google'), findsOneWidget);
      expect(find.text('RetroAchievements page'), findsOneWidget);
      expect(find.text('Move to Recycle Bin'), findsOneWidget);
    });

    testWidgets('unmatched game hides Open RA page', (tester) async {
      await tester.pumpWidget(
        hostRom(rom('Mystery.sfc', status: RomStatus.unsupported)),
      );
      await openMenu(tester);

      expect(find.text('Show in folder'), findsOneWidget);
      expect(find.text('RetroAchievements page'), findsNothing);
      expect(find.text('Move to Recycle Bin'), findsOneWidget);
    });

    testWidgets('local-only game omits Fetch and Open RA page', (tester) async {
      final r =
          RomResult(filePath: r'C:\roms\ps3\game.iso', fileName: 'game.iso')
            ..status = RomStatus.localOnly
            ..consoleId = -3;
      // onFetch wired, but must stay hidden for local-only.
      await tester.pumpWidget(hostRow(RomRow.fromRom(r), onFetch: () {}));
      await openMenu(tester);

      expect(find.text('Look up'), findsNothing);
      expect(find.text('RetroAchievements page'), findsNothing);
      expect(find.text('Move to Recycle Bin'), findsOneWidget);
    });

    testWidgets('multi-disc delete prompts for all discs', (tester) async {
      final r = rom('Blahblah.sfc')..gameId = 42;
      await tester.pumpWidget(
        hostRow(
          RomRow(
            title: 'Blahblah',
            filePath: r.filePath,
            rom: r,
            discCount: 3,
            groupPaths: [
              r.filePath,
              r'C:\roms\snes\Blahblah (Disc 2).sfc',
              r'C:\roms\snes\Blahblah (Disc 3).sfc',
            ],
          ),
        ),
      );
      await openMenu(tester);
      await tester.tap(find.text('Move to Recycle Bin'));
      await tester.pumpAndSettle();
      expect(find.textContaining('all 3 discs'), findsOneWidget);
    });
  });

  group('play-mode listing settings', () {
    tearDown(() {
      appModeListenable.value = AppMode.cleaning;
      playViewListenable.value = const PlayView();
    });

    RomResult named() =>
        RomResult(filePath: r'C:\roms\snes\smw.sfc', fileName: 'smw.sfc')
          ..status = RomStatus.supported
          ..gameTitle = 'Super Mario World'
          ..fileSize = 512 * 1024;

    testWidgets('cleaning shows the file name and size lines', (tester) async {
      await tester.pumpWidget(hostRom(named()));
      expect(find.text('Super Mario World'), findsOneWidget);
      expect(find.text('smw.sfc'), findsOneWidget);
      expect(find.text('512.0 KB'), findsOneWidget);
    });

    testWidgets('play mode drops the file name and size by default', (
      tester,
    ) async {
      appModeListenable.value = AppMode.gaming;
      await tester.pumpWidget(hostRom(named()));
      expect(find.text('Super Mario World'), findsOneWidget);
      expect(find.text('smw.sfc'), findsNothing);
      expect(find.text('512.0 KB'), findsNothing);
    });

    testWidgets('kiosk hides status and error lines', (tester) async {
      appModeListenable.value = AppMode.gaming;
      final r = rom('cave_hopper.sfc', status: RomStatus.error)
        ..errorMessage = 'read failed';
      await tester.pumpWidget(hostRom(r));
      expect(find.text('read failed'), findsNothing);
    });

    testWidgets('kiosk drops the progress bar with the achievement count', (
      tester,
    ) async {
      appModeListenable.value = AppMode.gaming;
      playViewListenable.value = const PlayView(achievementCount: false);
      final r = rom('cave_hopper.sfc')
        ..achievementCount = 10
        ..earnedAchievements = 4;
      await tester.pumpWidget(hostRom(r));
      expect(find.byType(UiProgressBar), findsNothing);
    });
  });

  group('progress bar colour', () {
    RomResult inProgress(String path) =>
        RomResult(filePath: path, fileName: 'ff.sfc')
          ..status = RomStatus.supported
          ..achievementCount = 10
          ..earnedAchievements = 4;

    UiProgressBar barOf(WidgetTester tester) =>
        tester.widget<UiProgressBar>(find.byType(UiProgressBar));

    testWidgets('a normal row uses the default progress colour', (
      tester,
    ) async {
      PlaylistStore().clear();
      await tester.pumpWidget(hostRom(inProgress('C:\\roms\\snes\\plain.sfc')));
      await tester.pump();
      // Null: the bar's own progress fill, not the favorite ink.
      expect(barOf(tester).color, isNull);
    });

    testWidgets('a favorite row flips the bar to favoriteInk', (tester) async {
      final store = PlaylistStore()..clear();
      final r = inProgress('C:\\roms\\snes\\fav.sfc');
      await store.toggleMember(
        favoritesId,
        memberKeyFor(gameId: r.gameId, filePath: r.filePath),
      );
      await tester.pumpWidget(hostRom(r));
      await tester.pump();
      expect(barOf(tester).color, UiTokens.standard.favoriteInk);
    });
  });

  group('progress bar on small screens', () {
    RomResult inProgress() =>
        RomResult(filePath: 'C:\\r\\g.sfc', fileName: 'g.sfc')
          ..status = RomStatus.supported
          ..achievementCount = 10
          ..earnedAchievements = 4;

    testWidgets('a phone-sized screen drops the per-row bar', (tester) async {
      // A 400px row is too narrow for the bar; the earned/total read stays.
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(hostRom(inProgress()));
      await tester.pump();
      expect(find.byType(UiProgressBar), findsNothing);
      expect(find.text('4/10'), findsOneWidget);
    });

    testWidgets('a larger screen keeps the bar', (tester) async {
      tester.view.physicalSize = const Size(800, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(hostRom(inProgress()));
      await tester.pump();
      expect(find.byType(UiProgressBar), findsOneWidget);
    });
  });
}
