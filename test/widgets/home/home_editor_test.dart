import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/services/home_content.dart';
import 'package:rarm/services/game_art.dart' show GamePicture;
import 'package:rarm/services/home_dashboard.dart';
import 'package:rarm/services/home_grid.dart';
import 'package:rarm/services/home_layout.dart';
import 'package:rarm/services/launch_history.dart';
import 'package:rarm/services/member_key.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/widgets/home/home_controls.dart';
import 'package:rarm/widgets/home/home_dialogs.dart';
import 'package:rarm/widgets/home/home_editor.dart';
import 'package:rarm/widgets/home/home_page.dart';
import 'package:rarm/widgets/home/home_section.dart';
import 'package:rarm/widgets/ui/ui_dialog.dart';
import 'package:rarm/widgets/ui/ui_dropdown.dart';
import 'package:rarm/widgets/ui/ui_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../home_grid_test.dart' show expectClear;

final _games = [
  for (final n in ['Moss', 'Fern', 'Reed', 'Ivy'])
    RomResult(filePath: '/r/snes/$n.sfc', fileName: '$n.sfc'),
  RomResult(filePath: '/r/gb/Kelp.gb', fileName: 'Kelp.gb'),
];

const List<HomeSystem> _systems = [
  (paths: ['/r/snes'], name: 'Snow System', consoleId: null, games: 4),
  (paths: ['/r/gb'], name: 'Pocket System', consoleId: null, games: 1),
];

final _content = HomeContent.build(
  dashboard: buildHomeDashboard(const []),
  games: _games,
  systems: _systems,
  playlists: const [],
  day: DateTime(2026, 5, 5),
);

// A library with something for every kind of section.
final _played = [
  for (var i = 1; i <= 14; i++)
    RomResult(
        filePath: '/r/snes/Quest $i (Japan).sfc',
        fileName: 'Quest $i (Japan).sfc')
      ..gameId = i
      ..gameTitle = 'The Rather Long Quest Of Number $i'
      ..status = RomStatus.supported
      ..genre = 'Puzzle'
      ..achievementCount = 20
      ..earnedAchievements = i.isEven ? i : 0
      ..numPlayersCasual = i * 100
      ..added = DateTime(2026, 2, i)
      ..lastPlayed = i.isEven ? DateTime(2026, 1, i) : null,
];

final _full = HomeContent.build(
  dashboard: buildHomeDashboard(_played),
  games: _played,
  systems: _systems,
  playlists: [
    Playlist(
      id: favoritesId,
      name: 'Favorites',
      builtin: true,
      members: {
        for (final r in _played.take(9))
          memberKeyFor(
              gameId: r.gameId, version: r.version, filePath: r.filePath),
      },
    ),
  ],
  day: DateTime(2026, 5, 5),
  // Two of them were started from the app.
  launches: Launches(
    counts: {_played[0].filePath: 2, _played[1].filePath: 1},
    last: {
      _played[0].filePath: DateTime(2026, 4, 2),
      _played[1].filePath: DateTime(2026, 4, 1),
    },
    starts: [
      (path: _played[0].filePath, at: DateTime(2026, 4, 2)),
      (path: _played[1].filePath, at: DateTime(2026, 4, 1)),
      (path: _played[0].filePath, at: DateTime(2026, 3, 1)),
    ],
  ),
);

// The systems across the top, a pinned game and a row side by side under it.
final _start = HomeLayout(sections: [
  const HomeSection(
      id: 1,
      kind: HomeKind.systems,
      design: HomeDesign.pictures,
      rect: HomeRect(0, 0, 24, 10)),
  HomeSection(
      id: 2,
      kind: HomeKind.game,
      design: HomeDesign.banner,
      rect: const HomeRect(0, 10, 12, 13),
      title: 'Next up',
      game: HomeGame.of(_games[0], 'Moss')),
  const HomeSection(
      id: 3,
      kind: HomeKind.randomPicks,
      design: HomeDesign.covers,
      rect: HomeRect(12, 10, 12, 13),
      title: 'Picks'),
]);

