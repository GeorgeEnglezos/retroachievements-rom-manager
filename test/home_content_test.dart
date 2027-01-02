import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/services/game_art.dart';
import 'package:rarm/services/home_content.dart';
import 'package:rarm/services/home_dashboard.dart';
import 'package:rarm/services/home_grid.dart';
import 'package:rarm/services/home_layout.dart';
import 'package:rarm/services/launch_history.dart';
import 'package:rarm/services/member_key.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/services/rom_filter.dart' show ProgressState;

import 'home_layout_test.dart' show expectArranged;

RomResult rom(
  String name, {
  int? id,
  int total = 0,
  int earned = 0,
  String system = 'snes',
  String? genre,
  int? players,
}) =>
    RomResult(
        filePath: '/r/$system/$name.sfc', fileName: p.basename('$name.sfc'))
      ..gameId = id
      ..gameTitle = id == null ? null : name
      ..status = id == null ? RomStatus.notFetched : RomStatus.supported
      ..achievementCount = total
      ..earnedAchievements = earned
      ..genre = genre
      ..numPlayersCasual = players
      ..lastPlayed = earned > 0 ? DateTime(2026, 1, earned) : null;

String _key(RomResult r) =>
    memberKeyFor(gameId: r.gameId, version: r.version, filePath: r.filePath);

/// A library of [games], each system the folder its files are in. [liked] are
/// the favorites; [lists] are more playlists, by name.
HomeContent content(
  List<RomResult> games, {
  List<RomResult> liked = const [],
  Map<String, List<RomResult>> lists = const {},
  DateTime? day,
  Launches launches = const Launches(),
}) {
  final folders = {for (final r in games) p.dirname(r.filePath)};
  return HomeContent.build(
    dashboard:
        buildHomeDashboard(games.where((r) => r.gameId != null).toList()),
    games: games,
    systems: [
      for (final folder in folders)
        (
          paths: [folder],
          name: p.basename(folder).toUpperCase(),
          consoleId: null,
          games: games.where((r) => p.dirname(r.filePath) == folder).length,
        ),
    ],
    playlists: [
      Playlist(
        id: favoritesId,
        name: 'Favorites',
        builtin: true,
        members: {for (final r in liked) _key(r)},
      ),
      for (final e in lists.entries)
        Playlist(
          id: e.key,
          name: e.key,
          builtin: false,
          members: {for (final r in e.value) _key(r)},
        ),
    ],
    day: day ?? DateTime(2026, 5, 5),
    launches: launches,
  );
}

/// [starts] as the app wrote them down, the newest first.
Launches launched(List<(RomResult, DateTime)> starts) => Launches(
      counts: {
        for (final (r, _) in starts)
          r.filePath: starts.where((s) => s.$1 == r).length,
      },
      last: {for (final (r, at) in starts.reversed) r.filePath: at},
      starts: [for (final (r, at) in starts) (path: r.filePath, at: at)],
    );

HomeLayout preset(HomePreset p, HomeContent c, {Set<String> pictured = const {}}) =>
    presetLayout(p, c,
    hasPicture: (r, _) => pictured.contains(r.gameTitle),
    hasWideArt: (_) => false, titleOf: (r) => r.gameTitle ?? r.fileName);

HomeSection row(HomeRules rules) => HomeSection(
    id: 1, kind: HomeKind.ownRow, design: HomeDesign.covers, rules: rules);

List<String> names(Iterable<RomResult> games) =>
    [for (final r in games) p.basenameWithoutExtension(r.fileName)];

