import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/rom_version.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/play_view.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/game_cover.dart';
import 'package:rarm/widgets/rom_badges.dart' show romStatusText;
import 'package:rarm/widgets/rom_grid_item.dart';
import 'package:rarm/widgets/rom_list_view.dart' show gridTextBlock;
import 'package:rarm/widgets/rom_thumb.dart';
import 'package:rarm/widgets/ui/ui_progress_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

// A library-grid-sized cell: a full-screen host would make the square art
// taller than the test view.
Widget _cell(Widget tile) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(width: 150, child: tile),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('onOpen fires on tap and preempts the single-ROM dialog', (
    tester,
  ) async {
    var opened = false;
    final rom = RomResult(
      filePath: 'psx/FF7 (Disc 1).chd',
      fileName: 'FF7 (Disc 1).chd',
    )..status = RomStatus.supported;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _cell(
            RomGridItem(
              rom: rom,
              store: PlaylistStore(),
              onOpen: () => opened = true,
              discCount: 2,
            ),
          ),
        ),
      ),
    );

    expect(find.text('2'), findsOneWidget); // disc badge
    await tester.tap(find.byType(RomGridItem));
    await tester.pump();
    expect(opened, true);
    // No single-ROM dialog opened (onOpen took precedence).
    expect(find.byType(Dialog), findsNothing);
  });

  for (final (version, label) in [
    (RomVersion.wrong, RomVersionStrings.wrongShort),
    (RomVersion.untested, RomVersionStrings.untestedShort),
    (RomVersion.needsPatch, RomVersionStrings.needsPatch),
  ]) {
    testWidgets('$version warns in place of the progress bar', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final rom =
          RomResult(
              filePath: 'md/courier (Europe).md',
              fileName: 'courier (Europe).md',
            )
            ..status = RomStatus.supported
            ..version = version
            ..gameTitle = 'Star Courier'
            ..achievementCount = 45
            ..earnedAchievements = 45;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: _cell(
              RomGridItem(
                rom: rom,
                store: PlaylistStore(),
                listingExtras: true,
              ),
            ),
          ),
        ),
      );
      expect(find.text(label), findsOneWidget);
      expect(find.text('EUR'), findsOneWidget);
      expect(find.byType(UiProgressBar), findsNothing);
      expect(find.byIcon(Icons.emoji_events), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('local-only rom is tappable and opens the detail dialog', (
    tester,
  ) async {
    final rom = RomResult(filePath: 'ps3/game.iso', fileName: 'game.iso')
      ..status = RomStatus.localOnly
      ..consoleId = -3
      ..consoleName = 'PlayStation 3'
      ..fileSize = 1024;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _cell(RomGridItem(rom: rom, store: PlaylistStore())),
        ),
      ),
    );

    // No "Not looked up" label; shows the filename.
    expect(find.text('Not looked up'), findsNothing);
    expect(find.text('game.iso'), findsOneWidget);

    await tester.tap(find.byType(RomGridItem));
    await tester.pump();
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWidgets('unmatched rom with imported metadata opens the detail dialog', (
    tester,
  ) async {
    ScrapedStore.instance.seed(
      const ScrapedGame(romPath: 'snes/imported.sfc', title: 'Imported'),
    );
    final rom = RomResult(
      filePath: 'snes/imported.sfc',
      fileName: 'imported.sfc',
    )..status = RomStatus.unsupported;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _cell(RomGridItem(rom: rom, store: PlaylistStore())),
        ),
      ),
    );

    await tester.tap(find.byType(RomGridItem));
    await tester.pump();
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWidgets('unmatched rom without imported metadata stays inert', (
    tester,
  ) async {
    final rom = RomResult(filePath: 'snes/mystery.sfc', fileName: 'mystery.sfc')
      ..status = RomStatus.unsupported;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _cell(RomGridItem(rom: rom, store: PlaylistStore())),
        ),
      ),
    );

    await tester.tap(find.byType(RomGridItem));
    await tester.pump();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('localOnly rom falls back to the scraped box art thumbnail', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('grid_thumb');
    addTearDown(() => dir.deleteSync(recursive: true));
    final art = File(p.join(dir.path, 'game.png'))..writeAsBytesSync(kTinyPng);
    ScrapedStore.instance.seed(
      ScrapedGame(
        romPath: 'ps3/scraped.iso',
        title: 'Scraped',
        images: {'boxart': art.path},
      ),
    );

    final rom = RomResult(filePath: 'ps3/scraped.iso', fileName: 'scraped.iso')
      ..status = RomStatus.localOnly;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _cell(RomGridItem(rom: rom, store: PlaylistStore())),
        ),
      ),
    );

    // cacheWidth wraps the FileImage in a ResizeImage.
    final provider =
        (tester.widget<Image>(find.byType(Image)).image as ResizeImage)
            .imageProvider;
    expect((provider as FileImage).file.path, art.path);
  });

  group('play-mode listing settings', () {
    tearDown(() {
      appModeListenable.value = AppMode.cleaning;
      playViewListenable.value = const PlayView();
    });

    RomResult named() =>
        RomResult(filePath: 'snes/smw.sfc', fileName: 'smw.sfc')
          ..status = RomStatus.supported
          ..gameTitle = 'Super Mario World'
          ..fileSize = 512 * 1024;

    Widget host(RomResult rom) => MaterialApp(
      home: Scaffold(
        body: _cell(RomGridItem(rom: rom, store: PlaylistStore())),
      ),
    );

    testWidgets('cleaning shows the file name and size', (tester) async {
      await tester.pumpWidget(host(named()));
      expect(find.text('Super Mario World'), findsOneWidget);
      expect(find.text('smw.sfc'), findsOneWidget);
      expect(find.text('512.0 KB'), findsOneWidget);
    });

    testWidgets('play mode drops them by default', (tester) async {
      appModeListenable.value = AppMode.gaming;
      await tester.pumpWidget(host(named()));
      expect(find.text('Super Mario World'), findsOneWidget);
      expect(find.text('smw.sfc'), findsNothing);
      expect(find.text('512.0 KB'), findsNothing);
    });
  });

  group('home-style meta', () {
    RomResult inProgress() =>
        RomResult(filePath: 'snes/ct.sfc', fileName: 'Chrono Trigger.sfc')
          ..status = RomStatus.supported
          ..gameTitle = 'Chrono Trigger'
          ..consoleName = 'SNES'
          ..achievementCount = 120
          ..earnedAchievements = 44;

    Widget host(RomResult rom) => MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: Scaffold(
        body: _cell(RomGridItem(rom: rom, store: PlaylistStore())),
      ),
    );

    testWidgets('shows earned/total numbers, not a text-area progress bar', (
      tester,
    ) async {
      await tester.pumpWidget(host(inProgress()));
      // The Home-style read: numbers, and the console name is gone (we are
      // already inside a console folder).
      expect(find.text('44/120'), findsOneWidget);
      expect(find.textContaining('SNES'), findsNothing);
      // Progress lives on the art (a strip), never as a bar in the text block.
      expect(find.byType(UiProgressBar), findsNothing);
    });

    testWidgets('a mastered set shows the trophy, not a strip', (tester) async {
      final rom = inProgress()..earnedAchievements = 120;
      await tester.pumpWidget(host(rom));
      expect(find.byIcon(Icons.emoji_events), findsOneWidget);
    });

    testWidgets('chips ride the numbers row (hot flag inline)', (tester) async {
      final rom = inProgress()
        ..numPlayersCasual = 100000; // over the hot threshold
      await tester.pumpWidget(host(rom));
      // The chip and the numbers share one GameMetaRow.
      final row = find.ancestor(
        of: find.text('HOT'),
        matching: find.byType(GameMetaRow),
      );
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('44/120')),
        findsOneWidget,
      );
    });
  });

  group('games grid tile (listing extras)', () {
    tearDown(() {
      appModeListenable.value = AppMode.cleaning;
      playViewListenable.value = const PlayView();
    });

    RomResult game() =>
        RomResult(
            filePath: 'snes/Block Stacker (USA).sfc',
            fileName: 'Block Stacker (USA).sfc',
          )
          ..status = RomStatus.supported
          ..gameTitle = 'Block Stacker'
          ..consoleName = 'SNES'
          ..achievementCount = 40
          ..earnedAchievements = 10
          ..numPlayersCasual =
              100000 // over the hot threshold
          ..fileSize = 512 * 1024;

    Widget host(
      RomResult rom, {
      TargetPlatform platform = TargetPlatform.windows,
      bool selected = false,
    }) => MaterialApp(
      theme: uiTheme(UiTokens.standard).copyWith(platform: platform),
      home: Scaffold(
        body: _cell(
          RomGridItem(
            rom: rom,
            store: PlaylistStore(),
            listingExtras: true,
            isSelected: selected,
          ),
        ),
      ),
    );

    Future<void> hover(WidgetTester tester) async {
      // The test binding starts in touch highlight mode, where hover never
      // lights a tile; a desktop starts in the mouse mode.
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(RomThumb)));
      await tester.pump();
    }

    testWidgets('the name, the segmented bar and its count', (tester) async {
      await tester.pumpWidget(host(game()));
      expect(find.text('Block Stacker'), findsOneWidget);
      expect(find.byType(UiProgressBar), findsOneWidget);
      expect(find.text('10/40'), findsOneWidget);
      expect(find.text('Hot'), findsOneWidget); // on the art
    });

    testWidgets('the file name and size show only while the mouse hovers', (
      tester,
    ) async {
      await tester.pumpWidget(host(game()));
      expect(find.text('Block Stacker (USA).sfc'), findsNothing);
      expect(find.text('512.0 KB, USA'), findsNothing);
      expect(find.byIcon(Icons.more_horiz), findsNothing);

      await hover(tester);
      expect(find.text('Block Stacker (USA).sfc'), findsOneWidget);
      expect(find.text('512.0 KB, USA'), findsOneWidget);
      expect(find.byIcon(Icons.more_horiz), findsOneWidget); // game menu
    });

    testWidgets('a wide touch screen keeps the file line without hover', (
      tester,
    ) async {
      useDesktopViewport(tester);
      await tester.pumpWidget(host(game(), platform: TargetPlatform.android));
      expect(find.textContaining('Block Stacker (USA).sfc'), findsOneWidget);
    });

    testWidgets('play mode drops the file line and the hot tag it turns off', (
      tester,
    ) async {
      appModeListenable.value = AppMode.gaming;
      playViewListenable.value = const PlayView(hot: false);
      await tester.pumpWidget(host(game(), platform: TargetPlatform.android));
      expect(find.textContaining('Block Stacker (USA).sfc'), findsNothing);
      expect(find.text('Hot'), findsNothing);
    });

    testWidgets('a phone cover: disc and region on the art, no file name', (
      tester,
    ) async {
      usePhoneViewport(tester, textScale: 1);
      final toggles = <bool>[];
      final rom = RomResult(
        filePath: 'psx/Neon Drift (Europe) (En,Fr) (Disc 1).chd',
        fileName: 'Neon Drift (Europe) (En,Fr) (Disc 1).chd',
      )
        ..status = RomStatus.supported
        ..gameTitle = 'Neon Drift'
        ..achievementCount = 40;
      await tester.pumpWidget(
        MaterialApp(
          theme: uiTheme(
            UiTokens.standard,
          ).copyWith(platform: TargetPlatform.android),
          home: Scaffold(
            body: _cell(
              RomGridItem(
                rom: rom,
                store: PlaylistStore(),
                listingExtras: true,
                discCount: 2,
                onSelectToggle: ({required isShift}) => toggles.add(isShift),
              ),
            ),
          ),
        ),
      );
      final art = tester.getRect(find.byType(RomThumb));
      for (final tag in ['2', 'EUR']) {
        expect(art.contains(tester.getCenter(find.text(tag))), isTrue);
      }
      expect(find.text('ENG'), findsNothing);
      expect(find.textContaining('.chd'), findsNothing);
      expect(find.text('0/40'), findsOneWidget);
      // On the tag too: its tooltip must not swallow the press.
      await tester.longPressAt(tester.getCenter(find.text('EUR')));
      expect(toggles, [false]);
    });

    testWidgets('a phone cover leaves out the USA tag', (tester) async {
      usePhoneViewport(tester, textScale: 1);
      await tester.pumpWidget(host(game()));
      expect(find.text('USA'), findsNothing);
    });

    testWidgets('a selected tile wears the check', (tester) async {
      await tester.pumpWidget(host(game(), selected: true));
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('an unmatched tile shows its status where the bar goes', (
      tester,
    ) async {
      final rom = RomResult(filePath: 'snes/x.sfc', fileName: 'x.sfc')
        ..status = RomStatus.notFetched;
      await tester.pumpWidget(host(rom));
      expect(find.text('Not looked up'), findsOneWidget);
      expect(find.byType(UiProgressBar), findsNothing);
    });
  });

  group('cell fit', () {
    // Worst case for the text block: every optional line present, a long title,
    // and a file name carrying every tag chip the parser can produce.
    RomResult loaded() =>
        RomResult(
            filePath: 'snes/long.sfc',
            fileName:
                'The Legend of Something Very Long Indeed (Europe) '
                '(En,Fr,De,Es,It,Pt,Nl,Sv) [Hack] [!].sfc',
          )
          ..status = RomStatus.supported
          ..gameTitle = 'The Legend of Something Very Long Indeed'
          ..achievementCount = 120
          ..earnedAchievements = 44
          ..numPlayersCasual = 99999
          ..duplicateGroupId = 1
          ..fileSize = 512 * 1024;

    tearDown(() => appModeListenable.value = AppMode.cleaning);

    // The library grid's cell: a square cover plus gridTextBlock. The art must
    // stay square and the text must fit in either mode (gaming drops lines).
    for (final width in const [150.0, 300.0]) {
      for (final gaming in const [false, true]) {
        for (final touch in const [false, true]) {
          testWidgets('${gaming ? 'gaming' : 'cleaning'} fully loaded fits a '
              '${width.toInt()}px ${touch ? 'touch' : 'mouse'} cell with square '
              'art', (tester) async {
            appModeListenable.value = gaming
                ? AppMode.gaming
                : AppMode.cleaning;
            useDesktopViewport(tester);
            await tester.pumpWidget(
              MaterialApp(
                theme: uiTheme(UiTokens.standard).copyWith(
                  platform: touch
                      ? TargetPlatform.android
                      : TargetPlatform.windows,
                ),
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: width,
                      height: width + gridTextBlock(touch),
                      child: RomGridItem(
                        rom: loaded(),
                        store: PlaylistStore(),
                        listingExtras: true,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
            expect(tester.getSize(find.byType(RomThumb)), Size(width, width));
          });
        }
      }
    }
  });

  // A game without achievements says so once, as the NO ACH tag; the status
  // line used to repeat it over the region tag beside it.
  testWidgets('a no-achievement tile shows the tag, not the status text', (
    tester,
  ) async {
    final rom = RomResult(
      filePath: 'psp/Some Duel (USA).iso',
      fileName: 'Some Duel (USA).iso',
    )..status = RomStatus.unsupported;
    await tester.pumpWidget(
      MaterialApp(
        theme: uiTheme(
          UiTokens.standard,
        ).copyWith(platform: TargetPlatform.windows),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 300 + gridTextBlock(false),
              child: RomGridItem(
                rom: rom,
                store: PlaylistStore(),
                listingExtras: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text(GameStrings.noAchBadge), findsOneWidget);
    expect(find.text(romStatusText(rom)!), findsNothing);
  });
}