void main() {
  late HomeLayout layout;
  late List<String> opened;
  late bool done;
  late int changes;

  HomeActions actions() => HomeActions(
        store: PlaylistStore(),
        onOpen: (r) => opened.add(r.fileName),
        onPlay: (r) => opened.add('play ${r.fileName}'),
        onDetails: (r) => opened.add('details ${r.fileName}'),
        onIgnore: (_) {},
        onSystem: (s) => opened.add(s.name),
        onPlaylist: (_) {},
        // No file chooser in a test: a file that is not there.
        choosePicture: () async => '/none/mine.png',
      );

  Future<void> pump(
    WidgetTester tester,
    Size size, {
    bool editing = true,
    HomeLayout? from,
    HomeContent? content,
    double textScale = 1,
    double? width,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    layout = from ?? _start;
    opened = [];
    done = false;
    changes = 0;
    final shown = content ?? _content;
    await tester.pumpWidget(MaterialApp(
      // A new page each time, not the last one's state.
      key: UniqueKey(),
      theme: ThemeData(platform: TargetPlatform.windows),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: StatefulBuilder(
          builder: (context, setState) => editing
              ? HomeEditor(
                  layout: layout,
                  content: shown,
                  actions: actions(),
                  onChanged: (l) => setState(() {
                    layout = l;
                    changes++;
                  }),
                  onStartOver: () {},
                  onExport: () => opened.add('export'),
                  onImport: () => opened.add('import'),
                  onDone: () => done = true,
                )
              : HomePage(
                  layout: layout,
                  content: shown,
                  actions: actions(),
                  onEdit: () {}),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  // Lets the read of a file that is not there fail, which takes real time.
  Future<void> lost(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
  }

  Finder inDialog(String text) =>
      find.descendant(of: find.byType(UiDialog), matching: find.text(text));
  List<int> ids() => [for (final s in layout.sections) s.id];
  HomeRect rect(int id) => layout.rects[id]!;
  double top(WidgetTester tester, int id) =>
      tester.getTopLeft(find.byKey(ValueKey(id))).dy;
  const desktop = Size(1500, 1300), phone = Size(400, 900);

  // One step of the grid in a 1500 wide window: 5 of padding and 24 of margin
  // on each side leave 1442 for the 24 columns and their 23 gaps.
  const pitch = (1442 + 16) / 24, row = 20.0;

  testWidgets('a dragged section goes where it is dropped and pushes the rest',
      (tester) async {
    await pump(tester, desktop);
    final drag = await tester.startGesture(
        tester.getCenter(find.text('Picks')),
        kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(0, 30));
    await tester.pump();
    // Up to the top row: the systems are in the way there.
    await drag.moveBy(const Offset(0, -30 - 10 * row));
    await tester.pump();
    final pushed = top(tester, 1);
    expect(pushed, greaterThan(top(tester, 3)));

    // On to a free place: what was pushed is back where it was.
    await drag.moveBy(const Offset(0, 10 * row));
    await tester.pump();
    expect(top(tester, 1), lessThan(pushed));
    expect(changes, 0, reason: 'nothing is saved before the drop');

    await drag.moveBy(const Offset(0, -10 * row));
    await tester.pump();
    await drag.up();
    await tester.pump();
    expect(rect(3), const HomeRect(12, 0, 12, 13));
    expect(rect(1).y, 13);
    expectClear(layout.rects);
    // A phone lists them as the grid reads now.
    expect(ids(), [3, 1, 2]);
    expect(changes, 1);
    expect(opened, isEmpty);
  });

  testWidgets('a section dropped where it was changes nothing', (tester) async {
    await pump(tester, desktop);
    final drag = await tester.startGesture(
        tester.getCenter(find.text('Picks')),
        kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(0, -200));
    await tester.pump();
    await drag.moveBy(const Offset(0, 200));
    await tester.pump();
    await drag.up();
    await tester.pump();
    expect(changes, 0);
    expect(layout, same(_start));
  });

  testWidgets('a corner resizes the selected section, down to its smallest',
      (tester) async {
    await pump(tester, desktop);
    expect(find.byKey(HomeEditor.handleKey(1, 1)), findsNothing);
    await tester.tap(find.text('Next up'));
    await tester.pump();
    final corner = find.byKey(HomeEditor.handleKey(1, 1));
    expect(corner, findsOneWidget);
    expect(opened, isEmpty);

    var pull = await tester.startGesture(tester.getCenter(corner),
        kind: PointerDeviceKind.mouse);
    await pull.moveBy(const Offset(-3 * pitch, 2 * row));
    await tester.pump();
    expect(find.text('9 wide, 15 tall'), findsOneWidget);
    expect(changes, 0);
    await pull.up();
    await tester.pump();
    expect(rect(2), const HomeRect(0, 10, 9, 15));
    expect(find.text('9 wide, 15 tall'), findsNothing);

    // Far past its smallest size: it stops there.
    pull = await tester.startGesture(tester.getCenter(corner),
        kind: PointerDeviceKind.mouse);
    await pull.moveBy(const Offset(-900, -900));
    await tester.pump();
    await pull.up();
    await tester.pump();
    final least = layout.sections.firstWhere((s) => s.id == 2).min;
    expect(rect(2), HomeRect(0, 10, least.w, least.h(least.w)));

    // The top left corner keeps the bottom right one where it is, and what
    // the section grows over moves down.
    pull = await tester.startGesture(
        tester.getCenter(find.byKey(HomeEditor.handleKey(-1, -1))),
        kind: PointerDeviceKind.mouse);
    await pull.moveBy(const Offset(0, -4 * row));
    await tester.pump();
    await pull.up();
    await tester.pump();
    expect(rect(2), HomeRect(0, 6, least.w, least.h(least.w) + 4));
    expect(rect(1).y, rect(2).bottom);
    expectClear(layout.rects);
  });

  testWidgets('a finger resizes by the handles too', (tester) async {
    await pump(tester, desktop);
    await tester.tap(find.text('Next up'));
    await tester.pump();
    final pull = await tester.startGesture(
        tester.getCenter(find.byKey(HomeEditor.handleKey(0, 1))));
    await pull.moveBy(const Offset(0, 3 * row));
    await tester.pump();
    await pull.up();
    await tester.pump();
    expect(rect(2), const HomeRect(0, 10, 12, 16));
  });

  testWidgets('the options card sizes a section and stops at the limits',
      (tester) async {
    await pump(tester, desktop);
    await tester.tap(find.text('Play'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);

    // The dots: the header's are first.
    await tester.tap(find.byIcon(Icons.more_horiz).at(2));
    await tester.pumpAndSettle();
    Future<void> press(String tip) async {
      await tester.tap(find.byTooltip(tip));
      await tester.pumpAndSettle();
    }

    await press('Wider');
    expect(rect(2), const HomeRect(0, 10, 13, 13));
    // The row beside it had to make room.
    expect(rect(3).y, rect(2).bottom);

    await tester.tap(find.text('Full width'));
    await tester.pumpAndSettle();
    expect(rect(2), const HomeRect(0, 10, 24, 13));
    await press('Wider');
    expect(rect(2).w, homeColumns);
    await press('Taller');
    expect(rect(2).h, 14);

    final least = homeMinSize(HomeKind.game, HomeDesign.banner);
    for (var i = 0; i < 6; i++) {
      await press('Shorter');
    }
    expect(rect(2).h, least.h(24));

    // One game has no other design: its picture and two switches instead.
    expect(find.text('Covers'), findsNothing);
    expect(find.text('Automatic'), findsOneWidget);
    Finder toggle(String label) => find.descendant(
        of: find.widgetWithText(HomeSwitchRow, label),
        matching: find.byType(UiSwitch));
    expect(toggle('Include games without achievements'), findsNothing);
    await tester.tap(toggle('Show buttons'));
    await tester.pumpAndSettle();
    await tester.tap(toggle('Show progress'));
    await tester.pumpAndSettle();
    final section =
        HomeLayout.decode(layout.encode())!.sections.firstWhere((s) => s.id == 2);
    expect((section.showButtons, section.showProgress), (false, false));
    expect(find.text('Play'), findsNothing);
    expectClear(layout.rects);

    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Tonight');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(layout.sections.firstWhere((s) => s.id == 2).title, 'Tonight');

    final before = layout;
    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(layout.rects.keys, isNot(contains(2)));
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(layout.rects, before.rects);
  });

  testWidgets('a title can be hidden and shown again', (tester) async {
    await pump(tester, desktop);
    await tester.tap(find.byIcon(Icons.more_horiz).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(UiSwitch).first);
    await tester.pumpAndSettle();
    final hidden = HomeLayout.decode(layout.encode())!;
    expect(hidden.sections.map((s) => s.showTitle), [null, false, null]);

    // The section keeps its name for the editor; only Home leaves it out.
    for (final size in const [desktop, phone]) {
      await pump(tester, size, editing: false, from: hidden);
      expect(find.text('Next up'), findsNothing);
      expect(find.text('Picks'), findsOneWidget);
    }

    await pump(tester, phone, from: hidden);
    await tester.tap(find.byIcon(Icons.more_horiz).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show title'));
    await tester.pumpAndSettle();
    await pump(tester, phone, editing: false, from: layout);
    expect(find.text('Next up'), findsOneWidget);
  });

  test('the kinds of picture its own games lack are listed with the reason', () {
    RomResult game(String name) =>
        RomResult(filePath: '/r/gb/$name.gb', fileName: '$name.gb')
          ..status = RomStatus.supported;
    final boxed = game('Moss')..imageBoxArt = '/box';
    final shot = game('Fern')..imageIngame = '/shot';
    final content = HomeContent.build(
      dashboard: buildHomeDashboard(const []),
      games: [boxed, shot],
      systems: _systems,
      playlists: const [],
      day: DateTime(2026, 5, 5),
    );
    final pictures = homeSectionPictures(
        HomeSection(
            id: 1,
            kind: HomeKind.game,
            design: HomeDesign.banner,
            game: HomeGame.of(boxed, 'Moss')),
        content);
    expect(pictures.found, {GamePicture.boxArt});
    expect(homePictureChoice(GamePicture.boxArt, pictures), 'Box art');
    expect(homePictureChoice(GamePicture.screenshot, pictures),
        'Screenshot (none for this game)');
  });

  testWidgets('a pinned game can be changed from its options', (tester) async {
    await pump(tester, desktop);
    await tester.tap(find.byIcon(Icons.more_horiz).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose game'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog('Reed.sfc'));
    await tester.pumpAndSettle();
    final pinned = layout.sections.firstWhere((s) => s.id == 2);
    expect(pinned.game!.title, 'Reed.sfc');
    expect(pinned.rect, _start.rects[2]);
  });

  testWidgets('the keyboard moves and resizes a section, Escape finishes',
      (tester) async {
    await pump(tester, desktop);
    Future<void> press(LogicalKeyboardKey key, {bool shift = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
    }

    // Nothing is selected yet.
    await press(LogicalKeyboardKey.arrowDown);
    expect(changes, 0);
    await tester.tap(find.text('Next up'));
    await tester.pump();
    // At the left edge already.
    await press(LogicalKeyboardKey.arrowLeft);
    expect(changes, 0);
    await press(LogicalKeyboardKey.arrowDown);
    expect(rect(2), const HomeRect(0, 11, 12, 13));
    await press(LogicalKeyboardKey.arrowUp);
    expect(rect(2), _start.rects[2]);

    await press(LogicalKeyboardKey.arrowLeft, shift: true);
    await press(LogicalKeyboardKey.arrowDown, shift: true);
    expect(rect(2), const HomeRect(0, 10, 11, 14));
    // Into the row beside it: that one moves down.
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowRight);
    expect(rect(2).x, 2);
    expect(rect(3).y, rect(2).bottom);
    expectClear(layout.rects);

    // Reaching another section with Tab selects that one.
    Focus.of(tester.element(find.byIcon(Icons.more_horiz).at(1)))
        .requestFocus();
    await tester.pump();
    final before = rect(1);
    await press(LogicalKeyboardKey.arrowDown, shift: true);
    expect(rect(1), HomeRect(before.x, before.y, before.w, before.h + 1));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(done, isTrue);
  });

  testWidgets('a new section goes under the others, a game one asks which',
      (tester) async {
    await pump(tester, desktop);
    await tester.tap(find.text('Add section'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pinned game'));
    await tester.pumpAndSettle();
    expect(inDialog('Ivy.sfc'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'ree');
    await tester.pump();
    expect(inDialog('Ivy.sfc'), findsNothing);
    await tester.tap(inDialog('Reed.sfc'));
    await tester.pumpAndSettle();
    final added = layout.sections.last;
    expect(added.game!.title, 'Reed.sfc');
    expect(added.id, 4);
    expect((added.rect.x, added.rect.y), (0, 23));
    expectClear(layout.rects);
    // It is the selected one, ready to be sized.
    expect(find.byKey(HomeEditor.handleKey(1, 1)), findsOneWidget);
  });

  testWidgets('an own row is made from rules and put on Home', (tester) async {
    await pump(tester, desktop);
    await tester.tap(find.text('Add section'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Your own row of games'));
    await tester.pumpAndSettle();
    // No rule yet: the whole library.
    expect(find.text('5 games match'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'My games'), findsOneWidget);

    await tester.tap(find.text('Add a rule'));
    await tester.pumpAndSettle();
    // Only what this library can be told apart by: no genre, no progress.
    expect(find.text('Genre'), findsNothing);
    expect(find.text('Progress'), findsNothing);
    await tester.tap(find.text('System').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snow System').last);
    await tester.pump();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    expect(find.text('4 games match'), findsOneWidget);
    // The name follows the rules until one is typed.
    expect(find.widgetWithText(TextField, 'Snow System'), findsOneWidget);

    // A second value in the same rule: either one matches.
    await tester.tap(find.bySemanticsLabel('System').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pocket System').last);
    await tester.pump();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    expect(find.text('5 games match'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Cartridges');
    await tester.pump();
    // Taking the rule out again: the typed name stays.
    await tester.tap(find.byTooltip('Remove this rule'));
    await tester.pumpAndSettle();
    expect(inDialog('Snow System'), findsNothing);
    expect(find.widgetWithText(TextField, 'Cartridges'), findsOneWidget);

    await tester.tap(find.text('Add a rule'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('System').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snow System').last);
    await tester.pump();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add to Home'));
    await tester.pumpAndSettle();
    final added = layout.sections.last;
    expect(added.kind, HomeKind.ownRow);
    expect(added.title, 'Cartridges');
    expect(added.rules!.systems, {'/r/snes'});
    expect((added.rect.x, added.rect.y), (0, 23));
    expect(find.text('Cartridges'), findsOneWidget);

    // Its rules open again from its options, with Save this time.
    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change games'));
    await tester.pumpAndSettle();
    expect(find.text('Add to Home'), findsNothing);
    expect(find.text('4 games match'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove this rule'));
    await tester.pumpAndSettle();
    expect(find.text('5 games match'), findsOneWidget);
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    final saved = layout.sections.last;
    expect(saved.rules!.systems, isEmpty);
    expect(saved.title, 'Cartridges');
    expect(saved.rect, added.rect);
  });

  testWidgets('an own row that matches nothing says so while editing only',
      (tester) async {
    final none = HomeLayout(sections: [
      ..._start.sections,
      const HomeSection(
          id: 9,
          kind: HomeKind.ownRow,
          design: HomeDesign.covers,
          rect: HomeRect(0, 23, 24, 12),
          title: 'Chess games',
          rules: HomeRules(genres: {'Chess'})),
    ]);
    await pump(tester, desktop, from: none);
    expect(find.text('Chess games'), findsOneWidget);
    expect(find.textContaining('No games match these rules'), findsOneWidget);
    await pump(tester, desktop, from: none, editing: false);
    expect(find.text('Chess games'), findsNothing);
  });

  testWidgets('a phone edits a list, and its order leaves the grid alone',
      (tester) async {
    await pump(tester, phone);
    expect(find.byKey(HomeEditor.handleKey(1, 1)), findsNothing);
    final grip = tester.getCenter(find.byIcon(Icons.drag_indicator).first);
    final drag = await tester.startGesture(grip);
    for (var i = 0; i < 9; i++) {
      await drag.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(ids(), [2, 1, 3]);
    expect(layout.rects, _start.rects);

    // The dots: the header's are first.
    await tester.tap(find.byIcon(Icons.more_horiz).at(1));
    await tester.pumpAndSettle();
    // One game: no design to change, its buttons can go.
    expect(find.text('Change design'), findsNothing);
    await tester.tap(find.text('Hide buttons'));
    await tester.pumpAndSettle();
    expect(layout.sections.first.showButtons, isFalse);
    expect(ids(), [2, 1, 3]);
  });

  testWidgets('a phone makes an own row on a page of its own', (tester) async {
    await pump(tester, phone);
    await tester.ensureVisible(find.text('Add section'));
    await tester.tap(find.text('Add section'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Your own row of games'));
    await tester.tap(find.text('Your own row of games'));
    await tester.pumpAndSettle();
    expect(find.text('Your own row'), findsOneWidget);
    expect(find.text('5 games match'), findsOneWidget);
    expect(find.byType(UiDialog), findsNothing);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(layout.sections.last.kind, HomeKind.ownRow);
    expect(layout.sections.last.title, 'My games');
    expect(find.text('My games'), findsOneWidget);
  });

  testWidgets(
      'Home follows the grid in a wide window and the list on a phone',
      (tester) async {
    // The list says 3, 1, 2; the grid says 1, then 2 beside 3.
    final mixed = _start.moved(2, 0);
    double y(String title) => tester.getTopLeft(find.text(title)).dy;
    await pump(tester, desktop, editing: false, from: mixed);
    expect(y('My systems'), lessThan(y('Picks')));
    expect(y('Picks'), y('Next up'));
    expect(tester.getTopLeft(find.text('Next up')).dx,
        lessThan(tester.getTopLeft(find.text('Picks')).dx));

    await pump(tester, phone, editing: false, from: mixed);
    expect(y('Picks'), lessThan(y('My systems')));
    expect(y('My systems'), lessThan(y('Next up')));
  });

  testWidgets('Home leaves out what is empty and closes the rows it took',
      (tester) async {
    final gappy = HomeLayout(sections: [
      _start.sections[0],
      // Nothing was played: this one has nothing to show.
      const HomeSection(
          id: 9,
          kind: HomeKind.jumpBackIn,
          design: HomeDesign.list,
          rect: HomeRect(0, 10, 24, 9)),
      _start.sections[1].copyWith(rect: const HomeRect(0, 19, 12, 13)),
    ]);
    await pump(tester, desktop, editing: false, from: gappy);
    expect(find.text('Jump back in'), findsNothing);
    final systems = tester.getRect(find.byKey(const ValueKey(1)));
    expect(tester.getRect(find.byKey(const ValueKey(2))).top,
        systems.bottom + HomeGridMetrics.gap);
    await tester.tap(find.text('Snow System'));
    expect(opened, ['Snow System']);
    expect(find.text('Edit Home'), findsOneWidget);

    // While editing it keeps its place and says why it is empty.
    await pump(tester, desktop, from: gappy);
    expect(find.text('Jump back in'), findsOneWidget);
    expect(top(tester, 2) - top(tester, 1), moreOrLessEquals(19 * row));
  });

  testWidgets(
      'every kind and design fits, at its smallest and large, '
      'also with large text and in a narrow window', (tester) async {
    final game = HomeGame.of(_played[0], 'Quest');
    HomeLayout all({required bool small}) {
      var id = 0, y = 0;
      final sections = <HomeSection>[];
      for (final kind in HomeKind.values) {
        for (final design in kind.designs) {
          final section = HomeSection(
            id: ++id,
            kind: kind,
            design: design,
            game: kind == HomeKind.game ? game : null,
            playlistId: kind == HomeKind.playlist ? favoritesId : null,
            rules: kind == HomeKind.ownRow ? const HomeRules() : null,
            // A full grid with one cell left empty, its pictures as logos.
            grid: kind == HomeKind.gameGrid
                ? const HomeGameGrid(columns: 6, rows: 3).filling([
                    for (final r in _played) HomeGame.of(r, r.gameTitle!),
                  ])
                : null,
            picture: kind == HomeKind.gameGrid ? GamePicture.logo : null,
            image: kind == HomeKind.picture ? '/none/mine.png' : null,
            text: kind == HomeKind.text
                ? HomeText(body: 'A line of my own. ' * 80)
                : null,
          );
          final min = section.min;
          final rect = small
              ? HomeRect(0, y, min.w, min.h(min.w))
              : HomeRect(0, y, homeColumns, 30);
          y = rect.bottom;
          sections.add(section.copyWith(rect: rect));
        }
      }
      return HomeLayout(
        header: const HomeHeader(style: HomeHeaderStyle.picture, title: 'Mine'),
        sections: sections,
      );
    }

    final small = all(small: true), large = all(small: false);
    for (final s in small.sections) {
      expect(_full.isEmpty(s, small), isFalse,
          reason: '${s.kind.name} ${s.design.name} must have something in it');
    }
    // The narrowest Home with a grid: a 900 wide window, less its side menu.
    const narrow = Size(900, 1000);
    for (final (size, width, scale) in [
      (desktop, null, 1.0),
      (desktop, null, 1.5),
      (narrow, 650.0, 1.0),
      (narrow, 650.0, 1.5),
      (phone, null, 1.0),
      (phone, null, 1.5),
    ]) {
      for (final from in [small, large]) {
        for (final editing in [false, true]) {
          // A phone has one look for every size, and a list to edit.
          if (size == phone && (editing || from == large)) continue;
          await pump(tester, size,
              from: from,
              content: _full,
              editing: editing,
              textScale: scale,
              width: width);
          expect(tester.takeException(), isNull,
              reason: '${from == small ? 'smallest' : 'large'} sections, '
                  '${width ?? size.width} wide, text x$scale, '
                  'editing $editing');
        }
      }
    }
  });

  testWidgets('the window of an own row fits a short window and large text',
      (tester) async {
    final row = HomeLayout(sections: [
      const HomeSection(
          id: 1,
          kind: HomeKind.ownRow,
          design: HomeDesign.covers,
          rect: HomeRect(0, 0, 24, 12),
          title: 'Puzzles',
          rules: HomeRules(genres: {'Puzzle'}, tags: {'Japan'}, count: 6)),
    ]);
    for (final size in const [Size(950, 620), phone]) {
      await pump(tester, size, from: row, content: _full, textScale: 1.5);
      await tester.tap(find.byIcon(Icons.more_horiz).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change games'));
      await tester.pumpAndSettle();
      expect(find.text('14 games match'), findsOneWidget);
      expect(find.text('6 games'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$size');

      // A rule's list of values, and the orders a library with achievements
      // can have.
      await tester.tap(find.bySemanticsLabel('Genre').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'values, $size');
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Name').last);
      await tester.tap(find.text('Name').last);
      await tester.pumpAndSettle();
      expect(find.text('Most players first'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'orders, $size');
    }
  });

  testWidgets('the header can be hidden and shown again', (tester) async {
    await pump(tester, desktop);
    // The header's dots are the first.
    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await tester.pumpAndSettle();
    final header = find.widgetWithText(MergeSemantics, 'Show header');
    final toggle =
        find.descendant(of: header, matching: find.byType(UiSwitch));
    expect(tester.widget<UiSwitch>(toggle).value, isTrue);
    expect(find.text('Plain'), findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(layout.header.style, HomeHeaderStyle.none);
    // Nothing to set about a header that is not shown.
    expect(find.text('Plain'), findsNothing);
    expect(HomeLayout.decode(layout.encode())!.header.style,
        HomeHeaderStyle.none);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    // No game was chosen for a picture, so it comes back plain.
    expect(layout.header.style, HomeHeaderStyle.plain);
    expect(find.text('Plain'), findsOneWidget);
  });

  testWidgets('Add a section keeps one game and several games apart',
      (tester) async {
    // Not until all is still: the loading badges keep turning.
    Future<void> openAdd() async {
      await tester.tap(find.text('Add section'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await pump(tester, phone, content: _full);
    await tester.ensureVisible(find.text('Add section'));
    await openAdd();
    expect(tester.takeException(), isNull);

    await pump(tester, desktop, content: _full);
    await openAdd();
    for (final heading in ['One game', 'Several games', 'More']) {
      expect(inDialog(heading), findsOneWidget);
    }
    // Each is shown as it will look.
    expect(
        find.descendant(
            of: find.byType(UiDialog), matching: find.byType(HomeSectionBody)),
        findsAtLeastNWidgets(10));
    // Each of them once as one game and once as a row.
    expect(inDialog('Closest to beat'), findsNWidgets(2));
    await tester.tap(inDialog('Last played'));
    await tester.pumpAndSettle();
    final one = layout.sections.last;
    expect((one.kind, one.single), (HomeKind.jumpBackIn, true));

    await openAdd();
    await tester.ensureVisible(inDialog('Most played'));
    await tester.tap(inDialog('Most played'));
    await tester.pumpAndSettle();
    final row = layout.sections.last;
    expect((row.kind, row.single), (HomeKind.mostPlayed, false));
    // The row says how often, and is never offered as one game.
    expect(find.text('Started 2 times'), findsOneWidget);
    expect(find.text('Started once'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    expect(find.text('Covers with names'), findsOneWidget);
    expect(find.text('One game'), findsNothing);
    expect(find.text('Show buttons'), findsNothing);
  });

  testWidgets('a grid of games is filled cell by cell and put on Home',
      (tester) async {
    await pump(tester, desktop);
    await tester.tap(find.text('Add section'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog('Grid of games'));
    await tester.pumpAndSettle();
    // Four columns and two rows of empty cells to start with.
    expect(find.bySemanticsLabel(RegExp(r'^Cell \d, empty$')), findsNWidgets(8));
    await tester.tap(find.byTooltip('Fewer columns'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(r'^Cell \d, empty$')), findsNWidgets(6));

    // Ticked games fill the free cells from the clicked one on.
    await tester.tap(find.bySemanticsLabel('Cell 2, empty'));
    await tester.pumpAndSettle();
    expect(find.text('6 cells are free'), findsOneWidget);
    await tester.tap(find.text('Kelp.gb').last);
    await tester.pump();
    await tester.tap(find.text('Moss.sfc').last);
    await tester.pump();
    expect(find.text('4 cells are free'), findsOneWidget);
    await tester.tap(find.text('Add 2 games'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Cell 2, Kelp.gb'), findsOneWidget);
    expect(find.bySemanticsLabel('Cell 3, Moss.sfc'), findsOneWidget);

    // The menu of a cell moves it with the keyboard too.
    await tester.tap(find.bySemanticsLabel('Cell 2, Kelp.gb'));
    await tester.pumpAndSettle();
    expect(find.text('Same as the grid'), findsOneWidget);
    await tester.tap(find.text('Move left'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Cell 1, Kelp.gb'), findsOneWidget);

    // Fewer cells keep the games that no longer fit, and say so.
    await tester.tap(find.byTooltip('Fewer rows'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Fewer columns'));
    await tester.pumpAndSettle();
    expect(find.textContaining("1 game doesn't fit"), findsOneWidget);
    await tester.tap(find.byTooltip('More columns'));
    await tester.pumpAndSettle();
    expect(find.textContaining("doesn't fit"), findsNothing);

    await tester.tap(find.text('Add to Home'));
    await tester.pumpAndSettle();
    final added = layout.sections.last;
    expect((added.kind, added.grid!.columns, added.grid!.rows),
        (HomeKind.gameGrid, 3, 1));
    expect([for (final s in added.grid!.slots) s?.game.title],
        ['Kelp.gb', null, 'Moss.sfc']);
    expectClear(layout.rects);

    // Its options: more rows make it taller where it has to be.
    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    expect(find.text('Change games'), findsOneWidget);
    expect(find.byType(UiDropdown<GamePicture?>), findsOneWidget);
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.byTooltip('More rows'));
      await tester.pumpAndSettle();
    }
    final tall = layout.sections.last;
    expect(tall.grid!.rows, 8);
    expect(tall.rect.h, greaterThanOrEqualTo(tall.min.h(tall.rect.w)));
    expectClear(layout.rects);
    expect(tester.takeException(), isNull);

    // On Home a click opens the game, on a phone as well.
    for (final size in const [desktop, phone]) {
      await pump(tester, size, editing: false, from: layout);
      await tester.tap(find.bySemanticsLabel('Kelp.gb').last);
      expect(opened, ['Kelp.gb']);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a grid whose game is gone keeps the cell and says so',
      (tester) async {
    final grid = HomeSection(
      id: 9,
      kind: HomeKind.gameGrid,
      design: HomeDesign.grid,
      rect: const HomeRect(0, 0, 12, 14),
      grid: const HomeGameGrid(columns: 2, rows: 1).filling([
        const HomeGame(key: 'path:/x.sfc', path: '/x.sfc', title: 'Dapple'),
        HomeGame.of(_games[0], 'Moss'),
      ]),
    );
    final from = HomeLayout(sections: [grid]);
    await pump(tester, desktop, editing: false, from: from);
    expect(find.text('Dapple'), findsNothing);
    expect(find.bySemanticsLabel('Moss.sfc'), findsOneWidget);

    await pump(tester, phone, from: from);
    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change games'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not in your library right now'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Cell 1, Dapple'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sections about starts say how to fill them, Home hides them',
      (tester) async {
    const from = HomeLayout(sections: [
      HomeSection(
          id: 1,
          kind: HomeKind.sessions,
          design: HomeDesign.list,
          rect: HomeRect(0, 0, 12, 12)),
      HomeSection(
          id: 2,
          kind: HomeKind.mostPlayed,
          design: HomeDesign.covers,
          rect: HomeRect(12, 0, 12, 12)),
    ]);
    await pump(tester, desktop, from: from);
    expect(find.text('Start a game from RARM and it shows up here'),
        findsNWidgets(2));
    await pump(tester, desktop, editing: false, from: from);
    expect(find.text('Start a game from RARM and it shows up here'),
        findsNothing);

    // With starts: the list of them, the newest first, and a click opens one.
    await pump(tester, desktop, editing: false, from: from, content: _full);
    expect(find.text('The Rather Long Quest Of Number 1'), findsWidgets);
    await tester.tap(find.text('The Rather Long Quest Of Number 2').first);
    expect(opened, ['Quest 2 (Japan).sfc']);
  });

  testWidgets('Surprise me swaps its game alone, with its buttons hidden too',
      (tester) async {
    const from = HomeLayout(sections: [
      HomeSection(
          id: 1,
          kind: HomeKind.randomPicks,
          design: HomeDesign.banner,
          rect: HomeRect(0, 0, 12, 13)),
    ]);
    String shown() => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((t) => t.endsWith('.sfc') || t.endsWith('.gb'));
    await pump(tester, desktop, editing: false, from: from);
    final seen = [shown()];
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Pick another'));
      await tester.pump();
      // Never the one it just showed, nor one of the last few: five games.
      expect(seen, isNot(contains(shown())));
      seen.add(shown());
    }
    expect(seen.toSet(), hasLength(5));
    // Nothing was saved and nothing else rebuilt for it.
    expect(changes, 0);

    // Narrow, it is an icon with a tooltip.
    await pump(tester, desktop,
        editing: false,
        from: HomeLayout(sections: [
          from.sections.single.copyWith(rect: const HomeRect(0, 0, 6, 11)),
        ]));
    expect(find.text('Pick another'), findsNothing);
    final before = shown();
    await tester.tap(find.byTooltip('Pick another'));
    await tester.pump();
    expect(shown(), isNot(before));

    // Its options, and the button that stays without the others.
    await pump(tester, desktop, from: from);
    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    expect(find.text('Leave out finished games'), findsOneWidget);
    await tester.tap(find.text('Systems'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog('Pocket System'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    expect(layout.sections.single.rules!.systems, {'/r/gb'});
    expect(_content.gamesOf(layout.sections.single).single.fileName, 'Kelp.gb');

    await pump(tester, phone,
        editing: false,
        from: HomeLayout(
            sections: [from.sections.single.copyWith(showButtons: false)]));
    expect(find.text('Play'), findsNothing);
    expect(find.text('Pick another'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a text is written in its window and shown on Home',
      (tester) async {
    await pump(tester, desktop);
    await tester.tap(find.text('Add section'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(inDialog('Text'));
    await tester.tap(inDialog('Text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'House rules');
    await tester.enterText(
        find.byType(TextField).last, 'One game at a time. See rarm.example');
    await tester.tap(find.text('Large'));
    await tester.tap(find.text('Centre'));
    await tester.pump();
    await tester.tap(find.text('Add to Home'));
    await tester.pumpAndSettle();
    final added = HomeLayout.decode(layout.encode())!.sections.last;
    expect((added.kind, added.title), (HomeKind.text, 'House rules'));
    expect((added.text!.size, added.text!.centred, added.text!.card),
        (HomeTextSize.large, true, true));

    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    expect(find.text('Change text'), findsOneWidget);
    // It draws no games: no picture type to choose.
    expect(find.text('Automatic'), findsNothing);

    for (final size in const [desktop, phone]) {
      await pump(tester, size, editing: false, from: layout);
      expect(find.text('House rules'), findsOneWidget);
      final body = find.text('One game at a time. See rarm.example');
      expect(tester.widget<Text>(body).textAlign, TextAlign.center);
      // Plain text: a click on it does nothing.
      await tester.tap(body, warnIfMissed: false);
      expect(opened, isEmpty);
    }

    // A phone changes it in the same window.
    final before = layout;
    await pump(tester, phone, from: before);
    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change text'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Small'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(layout.sections.last.text!.size, HomeTextSize.small);
  });

  testWidgets('a picture of the user\'s own is added, and a lost one says so',
      (tester) async {
    await pump(tester, desktop);
    await tester.tap(find.text('Add section'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(inDialog('A picture of your own'));
    await tester.tap(inDialog('A picture of your own'));
    await tester.pumpAndSettle();
    final added = layout.sections.last;
    expect((added.kind, added.image, added.fill),
        (HomeKind.picture, '/none/mine.png', true));
    // The file of this test is not there.
    await lost(tester);
    expect(find.textContaining('This picture cannot be shown'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    expect(find.text('Change picture'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.widgetWithText(HomeSwitchRow, 'Fill the space'),
        matching: find.byType(UiSwitch)));
    await tester.pumpAndSettle();
    expect(layout.sections.last.fill, isFalse);

    // On Home it leaves nothing, on a phone as well.
    for (final size in const [desktop, phone]) {
      await pump(tester, size, editing: false, from: layout);
      await lost(tester);
      expect(find.textContaining('This picture cannot be shown'), findsNothing);
      expect(tester.takeException(), isNull);
    }
    await pump(tester, phone, from: layout);
    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fill the space'));
    await tester.pumpAndSettle();
    expect(layout.sections.last.fill, isTrue);
  });

  testWidgets('Recently added says when each game came', (tester) async {
    final now = DateTime.now();
    final games = [
      RomResult(filePath: '/r/snes/Moss.sfc', fileName: 'Moss.sfc')
        ..added = now,
      RomResult(filePath: '/r/snes/Fern.sfc', fileName: 'Fern.sfc')
        ..added = now.subtract(const Duration(days: 1)),
      RomResult(filePath: '/r/snes/Reed.sfc', fileName: 'Reed.sfc')
        ..added = DateTime(2020, 3, 9),
    ];
    final content = HomeContent.build(
      dashboard: buildHomeDashboard(const []),
      games: games,
      systems: _systems,
      playlists: const [],
      day: DateTime(2026, 5, 5),
    );
    const from = HomeLayout(sections: [
      HomeSection(
          id: 1,
          kind: HomeKind.recentlyAdded,
          design: HomeDesign.list,
          rect: HomeRect(0, 0, 24, 14)),
    ]);
    await pump(tester, desktop, editing: false, from: from, content: content);
    expect(find.textContaining('Added today'), findsOneWidget);
    expect(find.textContaining('Added yesterday'), findsOneWidget);
    expect(find.textContaining('Added on Mar 9, 2020'), findsOneWidget);
    // Nothing stored yet: the editor says how it fills.
    await pump(tester, desktop, from: from);
    expect(find.text('Scan your library and new games show up here'),
        findsOneWidget);
  });

  testWidgets('the ready-made Homes are shown to choose from', (tester) async {
    for (final size in [desktop, phone]) {
      await pump(tester, size, content: _full);
      chooseHomeStart(
        tester.element(find.byType(HomeEditor)),
        presets: {
          for (final p in HomePreset.values)
            p: presetLayout(p, _full,
                hasWideArt: (_) => false,
                hasPicture: (_, _) => false,
                titleOf: (r) => r.gameTitle ?? r.fileName),
        },
        content: _full,
        actions: actions(),
        canReset: true,
      );
      // Not until all is still: a loading section keeps turning.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Trophy hunter'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });

  testWidgets('without a header Edit Home is at the top right, also with a '
      'large picture that has something beside it', (tester) async {
    for (final width in [15, homeColumns]) {
      await pump(
        tester,
        desktop,
        editing: false,
        from: HomeLayout(
          header: const HomeHeader(style: HomeHeaderStyle.none),
          sections: [
            HomeSection(
                id: 1,
                kind: HomeKind.game,
                design: HomeDesign.banner,
                rect: HomeRect(0, 0, width, 20),
                game: HomeGame.of(_games[0], 'Moss')),
            if (width < homeColumns)
              HomeSection(
                  id: 2,
                  kind: HomeKind.randomPicks,
                  design: HomeDesign.covers,
                  rect: HomeRect(width, 0, homeColumns - width, 20)),
          ],
        ),
      );
      final button = tester.getTopRight(find.byType(EditHomeButton));
      expect(button.dx, greaterThan(desktop.width - 60), reason: '$width');
      expect(button.dy, lessThan(80), reason: '$width');
    }
  });

  testWidgets('Import and Export are there while editing, at any size',
      (tester) async {
    for (final size in [desktop, const Size(1000, 800), phone]) {
      await pump(tester, size);
      for (final label in ['Import', 'Export']) {
        await tester.ensureVisible(find.text(label));
        await tester.pump();
        await tester.tap(find.text(label));
      }
      expect(opened, ['import', 'export'], reason: '$size');
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });
}