void main() {
  group('games started from the app', () {
    final earned = rom('Moss', id: 1, total: 20, earned: 9);
    final done = rom('Fern', id: 2, total: 20, earned: 20);
    final unplayed = rom('Reed', id: 3, total: 20);
    final bare = rom('Ivy');
    final other = rom('Kelp', system: 'gb');
    final all = [earned, done, unplayed, bare, other];
    final c = content(all,
        launches: launched([
          (bare, DateTime(2026, 3, 9)),
          (done, DateTime(2026, 3, 8)),
          (unplayed, DateTime(2026, 3, 7)),
          (bare, DateTime(2026, 3, 6)),
          (earned, DateTime(2025, 12, 1)),
        ]));
    HomeSection of(HomeKind kind, {bool includeAll = true}) => HomeSection(
        id: 1,
        kind: kind,
        design: HomeDesign.covers,
        includeAll: includeAll);

    test('Jump back in takes them in, and leaves them out when told to', () {
      // The mastered one stays out; the rest by what was played last.
      expect(names(c.gamesOf(of(HomeKind.jumpBackIn))),
          ['Ivy', 'Reed', 'Moss']);
      expect(names(c.gamesOf(of(HomeKind.jumpBackIn, includeAll: false))),
          ['Moss']);
      // The later of the last achievement and the last start.
      expect(c.lastPlayedOf(earned), DateTime(2026, 1, 9));
      expect(c.lastPlayedOf(bare), DateTime(2026, 3, 9));
      expect(c.lastPlayedOf(other), isNull);
    });

    test('without an account one started game is enough', () {
      final none = content([bare, other]);
      expect(none.isEmpty(of(HomeKind.jumpBackIn), const HomeLayout(sections: [])), isTrue);
      final one = content([bare, other],
          launches: launched([(other, DateTime(2026, 3, 9))]));
      expect(names(one.gamesOf(of(HomeKind.jumpBackIn))), ['Kelp']);
      final playing = preset(HomePreset.nowPlaying, one);
      expect(playing.sections.first.kind, HomeKind.jumpBackIn);
      expect(names(one.gamesOf(playing.sections.first)), ['Kelp']);
    });

    test('Most played counts the starts, the latest first among equals', () {
      expect(names(c.gamesOf(of(HomeKind.mostPlayed))),
          ['Ivy', 'Fern', 'Reed', 'Moss']);
      expect((c.startsOf(bare), c.startsOf(other)), (2, 0));
      expect(
          names(c.matching(const HomeRules(order: HomeRowOrder.mostPlayed))),
          ['Ivy', 'Fern', 'Reed', 'Moss', 'Kelp']);
      expect(
          names(c.matching(const HomeRules(order: HomeRowOrder.lastPlayed))),
          ['Ivy', 'Fern', 'Reed', 'Moss', 'Kelp']);
    });

    test('Recent sessions lists every start of a game still here', () {
      expect([for (final s in c.sessions) s.rom.fileName],
          ['Ivy.sfc', 'Fern.sfc', 'Reed.sfc', 'Ivy.sfc', 'Moss.sfc']);
      final gone = content([earned],
          launches: launched([
            (bare, DateTime(2026, 3, 9)),
            (earned, DateTime(2026, 3, 8)),
          ]));
      expect(gone.sessions.single.rom, earned);
      final none = content(all);
      expect(none.isEmpty(of(HomeKind.sessions), const HomeLayout(sections: [])), isTrue);
      expect(none.isEmpty(of(HomeKind.mostPlayed), const HomeLayout(sections: [])), isTrue);
      expect(c.isEmpty(of(HomeKind.sessions), const HomeLayout(sections: [])), isFalse);
    });

    test('random picks and own rows can leave out games without a set', () {
      expect(c.mixed, isTrue);
      expect(names(c.gamesOf(of(HomeKind.randomPicks, includeAll: false))),
          unorderedEquals(['Moss', 'Fern', 'Reed']));
      expect(names(c.gamesOf(of(HomeKind.randomPicks))), hasLength(5));
      expect(names(c.matching(const HomeRules(), all: false)),
          ['Fern', 'Moss', 'Reed']);
      expect(content([bare, other]).mixed, isFalse);
    });
  });

  test('a library with no RetroAchievements match fills every section', () {
    final games = [
      rom('Moss'),
      rom('Fern'),
      rom('Kelp', system: 'nomatch'),
    ];
    final c = content(games, liked: [games[2]]);
    expect(c.dashboard.hasContent, isFalse);
    // The chooser of a pinned game, a header picture and a grid.
    expect(names(c.choices), ['Fern', 'Kelp', 'Moss']);
    final kelp = HomeGame.of(games[2], 'Kelp');
    expect(c.gameOf(kelp), games[2]);
    HomeSection s(HomeKind kind, HomeDesign design,
            {String? playlist, HomeRules? rules, HomeGameGrid? grid}) =>
        HomeSection(
            id: 1,
            kind: kind,
            design: design,
            game: kelp,
            playlistId: playlist,
            rules: rules,
            grid: grid);
    final sections = [
      s(HomeKind.game, HomeDesign.banner),
      s(HomeKind.playlist, HomeDesign.covers, playlist: favoritesId),
      s(HomeKind.randomPicks, HomeDesign.covers),
      s(HomeKind.randomPicks, HomeDesign.banner),
      s(HomeKind.ownRow, HomeDesign.covers,
          rules: HomeRules(systems: {'/r/nomatch'})),
      s(HomeKind.gameGrid, HomeDesign.grid,
          grid: const HomeGameGrid().filling([kelp])),
    ];
    for (final section in sections) {
      expect(names(c.gamesOf(section)), contains('Kelp'),
          reason: section.kind.name);
      expect(c.isEmpty(section, const HomeLayout(sections: [])), isFalse);
    }
    // A grid keeps the cell of a game whose file is gone, as a blank.
    final gone = s(HomeKind.gameGrid, HomeDesign.grid,
        grid: const HomeGameGrid().filling([
          const HomeGame(key: 'path:/x', path: '/x', title: 'Gone'),
          kelp,
        ]));
    expect([for (final cell in c.cellsOf(gone).take(3)) cell.rom],
        [null, games[2], null]);
    expect(c.cellsOf(gone).first.slot!.game.title, 'Gone');
  });

  test('Recently added shows the newest first, games without a day last', () {
    final games = [
      rom('Moss')..added = DateTime(2026, 3, 1),
      rom('Fern')..added = DateTime(2026, 3, 9),
      rom('Reed'),
      rom('Ivy', system: 'gb')..added = DateTime(2026, 3, 5),
    ];
    final c = content(games);
    const row = HomeSection(
        id: 1, kind: HomeKind.recentlyAdded, design: HomeDesign.namedCovers);
    expect(names(c.gamesOf(row)), ['Fern', 'Ivy', 'Moss']);
    expect(names(c.matching(const HomeRules(order: HomeRowOrder.added))),
        ['Fern', 'Ivy', 'Moss', 'Reed']);
    // Before any scan stored a day there is nothing to show.
    expect(content([rom('Reed')]).isEmpty(row, const HomeLayout(sections: [])),
        isTrue);
  });

  test('Surprise me picks from its systems and leaves out finished games', () {
    final games = [
      rom('Moss', id: 1, total: 20, earned: 20),
      rom('Fern', id: 2, total: 20, earned: 3),
      rom('Reed'),
      rom('Ivy', system: 'gb'),
    ];
    final c = content(games);
    HomeSection s(
            {bool skipFinished = true,
            bool includeAll = true,
            Set<String> systems = const {}}) =>
        HomeSection(
            id: 1,
            kind: HomeKind.randomPicks,
            design: HomeDesign.banner,
            skipFinished: skipFinished,
            includeAll: includeAll,
            rules: HomeRules(systems: systems));
    expect(names(c.surpriseOf(s())), unorderedEquals(['Fern', 'Reed', 'Ivy']));
    expect(names(c.surpriseOf(s(skipFinished: false))), hasLength(4));
    expect(names(c.surpriseOf(s(includeAll: false))), ['Fern']);
    expect(names(c.surpriseOf(s(systems: {'/r/gb'}))), ['Ivy']);
    // Today's game leads, the same all day, and it works with no account.
    expect(c.gamesOf(s()).first, c.surpriseOf(s()).first);
    expect(names(content([rom('Reed')]).gamesOf(s())), ['Reed']);
    // A picture and a text count as filled once they have something.
    const empty = HomeLayout(sections: []);
    const picture = HomeSection(
        id: 2, kind: HomeKind.picture, design: HomeDesign.image);
    const text =
        HomeSection(id: 3, kind: HomeKind.text, design: HomeDesign.text);
    expect((c.isEmpty(picture, empty), c.isEmpty(text, empty)), (true, true));
    expect(c.isEmpty(picture.copyWith(image: '/p/a.png'), empty), isFalse);
    expect(c.isEmpty(text.copyWith(text: const HomeText(body: 'Hi')), empty),
        isFalse);
    expect(c.isEmpty(text.withTitle('Only a heading'), empty), isFalse);
  });

  test('one game stays one game, a row never becomes one', () {
    final c = content([rom('Moss', id: 1, total: 20, earned: 9), rom('Ivy')]);
    HomeSection s(HomeKind kind, HomeDesign design) =>
        HomeSection(id: 1, kind: kind, design: design);
    expect(c.designsFor(s(HomeKind.closestToBeat, HomeDesign.banner)), isEmpty);
    expect(c.designsFor(s(HomeKind.game, HomeDesign.banner)), isEmpty);
    expect(c.designsFor(s(HomeKind.gameGrid, HomeDesign.grid)), isEmpty);
    expect(c.designsFor(s(HomeKind.closestToBeat, HomeDesign.covers)),
        HomeDesign.rows);
    expect(c.designsFor(s(HomeKind.unlocks, HomeDesign.list)),
        [HomeDesign.list, HomeDesign.badges]);
    // Progress only where a game can have some.
    final bare = content([rom('Ivy')]);
    expect(bare.designsFor(s(HomeKind.randomPicks, HomeDesign.covers)),
        isNot(contains(HomeDesign.icons)));
  });

  test('without an account My shelf still has games in it', () {
    final c = content([rom('Moss'), rom('Fern')]);
    final shelf = preset(HomePreset.shelf, c);
    expect(shelf.sections.map((s) => s.kind), [
      HomeKind.systems,
      HomeKind.game,
      HomeKind.randomPicks,
    ]);
    expect(preset(HomePreset.nowPlaying, c).sections, isNotEmpty);
    // Nothing in it could be filled.
    expect(preset(HomePreset.trophies, c).sections, isEmpty);
  });

  test('a playlist shows its games, its chosen one is pinned', () {
    final moss = rom('Moss'), fern = rom('Fern');
    final c = content([moss, fern], liked: [fern]);
    final shelf = preset(HomePreset.shelf, c);
    final list =
        shelf.sections.firstWhere((s) => s.kind == HomeKind.playlist);
    expect(c.gamesOf(list), [fern]);
    expect(
        shelf.sections.firstWhere((s) => s.kind == HomeKind.game).game!.path,
        fern.filePath);
  });

  test('the game shown large is not repeated in the row under it', () {
    final c = content([
      rom('Moss', id: 1, total: 20, earned: 9),
      rom('Fern', id: 2, total: 20, earned: 4),
    ]);
    final playing = preset(HomePreset.nowPlaying, c);
    final [big, row] = playing.sections;
    expect(c.gamesOf(big, playing).first.gameTitle, 'Moss');
    expect(c.gamesOf(row, playing).map((r) => r.gameTitle), ['Fern']);
  });

  test('a pinned game is found by its path, then by the game itself', () {
    final c = content([rom('Moss', id: 7, total: 5)]);
    final key = memberKeyFor(gameId: 7, filePath: '');
    expect(
        c.gameOf(HomeGame(key: key, path: '/gone/Moss.zip', title: 'Moss')),
        isNotNull);
    expect(
        c.gameOf(const HomeGame(key: 'x', path: '/gone/a', title: 'Moss')),
        isNull);
  });

  test('the random picks stay the same all day', () {
    final games = [for (var i = 0; i < 40; i++) rom('G$i')];
    expect(content(games).randomPicks, content(games).randomPicks);
  });

  group('the ready-made Homes on the grid', () {
    final started = [
      for (var i = 1; i <= 6; i++)
        rom('Played $i', id: i, total: 20, earned: i, players: i * 10),
    ];
    final fresh = [
      for (var i = 7; i <= 12; i++)
        rom('Fresh $i', id: i, total: 20, players: i * 10),
    ];
    final full = content([...started, ...fresh, rom('Loose')],
        liked: [started[0], fresh[0]], lists: {'Trip': [fresh[1]]});
    final bare = content([rom('Moss'), rom('Fern')]);

    /// The sections of [layout] line by line, each line from the left.
    List<List<HomeSection>> lines(HomeLayout layout) {
      final byY = <int, List<HomeSection>>{};
      for (final s in layout.byPlace().sections) {
        (byY[s.rect.y] ??= []).add(s);
      }
      return byY.values.toList();
    }

    test('none has a hole, an overlap or a section off the columns', () {
      for (final c in [full, bare]) {
        for (final p in HomePreset.values) {
          final layout = preset(p, c);
          expectArranged(layout);
          var y = 0;
          for (final line in lines(layout)) {
            final reason = '${p.name}: ${line.map((s) => s.kind.name)}';
            // Each line starts where the one above ends and fills the width,
            // also where a section with nothing to show was left out.
            expect(line.first.rect.y, y, reason: reason);
            expect(line.fold(0, (w, s) => w + s.rect.w), homeColumns,
                reason: reason);
            expect({for (final s in line) s.rect.h}, hasLength(1),
                reason: reason);
            y = line.first.rect.bottom;
          }
        }
      }
    });

    test('My shelf: systems, then the pinned game beside the favorites', () {
      final shape = [
        for (final line in lines(preset(HomePreset.shelf, full)))
          [for (final s in line) (s.kind, s.design, s.rect.w)],
      ];
      expect(shape, [
        [(HomeKind.systems, HomeDesign.pictures, 24)],
        [
          (HomeKind.game, HomeDesign.banner, 12),
          (HomeKind.playlist, HomeDesign.stack, 12),
        ],
        [(HomeKind.playlist, HomeDesign.covers, 24)],
        [(HomeKind.randomPicks, HomeDesign.covers, 24)],
      ]);
    });

    test('Now playing: one large game over the row of the others', () {
      final [big, row] = preset(HomePreset.nowPlaying, full).sections;
      expect((big.design, big.large, big.rect.w),
          (HomeDesign.banner, true, homeColumns));
      expect(big.showTitle, isFalse);
      expect((row.design, row.rect.w), (HomeDesign.namedCovers, homeColumns));
      expect(big.rect.h, greaterThan(row.rect.h));
      expect(row.rect.y, big.rect.bottom);
    });

    test('the icon wall takes from every system, and only what has one',
        () {
      final games = [
        for (final system in ['gb', 'snes'])
          for (var i = 1; i <= 9; i++)
            rom('$system $i',
                id: system.hashCode + i,
                system: system,
                total: 5,
                players: system == 'gb' ? 100 - i : 50 - i),
      ];
      final c = content(games);
      HomeSection wallOf(Set<String> pictured) =>
          preset(HomePreset.icons, c, pictured: pictured).sections.first;

      final all = wallOf({for (final r in games) r.gameTitle!});
      expect(all.picture, GamePicture.icon);
      // Two full lines of nine: no cell of the last line is left empty.
      expect((all.grid!.rows, all.grid!.free), (2, 0));
      expect(c.gamesOf(all).take(4).map((r) => r.gameTitle),
          ['gb 1', 'snes 1', 'gb 2', 'snes 2']);

      final some = wallOf({for (var i = 1; i <= 9; i++) 'snes $i'});
      expect(c.gamesOf(some).map((r) => r.gameTitle),
          everyElement(startsWith('snes')));

      // Too few to fill a line: covers of all the games.
      final few = wallOf({'gb 1'});
      expect(few.picture, isNull);
      expect(c.gamesOf(few), hasLength(18));
    });

    test('One console keeps to the first system', () {
      final c = content([
        for (var i = 1; i <= 5; i++) rom('Gb $i', id: i, system: 'gb'),
        rom('Other', id: 9),
      ]);
      for (final s in preset(HomePreset.oneConsole, c).sections) {
        expect(c.gamesOf(s).every((r) => r.filePath.startsWith('/r/gb')),
            isTrue);
      }
    });

    test('Trophy hunter: numbers, two games, then the list beside the badges',
        () {
      final shape = [
        for (final line in lines(preset(HomePreset.trophies, full)))
          [for (final s in line) (s.kind, s.design, s.rect.w)],
      ];
      expect(shape, [
        [(HomeKind.numbers, HomeDesign.tiles, 24)],
        [
          (HomeKind.closestToBeat, HomeDesign.banner, 12),
          (HomeKind.closestToMastery, HomeDesign.banner, 12),
        ],
        [
          (HomeKind.closestToMastery, HomeDesign.list, 12),
          (HomeKind.unlocks, HomeDesign.badges, 12),
        ],
      ]);
    });
  });

  group('an own row', () {
    final anvil = rom('Anvil',
        system: 'ps2', id: 1, total: 10, players: 50, genre: 'Action');
    final birch = rom('Birch',
        system: 'ps2',
        id: 2,
        total: 10,
        earned: 4,
        players: 900,
        genre: 'RPG, Puzzle');
    // Never looked up: no progress, genre or players.
    final cedar = rom('Cedar (Japan)', system: 'ps2');
    final dapple = rom('Dapple',
        system: 'snes', id: 4, total: 10, players: 300, genre: 'Action');
    final elm = rom('Elm',
        system: 'snes',
        id: 5,
        total: 8,
        earned: 8,
        players: 10,
        genre: 'Puzzle');
    final all = [dapple, cedar, elm, anvil, birch];
    final c = content(all, liked: [dapple], lists: {'Trip': [elm], 'Empty': []});

    List<String> found(HomeRules rules) => names(c.matching(rules));

    test('values in one rule mean any of them', () {
      expect(found(const HomeRules(systems: {'/r/ps2'})),
          ['Anvil', 'Birch', 'Cedar (Japan)']);
      expect(found(const HomeRules(systems: {'/r/ps2', '/r/snes'})),
          hasLength(5));
      expect(found(const HomeRules(genres: {'Action', 'RPG'})),
          ['Anvil', 'Birch', 'Dapple']);
      expect(found(const HomeRules(playlists: {favoritesId, 'Trip'})),
          ['Dapple', 'Elm']);
      expect(c.tags, contains('Japan'));
      expect(found(const HomeRules(tags: {'Japan'})), ['Cedar (Japan)']);
    });

    test('different rules must all match', () {
      expect(
          found(const HomeRules(
              systems: {'/r/ps2'}, progress: {ProgressState.notStarted})),
          // The one never looked up has no progress to judge.
          ['Anvil']);
      expect(
          found(const HomeRules(
            systems: {'/r/ps2'},
            progress: {ProgressState.notStarted, ProgressState.started},
            genres: {'Puzzle'},
          )),
          ['Birch']);
      expect(
          found(const HomeRules(
              systems: {'/r/snes'}, playlists: {favoritesId}, tags: {'Japan'})),
          isEmpty);
    });

    test('no rule at all is the whole library, by name', () {
      expect(found(const HomeRules()),
          ['Anvil', 'Birch', 'Cedar (Japan)', 'Dapple', 'Elm']);
    });

    test('its order', () {
      List<String> by(HomeRowOrder order) => found(HomeRules(order: order));
      expect(by(HomeRowOrder.players),
          ['Birch', 'Dapple', 'Anvil', 'Elm', 'Cedar (Japan)']);
      expect(by(HomeRowOrder.lastPlayed).take(2), ['Elm', 'Birch']);
      // What is mastered is done, not close to it.
      expect(by(HomeRowOrder.progress).first, 'Birch');
      expect(by(HomeRowOrder.progress).last, 'Elm');
      expect(by(HomeRowOrder.achievements).take(3).toSet(),
          {'Anvil', 'Birch', 'Dapple'});
    });

    test('the random order is the same all day and another one tomorrow', () {
      final games = [for (var i = 0; i < 40; i++) rom('G$i')];
      const rules = HomeRules(order: HomeRowOrder.random);
      List<String> on(int day) =>
          names(content(games, day: DateTime(2026, 5, day)).matching(rules));
      expect(on(5), on(5));
      expect(on(5), isNot(on(6)));
      expect(on(5).toSet(), on(6).toSet());
      expect(on(5), hasLength(40));
    });

    test('as many as fit, or no more than the number set', () {
      expect(c.gamesOf(row(const HomeRules())), hasLength(5));
      expect(names(c.gamesOf(row(const HomeRules(count: 2)))),
          ['Anvil', 'Birch']);
      // The count on its window is of all that match.
      expect(c.matching(const HomeRules(count: 2)), hasLength(5));
    });

    test('the discs of a game and its copies count as one game', () {
      final discs = content([
        rom('Lantern Road (Disc 1)', system: 'psx'),
        rom('Lantern Road (Disc 2)', system: 'psx'),
        rom('Twin (Europe)', system: 'psx', id: 9, total: 5),
        rom('Twin (USA)', system: 'psx', id: 9, total: 5),
      ]);
      expect(names(discs.matching(const HomeRules())),
          ['Lantern Road (Disc 1)', 'Twin (Europe)']);
    });

    test('a system is still found after its library folder moved', () {
      const rules = HomeRules(systems: {'/old/drive/roms/PS2'});
      expect([for (final s in c.systemsOf(rules)) s.name], ['PS2']);
      expect(found(rules), ['Anvil', 'Birch', 'Cedar (Japan)']);
      // A system that is not here at all matches nothing.
      expect(found(const HomeRules(systems: {'/r/gba'})), isEmpty);
    });

    test('only what some game has is there to choose from', () {
      expect(c.progressStates, [
        ProgressState.notStarted,
        ProgressState.started,
        ProgressState.mastered,
      ]);
      expect(c.genres, ['Action', 'Puzzle', 'RPG']);
      expect([for (final pl in c.filledPlaylists) pl.id], [favoritesId, 'Trip']);
      // Without an account: systems, tags and playlists still work.
      final plain = content([rom('Moss (Japan)'), rom('Fern')],
          liked: [rom('Fern')]);
      expect(plain.progressStates, isEmpty);
      expect(plain.genres, isEmpty);
      expect(plain.tags, contains('Japan'));
      expect(plain.filledPlaylists, hasLength(1));
      expect(names(plain.matching(const HomeRules(tags: {'Japan'}))),
          ['Moss (Japan)']);
    });

    test('with no match it has nothing to show', () {
      expect(c.isEmpty(row(const HomeRules(genres: {'Chess'}))), isTrue);
      expect(c.isEmpty(row(const HomeRules(genres: {'Puzzle'}))), isFalse);
    });
  });
}
