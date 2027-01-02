import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/game_art.dart' show GamePicture;
import 'package:rarm/services/home_grid.dart';
import 'package:rarm/services/home_layout.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:rarm/services/rom_filter.dart' show ProgressState;
import 'package:shared_preferences/shared_preferences.dart';

import 'home_grid_test.dart' show expectClear;

HomeSection _s(int id, HomeRect rect,
        {HomeDesign design = HomeDesign.covers}) =>
    HomeSection(
        id: id, kind: HomeKind.randomPicks, design: design, rect: rect);

List<int> _ids(HomeLayout l) => [for (final s in l.sections) s.id];

/// Every section is on the grid, none over another, none smaller than it may
/// be.
void expectArranged(HomeLayout layout) {
  expectClear(layout.rects);
  for (final s in layout.sections) {
    expect(fitRect(s.rect, s.min), s.rect,
        reason: '${s.kind.name} ${s.design.name} is too small at ${s.rect}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a layout survives saving, places and rules included', () {
    const game = HomeGame(key: 'path:/a.sfc', path: '/a.sfc', title: 'Moss');
    const layout = HomeLayout(
      header: HomeHeader(
          style: HomeHeaderStyle.picture,
          title: 'Mine',
          line: HomeHeaderLine.mastered,
          game: game),
      sections: [
        HomeSection(
            id: 4,
            kind: HomeKind.game,
            design: HomeDesign.banner,
            rect: HomeRect(0, 0, 24, 20),
            title: 'Next',
            game: game),
        HomeSection(
            id: 2,
            kind: HomeKind.playlist,
            design: HomeDesign.stack,
            rect: HomeRect(0, 20, 9, 11),
            playlistId: 'favorites'),
        HomeSection(
          id: 7,
          kind: HomeKind.ownRow,
          design: HomeDesign.list,
          rect: HomeRect(9, 20, 15, 11),
          title: 'Short ones',
          rules: HomeRules(
            systems: {'/r/snes'},
            progress: {ProgressState.notStarted, ProgressState.started},
            genres: {'Puzzle'},
            tags: {'Japan'},
            playlists: {'favorites'},
            order: HomeRowOrder.players,
            count: 8,
          ),
        ),
      ],
    );
    final back = HomeLayout.decode(layout.encode())!;
    expect(back.encode(), layout.encode());
    expect(back.rects, layout.rects);
    expect(back.sections.first.game!.path, '/a.sfc');
    final rules = back.sections.last.rules!;
    expect(rules.systems, {'/r/snes'});
    expect(rules.progress, {ProgressState.notStarted, ProgressState.started});
    expect(rules.order, HomeRowOrder.players);
    expect(rules.count, 8);
    expect(back.nextId, 8);
  });

  test('what a newer version saved is skipped, a broken layout ignored', () {
    final layout = HomeLayout.decode('''
      {"header": {"style": "hologram"}, "sections": [
        {"id": 1, "kind": "weather", "design": "big", "x": 0, "y": 0, "w": 6, "h": 6},
        {"id": 2, "kind": "unlocks", "design": "stack", "x": 0, "y": 0, "w": 12, "h": 12},
        {"id": 2, "kind": "systems", "design": "pictures"},
        {"id": 3, "kind": "ownRow", "design": "covers"},
        {"id": 4, "kind": "ownRow", "design": "hologram", "x": 12, "y": 0, "w": 12, "h": 12,
         "rules": {"progress": ["started", "levitating"], "order": "smell",
                   "genres": [3, "Puzzle"], "count": -2}},
        7
      ]}''')!;
    expect(layout.header.style, HomeHeaderStyle.plain);
    // An own row without rules shows nothing: it is skipped too.
    expect(_ids(layout), [2, 4]);
    // A design that kind can't have falls back to its own first.
    expect(layout.sections.first.design, HomeDesign.list);
    final row = layout.sections.last;
    expect(row.design, HomeDesign.covers);
    expect(row.rules!.progress, {ProgressState.started});
    expect(row.rules!.genres, {'Puzzle'});
    expect(row.rules!.order, HomeRowOrder.name);
    expect(row.rules!.count, isNull);
    expect(HomeLayout.decode('{'), isNull);
    expect(HomeLayout.decode('{"sections": 3}'), isNull);
  });

  test('a section without a good place gets a free one at the bottom', () {
    final layout = HomeLayout.decode('''
      {"sections": [
        {"id": 1, "kind": "randomPicks", "design": "covers", "x": 0, "y": 0, "w": 24, "h": 10},
        {"id": 2, "kind": "randomPicks", "design": "covers"},
        {"id": 3, "kind": "randomPicks", "design": "list", "x": 20, "y": 2, "w": 9, "h": 8},
        {"id": 4, "kind": "randomPicks", "design": "list", "x": 6, "y": 4, "w": 12, "h": 9},
        {"id": 5, "kind": "randomPicks", "design": "banner", "x": 0, "y": "top", "w": 1, "h": 1},
        {"id": 6, "kind": "randomPicks", "design": "banner", "x": 0, "y": 40, "w": 1, "h": 1}
      ]}''')!;
    expect(_ids(layout), [1, 2, 3, 4, 5, 6]);
    expectArranged(layout);
    final rects = layout.rects;
    expect(rects[1], const HomeRect(0, 0, 24, 10));
    // One in its place grows to the smallest its design may be.
    final least = homeMinSize(HomeKind.randomPicks, HomeDesign.banner);
    expect(rects[6], HomeRect(0, 40, least.w, least.h(least.w)));
    // The ones off the columns, over another one or without a place.
    for (final id in [2, 3, 4, 5]) {
      expect(rects[id]!.y, greaterThanOrEqualTo(rects[6]!.bottom),
          reason: 'section $id');
      expect(rects[id]!.x, 0);
    }
    // One that had a size keeps it.
    expect((rects[4]!.w, rects[4]!.h), (12, 9));
  });

  test('the standard Home stands on the grid with the unlocks down the right',
      () {
    const layout = HomeLayout.standard;
    expectArranged(layout);
    final unlocks =
        layout.sections.firstWhere((s) => s.kind == HomeKind.unlocks).rect;
    expect(unlocks.right, homeColumns);
    expect(unlocks.h, greaterThan(unlocks.w * 3));
    // The rows beside it end where it does.
    expect(unlocks.bottom, bottomOf(layout.rects.values));
    // A phone reads it like a page.
    expect(layout.byPlace(), same(layout));
  });

  test('a moved or resized section wins its place', () {
    final layout = HomeLayout(sections: [
      _s(1, const HomeRect(0, 0, 12, 10)),
      _s(2, const HomeRect(12, 0, 12, 10)),
      _s(3, const HomeRect(0, 10, 24, 10)),
    ]);
    final moved = layout.placing(3, const HomeRect(0, 0, 24, 10));
    expect(moved.rects[3], const HomeRect(0, 0, 24, 10));
    expect(moved.rects[1]!.y, 10);
    expect(moved.rects[2]!.y, 10);
    // The list keeps its order until the grid's is asked for.
    expect(_ids(moved), [1, 2, 3]);
    expect(_ids(moved.byPlace()), [3, 1, 2]);

    // Past the columns and under the smallest size it stops.
    final least = layout.sections.first.min;
    expect(layout.placing(2, const HomeRect(40, -5, 1, 1)).rects[2],
        HomeRect(homeColumns - least.w, 0, least.w, least.h(least.w)));
    // Nothing changed: the same object, so nothing is saved.
    expect(layout.placing(1, const HomeRect(0, 0, 12, 10)), same(layout));
    expect(layout.placing(99, const HomeRect(0, 0, 12, 10)), same(layout));
  });

  test('a design that needs more room grows the section', () {
    final layout = HomeLayout(sections: [
      _s(1, const HomeRect(0, 0, 3, 7)),
      _s(2, const HomeRect(0, 7, 24, 10)),
    ]);
    final big = layout
        .replacing(layout.sections.first.copyWith(design: HomeDesign.banner));
    final least = homeMinSize(HomeKind.randomPicks, HomeDesign.banner);
    expect(big.rects[1], HomeRect(0, 0, least.w, least.h(least.w)));
    expect(big.rects[2]!.y, least.h(least.w));
    expectArranged(big);
  });

  test('a new section goes under the rest at the size its design starts with',
      () {
    final layout = HomeLayout(sections: [
      _s(1, const HomeRect(0, 0, 12, 10)),
      _s(2, const HomeRect(12, 4, 12, 10)),
    ]);
    final added = layout.adding(const HomeSection(
        id: 3, kind: HomeKind.closestToBeat, design: HomeDesign.banner));
    final start = homeStartSize(HomeKind.closestToBeat, HomeDesign.banner);
    expect(added.rects[3], HomeRect(0, 14, start.w, start.h));
    expect(_ids(added), [1, 2, 3]);
    expectArranged(added);
  });

  test('a large picture saved earlier is one game without a title', () {
    final read = HomeLayout.decode(jsonEncode({
      'sections': [
        {'id': 1, 'kind': 'jumpBackIn', 'design': 'big', 'x': 0, 'y': 0,
          'w': 24, 'h': 26},
        {'id': 3, 'kind': 'randomPicks', 'design': 'big', 'title': 'Mine'},
        {'id': 2, 'kind': 'game', 'design': 'banner', 'x': 0, 'y': 26,
          'w': 12, 'h': 13, 'game': {'key': 'k', 'path': '/a', 'title': 'A'}},
      ],
    }))!;
    final [big, named, banner] = read.sections;
    // One the user named keeps showing its name.
    expect((named.design, named.showTitle), (HomeDesign.banner, null));
    expect((big.design, big.showTitle, big.large),
        (HomeDesign.banner, false, true));
    expect((banner.design, banner.showTitle, banner.large),
        (HomeDesign.banner, null, false));
    // What a one-game section shows is on unless it was turned off.
    expect((big.showProgress, big.showButtons, big.includeAll),
        (true, true, true));
    final off = HomeLayout.decode(HomeLayout(sections: [
      big.copyWith(
          showProgress: false,
          showButtons: false,
          includeAll: false,
          picture: () => GamePicture.media),
    ]).encode())!
        .sections
        .single;
    expect((off.showProgress, off.showButtons, off.includeAll, off.picture),
        (false, false, false, GamePicture.media));
    expect(off.copyWith(picture: () => null).picture, isNull);
  });

  group('a grid of games', () {
    HomeGame game(String n) =>
        HomeGame(key: 'path:/r/$n.sfc', path: '/r/$n.sfc', title: n);
    List<String?> titles(HomeGameGrid g) =>
        [for (final s in g.slots) s?.game.title];

    test('fills its free cells in order, from the one that was clicked', () {
      final grid = const HomeGameGrid(columns: 3, rows: 1)
          .setting(1, HomeSlot(game('Moss')))
          .filling([game('Fern'), game('Reed'), game('Ivy')], from: 2);
      // Ivy found no free cell.
      expect(titles(grid), ['Reed', 'Moss', 'Fern']);
      expect(grid.free, 0);
      expect(titles(grid.swapped(0, 2)), ['Fern', 'Moss', 'Reed']);
      expect(titles(grid.setting(2, null)), ['Reed', 'Moss']);
    });

    test('keeps the games that no longer fit, and says how many', () {
      final grid = const HomeGameGrid(columns: 2, rows: 2).filling(
          [game('Moss'), game('Fern'), game('Reed'), game('Ivy')]);
      final small = grid.sized(1, 2);
      expect((small.hidden, small.free), (2, 0));
      // Changing a shown cell leaves the hidden ones where they were.
      expect(titles(small.setting(0, null)), [null, 'Fern', 'Reed', 'Ivy']);
      expect(small.sized(2, 2).hidden, 0);
      expect(grid.sized(99, 0), isA<HomeGameGrid>()
          .having((g) => (g.columns, g.rows), 'size', (12, 1)));
    });

    test('survives saving, a rename and a file with a bad shape', () {
      final section = HomeSection(
        id: 1,
        kind: HomeKind.gameGrid,
        design: HomeDesign.grid,
        grid: HomeGameGrid(columns: 5, rows: 3, slots: [
          HomeSlot(game('Moss'), picture: GamePicture.logo),
          null,
          HomeSlot(game('Fern')),
        ]),
      );
      final layout = HomeLayout(sections: [section]).arranged();
      final read = HomeLayout.decode(layout.encode())!.sections.single;
      expect(titles(read.grid!), ['Moss', null, 'Fern']);
      expect(read.grid!.slots.first!.picture, GamePicture.logo);
      // Room for each cell.
      expect(read.min.w, 5);
      expect(read.min.h(5), greaterThan(homeMinSize(
          HomeKind.gameGrid, HomeDesign.grid).h(5)));
      expectArranged(layout);

      final moved = layout
          .renamed((key) => key == 'path:/r/Fern.sfc' ? 'path:/s/Fern.sfc' : key)
          .sections
          .single
          .grid!;
      expect(moved.slots[2]!.game.path, '/s/Fern.sfc');

      final broken = HomeLayout.decode(jsonEncode({
        'sections': [
          {'id': 1, 'kind': 'gameGrid', 'design': 'grid', 'grid': {
            'columns': 400, 'rows': 'two',
            'slots': [7, null, {'key': 'k', 'path': '/a', 'title': 'A',
              'picture': 'hologram'}],
          }},
          {'id': 2, 'kind': 'gameGrid', 'design': 'grid', 'grid': 'none'},
        ],
      }))!;
      final [clamped, bare] = broken.sections;
      expect((clamped.grid!.columns, clamped.grid!.rows), (12, 2));
      expect(titles(clamped.grid!), [null, null, 'A']);
      expect(clamped.grid!.slots.last!.picture, isNull);
      expect(bare.grid!.slots, isEmpty);
      expectArranged(broken);
    });
  });

  test('a picture and a text survive saving, bad values are put right', () {
    const sections = [
      HomeSection(
          id: 1,
          kind: HomeKind.picture,
          design: HomeDesign.image,
          image: '/p/mine.png',
          fill: false),
      HomeSection(
          id: 2,
          kind: HomeKind.text,
          design: HomeDesign.text,
          title: 'Rules of the house',
          text: HomeText(
              body: 'One game at a time.',
              size: HomeTextSize.large,
              centred: true,
              card: false)),
      HomeSection(
          id: 3,
          kind: HomeKind.randomPicks,
          design: HomeDesign.banner,
          skipFinished: false,
          rules: HomeRules(systems: {'/r/snes'})),
    ];
    final layout = const HomeLayout(sections: sections).arranged();
    final [picture, text, surprise] =
        HomeLayout.decode(layout.encode())!.sections;
    expect((picture.image, picture.fill), ('/p/mine.png', false));
    expect(
        (text.text!.body, text.text!.size, text.text!.centred, text.text!.card),
        ('One game at a time.', HomeTextSize.large, true, false));
    expect((surprise.surprise, surprise.skipFinished), (true, false));
    expect(surprise.rules!.systems, {'/r/snes'});
    expectArranged(layout);

    final [bare, long, plain] = HomeLayout.decode(jsonEncode({
      'sections': [
        {'id': 1, 'kind': 'picture', 'design': 'covers', 'image': 7,
          'fill': 'yes'},
        {'id': 2, 'kind': 'text', 'text': {'body': 'x' * 5000, 'size': 'huge',
          'centred': 'no'}},
        {'id': 3, 'kind': 'text', 'text': 12},
      ],
    }))!
        .sections;
    expect((bare.design, bare.image, bare.fill),
        (HomeDesign.image, null, true));
    expect((long.text!.body.length, long.text!.size, long.text!.centred),
        (HomeText.maxLength, HomeTextSize.medium, false));
    expect((plain.text!.body, plain.text!.card), ('', true));
    // A random row is not Surprise me, which is one game.
    expect(
        const HomeSection(
                id: 1, kind: HomeKind.randomPicks, design: HomeDesign.covers)
            .surprise,
        isFalse);
  });

  test('every design starts no smaller than it may be', () {
    for (final kind in HomeKind.values) {
      for (final design in kind.designs) {
        final start = homeStartSize(kind, design);
        expect(
            fitRect(HomeRect(0, 0, start.w, start.h),
                homeMinSize(kind, design)),
            HomeRect(0, 0, start.w, start.h),
            reason: '${kind.name} ${design.name}');
      }
    }
  });

  test('the order of a phone changes the list and never the grid', () {
    final layout = HomeLayout(sections: [
      _s(1, const HomeRect(0, 0, 12, 10)),
      _s(2, const HomeRect(12, 0, 12, 10)),
      _s(3, const HomeRect(0, 10, 24, 10)),
    ]);
    final moved = layout.moved(2, 0);
    expect(_ids(moved), [3, 1, 2]);
    expect(moved.rects, layout.rects);
    expect(layout.moved(0, -1), same(layout));
    expect(layout.moved(2, 3), same(layout));
  });

  test('a rename keeps the place and the rules', () {
    const row = HomeSection(
        id: 1,
        kind: HomeKind.ownRow,
        design: HomeDesign.covers,
        rect: HomeRect(3, 4, 12, 9),
        rules: HomeRules(genres: {'Puzzle'}),
        picture: GamePicture.logo,
        showProgress: false,
        showButtons: false,
        includeAll: false);
    final named = row.withTitle('  Brain food ');
    expect(named.title, 'Brain food');
    // A renamed or moved file leaves what was set about it alone too.
    for (final kept in [
      named,
      HomeLayout(sections: [row]).renamed((key) => key).sections.single,
    ]) {
      expect(
          (kept.picture, kept.showProgress, kept.showButtons, kept.includeAll),
          (GamePicture.logo, false, false, false));
    }
    expect(named.rect, row.rect);
    expect(named.rules!.genres, {'Puzzle'});
    expect(named.withTitle(' ').title, isNull);
  });

  test(
      'a pinned game and a system rule follow their folder, '
      'and a reset forgets the layout', () async {
    SharedPreferences.setMockInitialValues({});
    final store = HomeLayoutStore.instance;
    await store.save(const HomeLayout(sections: [
      HomeSection(
        id: 1,
        kind: HomeKind.game,
        design: HomeDesign.banner,
        rect: HomeRect(0, 0, 12, 13),
        game: HomeGame(key: 'ra:9', path: '/old/snes/a.sfc', title: 'Moss'),
      ),
      HomeSection(
        id: 2,
        kind: HomeKind.ownRow,
        design: HomeDesign.covers,
        rect: HomeRect(0, 13, 24, 12),
        rules: HomeRules(systems: {'/old/snes', '/elsewhere/gb'}),
      ),
    ]));
    await store.renameAll((key) => key.replaceFirst('/old/', '/new/'));
    await store.init(); // read back from disk
    final [pinned, row] = store.value!.sections;
    expect(pinned.game!.path, '/new/snes/a.sfc');
    expect(pinned.game!.key, 'ra:9');
    expect(row.rules!.systems, {'/new/snes', '/elsewhere/gb'});
    expect(store.value!.rects, {
      1: const HomeRect(0, 0, 12, 13),
      2: const HomeRect(0, 13, 24, 12),
    });
    await store.save(null);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PrefKeys.homeLayout), isNull);
  });
}
