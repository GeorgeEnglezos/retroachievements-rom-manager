import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/services/home_dashboard.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/widgets/bigpicture/couch_home.dart';
import 'package:rarm/widgets/bigpicture/couch_hero.dart';
import 'package:rarm/widgets/bigpicture/home_shelf.dart';

RomResult _g(String path, String title) =>
    RomResult(filePath: path, fileName: '$title.sfc')
      ..gameTitle = title
      ..earnedAchievements = 3
      ..achievementCount = 10;

HomeDashboard _dashboard({
  List<RomResult> row = const [],
  List<RomResult> unplayed = const [],
}) => HomeDashboard(
  spotlight: _g('/a.sfc', 'Alpha'),
  beatSpotlight: _g('/b.sfc', 'Beta'),
  continuePlaying: row,
  closestToMastery: const [],
  popularUnplayed: unplayed,
  stats: DashboardStats.empty,
);

void main() {
  void size(WidgetTester tester, Size s) {
    tester.view.physicalSize = s;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Widget app({
    List<RomResult> row = const [],
    List<RomResult> unplayed = const [],
  }) => MaterialApp(
    home: Scaffold(
      body: CouchHome(
        dashboard: _dashboard(row: row, unplayed: unplayed),
        store: PlaylistStore(),
        onOpen: (_) {},
        onPlay: (_) {},
        onDetails: (_) {},
        onIgnore: (_) {},
      ),
    ),
  );

  group('CouchHome featured games', () {
    testWidgets('stack vertically on a phone-width screen', (tester) async {
      size(tester, const Size(360, 800));
      await tester.pumpWidget(app());

      final heroes = find.byType(CouchHero);
      expect(heroes, findsNWidgets(2));
      final beatCenter = tester.getCenter(heroes.first);
      final masteryCenter = tester.getCenter(heroes.last);
      expect(beatCenter.dx, masteryCenter.dx);
      expect(beatCenter.dy, lessThan(masteryCenter.dy));
    });

    testWidgets('stay side by side on a wider compact screen', (tester) async {
      size(tester, const Size(700, 800));
      await tester.pumpWidget(app());

      final heroes = find.byType(CouchHero);
      expect(heroes, findsNWidgets(2));
      final beatCenter = tester.getCenter(heroes.first);
      final masteryCenter = tester.getCenter(heroes.last);
      expect(beatCenter.dy, masteryCenter.dy);
      expect(beatCenter.dx, lessThan(masteryCenter.dx));
    });
  });

  testWidgets('a long name keeps a phone card at the same height', (
    tester,
  ) async {
    size(tester, const Size(360, 800));
    double height() => tester.getSize(find.byType(CouchHero)).height;
    Widget card(String title) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CouchHero(
            rom: _g('/l.sfc', title),
            title: 'Closest to beat',
            onPlay: () {},
            onDetails: () {},
            onIgnore: () {},
          ),
        ),
      ),
    );
    await tester.pumpWidget(card('Alpha'));
    final short = height();
    await tester.pumpWidget(card('The Remarkably Long Voyage Of Alpha'));
    expect(tester.takeException(), isNull);
    expect(height(), short);
  });

  testWidgets('hovering the big card anywhere rolls a long name', (
    tester,
  ) async {
    size(tester, const Size(420, 800));
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    const name = 'The Remarkably Long Voyage Of Alpha And Beta';
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      home: Scaffold(
        body: CouchHero(
          rom: _g('/l.sfc', name),
          title: 'Closest to beat',
          onPlay: () {},
          onDetails: () {},
          onIgnore: () {},
        ),
      ),
    ));
    expect(find.text(name), findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    // Beside the buttons, well away from the name.
    await mouse.moveTo(
        tester.getCenter(find.byIcon(Icons.play_arrow)) + const Offset(250, 0));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Two copies: the name and the one following it round.
    expect(find.text(name), findsNWidgets(2));
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.text(name), findsOneWidget);
  });

  group('rows', () {
    final games = [for (var i = 0; i < 12; i++) _g('/$i.sfc', 'Game $i')];

    testWidgets(
      'the desktop layout fits whole tiles and never scrolls sideways',
      (tester) async {
        size(tester, const Size(1210, 900)); // the page beside a 230 menu
        await tester.pumpWidget(app(row: games));
        await tester.pump();

        final shown = find.byType(HomeTile).evaluate().length;
        expect(shown, lessThan(games.length));
        // A full row's tiles stretch to end flush with the row.
        final rowRight = tester.getTopRight(find.byType(HomeShelf)).dx;
        expect(
          tester.getTopRight(find.byType(HomeTile).last).dx,
          moreOrLessEquals(rowRight, epsilon: 0.5),
        );
      },
    );

    // (games started, games in the unplayed row)
    for (final (started, unplayed) in [(6, 12), (12, 6), (2, 12), (12, 12)]) {
      testWidgets('$started started and $unplayed unplayed share the columns', (
        tester,
      ) async {
        size(tester, const Size(1210, 900));
        await tester.pumpWidget(app(
          row: games.take(started).toList(),
          unplayed: games.take(unplayed).toList(),
        ));
        await tester.pump();

        List<Rect> tiles(int row) => [
              for (final e in find
                  .descendant(
                      of: find.byType(HomeShelf).at(row),
                      matching: find.byType(HomeTile))
                  .evaluate())
                tester.getRect(find.byWidget(e.widget)),
            ];
        final (top, bottom) = (tiles(0), tiles(1));
        if (started > 2) expect(top.length, bottom.length);
        for (var i = 0; i < top.length; i++) {
          expect(top[i].left, bottom[i].left);
          expect(top[i].width, bottom[i].width);
        }
        // With only two started games the other row still fills the width.
        expect(
          bottom.last.right,
          moreOrLessEquals(tester.getTopRight(find.byType(HomeShelf).last).dx,
              epsilon: 0.5),
        );
      });
    }

    // Overflow stripes don't show in profile builds, so the test is the
    // guard: the narrowest desktop, the board's window and a maximized one.
    for (final width in [900.0, 1440.0, 2576.0]) {
      testWidgets('lays out without overflow at $width wide', (tester) async {
        size(tester, Size(width, 900));
        await tester.pumpWidget(app(row: games));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the narrowest desktop window, beside the menu, still fits', (
      tester,
    ) async {
      size(tester, const Size(900, 600));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                const SizedBox(width: 230),
                Expanded(
                  child: CouchHome(
                    dashboard: HomeDashboard(
                      spotlight: games[0],
                      beatSpotlight: games[1],
                      continuePlaying: games,
                      closestToMastery: games,
                      popularUnplayed: games,
                      stats: DashboardStats.empty,
                    ),
                    store: PlaylistStore(),
                    onOpen: (_) {},
                    onPlay: (_) {},
                    onDetails: (_) {},
                    onIgnore: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(HomeShelf), findsNWidgets(3));
    });

    testWidgets('a phone slides the row sideways, past what fits', (
      tester,
    ) async {
      size(tester, const Size(360, 800));
      await tester.pumpWidget(app(row: games));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(HomeTile).first).width,
          HomeTile.naturalSize);

      final row = find.descendant(
          of: find.byType(HomeShelf), matching: find.byType(Scrollable));
      await tester.scrollUntilVisible(find.text('Game 11'), 300,
          scrollable: row);
      expect(find.text('Game 11'), findsOneWidget);
    });
  });

  group('CouchHero.textWidthFor', () {
    test('keeps the drawn 330 on the board and grows to 480 when wide', () {
      expect(CouchHero.textWidthFor(528), 330);
      expect(CouchHero.textWidthFor(700), greaterThan(330));
      expect(CouchHero.textWidthFor(1100), 480);
    });
  });

  group('HomeShelf.tilesFor', () {
    // The board's row is 840 wide and holds seven tiles.
    test('seven tiles fit the drawn row', () {
      expect(HomeShelf.tilesFor(840), 7);
    });

    test('a tile more needs room for the tile and its gap', () {
      final w = 7 * (HomeTile.naturalSize + HomeShelf.gap) - HomeShelf.gap;
      expect(HomeShelf.tilesFor(w), 7);
      expect(HomeShelf.tilesFor(w - 1), 6);
    });

    test('never drops below one', () {
      expect(HomeShelf.tilesFor(10), 1);
    });
  });
}
