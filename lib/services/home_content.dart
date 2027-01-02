import 'dart:convert';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../models/folder_sort.dart';
import '../models/home_index.dart';
import '../models/rom_result.dart';
import 'disc_grouping.dart';
import 'display_name.dart';
import 'favorite_systems.dart';
import 'folder_grouping.dart';
import 'game_art.dart' show GamePicture;
import 'home_dashboard.dart';
import 'home_grid.dart';
import 'home_layout.dart';
import 'ignored_candidates.dart';
import 'launch_history.dart';
import 'library.dart';
import 'member_key.dart';
import 'play_view.dart';
import 'playlist_store.dart';
import 'rom_filter.dart';
import 'title_parts.dart';
import '../strings.dart';

/// A system as Home shows it: one folder, or every folder of its console when
/// those are combined.
typedef HomeSystem = ({
  List<String> paths,
  String name,
  int? consoleId,
  int games,
});

String _keyOf(RomResult r) =>
    memberKeyFor(gameId: r.gameId, version: r.version, filePath: r.filePath);

bool _hasSet(RomResult r) => (r.achievementCount ?? 0) > 0;
bool _mastered(RomResult r) =>
    _hasSet(r) && (r.earnedAchievements ?? 0) >= r.achievementCount!;

/// Everything a Home can show, whatever its layout.
class HomeContent {
  final HomeDashboard dashboard;
  final List<HomeSystem> systems;
  final List<Playlist> playlists;
  final List<RomResult> randomPicks;
  final Map<String, List<RomResult>> _byPlaylist;
  final Map<String, RomResult> _byPath;
  final Map<String, RomResult> _byKey;

  /// Where each file stands in today's random order.
  final Map<String, int> _rank;

  /// When each game was last started from this app and how often, by its
  /// key.
  final Map<String, DateTime> _started;
  final Map<String, int> _starts;

  /// The latest starts from this app of games still in the library, the
  /// newest first.
  final List<({RomResult rom, DateTime at})> sessions;

  /// The games each own row's rules found, so that drawing one doesn't walk
  /// the library again.
  final _rows = <String, List<RomResult>>{};

  HomeContent._(this.dashboard, this.systems, this.playlists,
      this.randomPicks, this._byPlaylist, this._byPath, this._byKey, this._rank,
      this._started, this._starts, this.sessions);

  /// Pure: [games] is every file of the library, [day] seeds the random order
  /// so it stays put until tomorrow, [launches] is what was started from this
  /// app.
  factory HomeContent.build({
    required HomeDashboard dashboard,
    required List<RomResult> games,
    required List<HomeSystem> systems,
    required List<Playlist> playlists,
    required DateTime day,
    Launches launches = const Launches(),
  }) {
    // Starting any file of a game started that game: its discs, and every
    // copy of it.
    final started = <String, DateTime>{};
    final starts = <String, int>{};
    if (!launches.isEmpty) {
      for (final r in games) {
        final n = launches.counts[r.filePath];
        if (n == null) continue;
        final key = _keyOf(r), at = launches.last[r.filePath]!;
        starts[key] = (starts[key] ?? 0) + n;
        if (started[key]?.isAfter(at) != true) started[key] = at;
      }
      for (final g in groupDiscs(games)) {
        final keys = {for (final r in g.discs) _keyOf(r)};
        if (keys.length < 2 || !keys.any(starts.containsKey)) continue;
        final n = keys.fold(0, (n, k) => n + (starts[k] ?? 0));
        final at = [for (final k in keys) ?started[k]]
            .reduce((a, b) => a.isAfter(b) ? a : b);
        for (final k in keys) {
          starts[k] = n;
          started[k] = at;
        }
      }
    }
    final files = {for (final r in games) r.filePath: r};
    final byKey = <String, List<RomResult>>{};
    for (final r in games) {
      (byKey[_keyOf(r)] ??= []).add(r);
    }
    final shuffled = [...games]
      ..shuffle(Random(day.year * 10000 + day.month * 100 + day.day));
    return HomeContent._(
      dashboard,
      systems,
      playlists,
      _titles(shuffled).take(30).toList(),
      {
        for (final pl in playlists)
          pl.id: [
            for (final g in groupDiscs([
              for (final key in pl.members) ...?byKey[key],
            ]))
              g.representative,
          ],
      },
      {for (final r in games) r.filePath: r},
      {for (final e in byKey.entries) e.key: e.value.first},
      {for (final (i, r) in shuffled.indexed) r.filePath: i},
      started,
      starts,
      [
        for (final s in launches.starts)
          if (files[s.path] case final rom?) (rom: rom, at: s.at),
      ],
    );
  }

  /// One entry per game of [files], in their order: discs and add-ons of a
  /// game count once, and so do several copies of it.
  static List<RomResult> _titles(List<RomResult> files) {
    final seen = <String>{};
    return [
      for (final g in groupDiscs(files))
        if (titlePart(g.representative.filePath) == TitlePart.base &&
            seen.add(_keyOf(g.representative)))
          g.representative,
    ];
  }

  // -- What was played last

  /// When [rom] was last played as far as this app knows: its last
  /// achievement or its last start from here, whichever is later.
  DateTime? lastPlayedOf(RomResult rom) {
    final earned = rom.lastPlayed, started = _started[_keyOf(rom)];
    if (earned == null || started == null) return earned ?? started;
    return started.isAfter(earned) ? started : earned;
  }

  /// The games to jump back into, the last played first: those with
  /// achievements left to earn, and those started from this app that have no
  /// achievements or none earned yet.
  late final List<RomResult> jumpBackIn = () {
    if (_started.isEmpty) return dashboard.continuePlaying;
    final seen = {for (final r in dashboard.continuePlaying) _keyOf(r)};
    final all = [
      ...dashboard.continuePlaying,
      for (final r in _titles(_byPath.values.toList()))
        if (_started[_keyOf(r)] != null && !_mastered(r) && seen.add(_keyOf(r)))
          r,
    ]..sort((a, b) =>
        (lastPlayedOf(b) ?? _epoch).compareTo(lastPlayedOf(a) ?? _epoch));
    return all.take(30).toList();
  }();

  /// How often [rom] was started from this app.
  int startsOf(RomResult rom) => _starts[_keyOf(rom)] ?? 0;

  /// The games started from this app, the most often first, then the latest.
  late final List<RomResult> mostPlayed = [
    for (final r in _titles(_byPath.values.toList()))
      if (startsOf(r) > 0) r,
  ]..sort((a, b) {
      final byCount = startsOf(b).compareTo(startsOf(a));
      return byCount != 0
          ? byCount
          : _started[_keyOf(b)]!.compareTo(_started[_keyOf(a)]!);
    });

  /// The games with a day they were added, the newest first.
  late final List<RomResult> recentlyAdded = (_titles(_keeping(
          [
            for (final r in _byPath.values)
              if (r.added != null) r,
          ],
          (a, b) => b.added!.compareTo(a.added!))))
      .take(30)
      .toList();

  /// The games Surprise me [s] picks from, in today's random order: of its
  /// systems, and without the mastered ones where it leaves those out.
  List<RomResult> surpriseOf(HomeSection s) => [
        for (final r in matching(
            (s.rules ?? const HomeRules())
                .copyWith(order: HomeRowOrder.random, count: () => null),
            all: s.includeAll))
          if (!s.skipFinished || !_mastered(r)) r,
      ];

  /// Whether the library has games with achievements and games without, so
  /// that leaving the second kind out changes something.
  late final bool mixed =
      _byPath.values.any(_hasSet) && !_byPath.values.every(_hasSet);

  late final List<RomResult> _randomWithSets = _titles(
          (_byPath.values.where(_hasSet).toList()
            ..sort((a, b) =>
                _rank[a.filePath]!.compareTo(_rank[b.filePath]!))))
      .take(30)
      .toList();

  /// The designs [s] can be changed to. Empty where there is no choice: one
  /// game stays one game, and a row never becomes one.
  List<HomeDesign> designsFor(HomeSection s) {
    if (s.single) return const [];
    if (!s.kind.designs.contains(HomeDesign.covers)) {
      return s.kind.designs.length > 1 ? s.kind.designs : const [];
    }
    return [
      for (final d in HomeDesign.rows)
        // Progress only where a game can have some.
        if (s.kind.designs.contains(d) &&
            (d != HomeDesign.icons ||
                d == s.design ||
                _byPath.values.any(_hasSet)))
          d,
    ];
  }

  /// What each cell of the grid [s] holds, and its game where that is in the
  /// library.
  List<({HomeSlot? slot, RomResult? rom})> cellsOf(HomeSection s) => [
        for (final slot in s.grid?.cells ?? const <HomeSlot?>[])
          (slot: slot, rom: gameOf(slot?.game)),
      ];

  // -- What an own row can be made of: only what some game here has.

  late final List<ProgressState> progressStates = [
    for (final state in ProgressState.values)
      if (_byPath.values.any((r) => progressStateOf(r) == state)) state,
  ];
  late final List<String> genres = availableGenres(_byPath.values.toList());
  late final List<String> tags = availableTags(_byPath.values.toList());
  late final List<Playlist> filledPlaylists = [
    for (final pl in playlists)
      if (_byPlaylist[pl.id]?.isNotEmpty ?? false) pl,
  ];
  late final Map<String, Set<String>> _membership =
      playlistMembership(playlists);

  /// The systems [rules] names that are in the library now.
  List<HomeSystem> systemsOf(HomeRules rules) {
    final names = {for (final s in rules.systems) FavoriteSystems.nameOf(s)};
    return [
      for (final s in systems)
        if (s.paths.any((path) =>
            rules.systems.contains(path) ||
            names.contains(FavoriteSystems.nameOf(path))))
          s,
    ];
  }

  /// Every game [rules] lets through, in its order. Not [all] leaves out the
  /// games without achievements.
  List<RomResult> matching(HomeRules rules, {bool all = true}) =>
      _rows['$all ${jsonEncode(rules.toJson())}'] ??= _match(rules, all);

  List<RomResult> _match(HomeRules rules, bool all) {
    final folders = [for (final s in systemsOf(rules)) ...s.paths];
    final filter = RomFilter(
        genres: rules.genres, progressStates: rules.progress, tags: rules.tags);
    final found = [
      for (final r in _byPath.values)
        if ((all || _hasSet(r)) &&
            (rules.systems.isEmpty ||
                folders.any((f) => p.isWithin(f, r.filePath))) &&
            (rules.playlists.isEmpty ||
                (_membership[_keyOf(r)]?.any(rules.playlists.contains) ??
                    false)) &&
            filter.matches(r, playlistIdsForRom: const {}))
          r,
    ];
    List<RomResult> by(FolderSort sort,
            {bool ascending = false, bool hot = false}) =>
        sortRoms(found, sort: sort, ascending: ascending, hot: hot);
    return _titles(switch (rules.order) {
      HomeRowOrder.name => by(FolderSort.alphabetical, ascending: true),
      HomeRowOrder.players => by(FolderSort.alphabetical, hot: true),
      // By name, then the last played first: the ones never played stay in
      // the order of their names.
      HomeRowOrder.lastPlayed => _keeping(
          by(FolderSort.alphabetical, ascending: true),
          (a, b) => (lastPlayedOf(b) ?? _epoch)
              .compareTo(lastPlayedOf(a) ?? _epoch)),
      // What is finished already is not close to done any more.
      HomeRowOrder.progress => [
          for (final done in const [false, true])
            ...by(FolderSort.progress).where((r) =>
                (progressStateOf(r) == ProgressState.mastered) == done),
        ],
      HomeRowOrder.achievements => by(FolderSort.achievementCount),
      // The newest first. The ones without a day stay in the order of their
      // names, after them.
      HomeRowOrder.added => _keeping(
          by(FolderSort.alphabetical, ascending: true),
          (a, b) => (b.added ?? _epoch).compareTo(a.added ?? _epoch)),
      // As Most played: the most started first, then the latest start. The
      // ones never started stay in the order of their names.
      HomeRowOrder.mostPlayed => _keeping(
          by(FolderSort.alphabetical, ascending: true), (a, b) {
          final byCount = startsOf(b).compareTo(startsOf(a));
          return byCount != 0
              ? byCount
              : (_started[_keyOf(b)] ?? _epoch)
                  .compareTo(_started[_keyOf(a)] ?? _epoch);
        }),
      HomeRowOrder.random => found
        ..sort((a, b) => _rank[a.filePath]!.compareTo(_rank[b.filePath]!)),
    });
  }

  static final _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  /// [games] sorted by [compare], equal ones in the order they came in.
  static List<RomResult> _keeping(
      List<RomResult> games, int Function(RomResult, RomResult) compare) {
    final order = {for (final (i, r) in games.indexed) r: i};
    return games
      ..sort((a, b) {
        final c = compare(a, b);
        return c != 0 ? c : order[a]!.compareTo(order[b]!);
      });
  }

  /// One entry per game, by name, to choose from.
  late final List<RomResult> choices = _choices();

  List<RomResult> _choices() {
    final games = [
      for (final g in groupDiscs(_byPath.values.toList()))
        if (titlePart(g.representative.filePath) == TitlePart.base)
          (
            listingTitle(g.representative.gameTitle, g.representative.fileName)
                .toLowerCase(),
            g.representative,
          ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final g in games) g.$2];
  }

  bool get hasGames => _byPath.isNotEmpty;

  /// Every file of the library.
  Iterable<RomResult> get games => _byPath.values;

  /// The games [layout] shows one at a time, which need a large picture.
  Iterable<RomResult> featured(HomeLayout layout) => [
        ?gameOf(layout.header.game),
        for (final s in layout.sections)
          if (s.single) ?_gamesOf(s).firstOrNull,
      ];

  /// The games [layout] shows by their cover. How many fit depends on the
  /// window, so of a row it is the most a wide one holds.
  Iterable<RomResult> covered(HomeLayout layout) => [
        for (final s in layout.sections)
          if (const {
            HomeDesign.covers,
            HomeDesign.namedCovers,
            HomeDesign.stack,
            HomeDesign.grid,
          }.contains(s.design))
            ...gamesOf(s, layout)
                .take(s.design == HomeDesign.grid ? s.grid!.size : 16),
      ];

  /// Null when the game isn't in the library any more.
  RomResult? gameOf(HomeGame? game) =>
      game == null ? null : _byPath[game.path] ?? _byKey[game.key];

  Playlist? playlistOf(HomeSection s) =>
      playlists.where((pl) => pl.id == s.playlistId).firstOrNull;

  List<RomResult> gamesOf(HomeSection s, [HomeLayout? within]) {
    final games = _gamesOf(s);
    if (within == null || s.single) return games;
    // The game a banner or large picture shows isn't repeated in a row.
    final shown = {
      for (final other in within.sections)
        if (other.kind == s.kind && s.kind != HomeKind.playlist && other.single)
          _gamesOf(other).firstOrNull?.filePath,
    };
    return games.where((r) => !shown.contains(r.filePath)).toList();
  }

  List<RomResult> _gamesOf(HomeSection s) => switch (s.kind) {
        HomeKind.game => [?gameOf(s.game)],
        HomeKind.playlist => _byPlaylist[s.playlistId] ?? const [],
        HomeKind.jumpBackIn =>
          s.includeAll ? jumpBackIn : dashboard.continuePlaying,
        // The card on Home skips the games dismissed there.
        HomeKind.closestToBeat => _led(
            s, dashboard.beatSpotlight, dashboard.closestToBeat),
        HomeKind.closestToMastery =>
          _led(s, dashboard.spotlight, dashboard.closestToMastery),
        HomeKind.popular => dashboard.popularUnplayed,
        HomeKind.randomPicks => s.surprise
            ? surpriseOf(s)
            : s.includeAll
                ? randomPicks
                : _randomWithSets,
        HomeKind.recentlyAdded => recentlyAdded,
        HomeKind.ownRow => switch (s.rules) {
            null => const [],
            final rules => switch (rules.count) {
                null => matching(rules, all: s.includeAll),
                final n =>
                  matching(rules, all: s.includeAll).take(n).toList(),
              },
          },
        HomeKind.gameGrid => [for (final cell in cellsOf(s)) ?cell.rom],
        HomeKind.mostPlayed => mostPlayed,
        _ => const [],
      };

  static List<RomResult> _led(
          HomeSection s, RomResult? first, List<RomResult> games) =>
      s.single ? [?first] : games;

  /// Whether [s] has nothing to show right now. Unlocks load on their own.
  bool isEmpty(HomeSection s, [HomeLayout? within]) => switch (s.kind) {
        // A chosen game that is gone says so itself.
        HomeKind.game => s.game == null,
        HomeKind.systems => systems.isEmpty,
        HomeKind.unlocks || HomeKind.numbers => !dashboard.hasContent,
        HomeKind.sessions => sessions.isEmpty,
        // A picture that can't be shown says so itself while editing.
        HomeKind.picture => s.image == null,
        HomeKind.text =>
          s.title == null && (s.text?.body.trim().isEmpty ?? true),
        _ => gamesOf(s, within).isEmpty,
      };
}

/// Walks the library once for everything Home shows.
Future<HomeContent> loadHomeContent({
  required Library library,
  required PlaylistStore store,
  int limit = 30,
}) async {
  final (games, matched, summaries) = await loadGames(library: library);
  final dashboard = buildHomeDashboard(matched,
      systems: summaries,
      limit: limit,
      ignoredKeys: await IgnoredCandidates.instance.load());
  return HomeContent.build(
    dashboard: dashboard,
    games: games,
    systems: homeSystems(summaries, await FavoriteSystems.all(),
        combine: playView.combineSystems),
    playlists: [
      for (final pl in await store.all())
        if (pl.id != trashId) pl,
    ],
    day: DateTime.now(),
    launches: await LaunchHistory.instance.load(),
  );
}

/// The user's favorite systems, then the others, the fullest first in each.
List<HomeSystem> homeSystems(
    List<SystemSummary> summaries, Set<String> favorites,
    {required bool combine}) {
  final byPath = {for (final s in summaries) s.systemPath: s};
  final groups = combine
      ? groupFoldersByConsoleId(byPath.keys.toList(),
          {for (final s in summaries) s.systemPath: s.consoleId})
      : [
          for (final s in summaries)
            ConsoleGroup(consoleId: s.consoleId, folderPaths: [s.systemPath]),
        ];
  final all = [
    for (final g in groups)
      (
        paths: g.folderPaths,
        name: displayNameFor(
          mode: nameModeListenable.value,
          consoleId: g.consoleId,
          folderPaths: g.folderPaths,
        ),
        consoleId: g.consoleId,
        games: g.folderPaths.fold(0, (n, path) => n + byPath[path]!.titles),
      ),
  ].where((s) => s.games > 0).toList();
  final liked = {
    for (final s in all)
      if (FavoriteSystems.isFavorite(favorites, s.paths)) s,
  };
  return all
    ..sort((a, b) {
      if (liked.contains(a) != liked.contains(b)) {
        return liked.contains(a) ? -1 : 1;
      }
      return b.games != a.games
          ? b.games.compareTo(a.games)
          : p.basename(a.paths.first).compareTo(p.basename(b.paths.first));
    });
}

/// The ready-made Homes.
enum HomePreset {
  shelf,
  nowPlaying,
  trophies,
  icons,
  consoles,
  oneConsole,
  surprise,
  diary,
}

/// [preset] made from what this library holds: nothing it lists is empty.
HomeLayout presetLayout(HomePreset preset, HomeContent content,
    {required bool Function(RomResult) hasWideArt,
    required bool Function(RomResult, GamePicture) hasPicture,
    required String Function(RomResult) titleOf}) {
  final dash = content.dashboard;
  final custom =
      content.playlists.where((pl) => !pl.builtin).map((pl) => pl.id);
  List<RomResult> of(String id) => content.gamesOf(HomeSection(
      id: 0,
      kind: HomeKind.playlist,
      design: HomeDesign.list,
      playlistId: id));
  final liked = of(favoritesId);
  // The first with a picture to fill a banner, else the first at all.
  HomeGame? pick(Iterable<RomResult> games, {String? not}) {
    final left = games.where((r) => r.filePath != not).toList();
    final rom = left.where(hasWideArt).firstOrNull ?? left.firstOrNull;
    return rom == null ? null : HomeGame.of(rom, titleOf(rom));
  }

  var id = 0;
  HomeSection s(HomeKind kind, HomeDesign design,
          {String? title,
          String? playlist,
          HomeGame? game,
          bool? showTitle,
          int share = 1,
          HomeRules? rules,
          HomeGameGrid? grid,
          GamePicture? picture}) =>
      HomeSection(
        id: ++id,
        // Until it is placed: its part of its line's width.
        rect: HomeRect(0, 0, share, 0),
        rules: rules,
        grid: grid,
        picture: picture,
        title: title,
        showTitle: showTitle,
        kind: kind,
        design: design,
        playlistId: playlist,
        game: game,
      );

  // The best known games of each system in turn, so that no system fills a
  // wall on its own. Of [path] only, where that is given.
  Iterable<RomResult> mixed([HomeSystem? only]) sync* {
    final bySystem = [
      for (final sys in only == null ? content.systems : [only])
        content.matching(HomeRules(
            systems: sys.paths.toSet(), order: HomeRowOrder.players)),
    ];
    final longest = bySystem.fold(0, (n, games) => max(n, games.length));
    for (var i = 0; i < longest; i++) {
      for (final games in bySystem) {
        if (i < games.length) yield games[i];
      }
    }
  }

  // A grid without empty cells, unless there are fewer games than columns.
  HomeGameGrid wall(Iterable<RomResult> games, int columns, int rows) {
    final seen = <String>{};
    final picked =
        games.where((r) => seen.add(_keyOf(r))).take(columns * rows).toList();
    return HomeGameGrid(
      columns: columns,
      rows: max(1, picked.length ~/ columns),
    ).filling([for (final r in picked) HomeGame.of(r, titleOf(r))]);
  }

  // Only games with a picture of [type], where those are enough to fill a
  // line. Else covers of all of them.
  (HomeGameGrid, GamePicture?) wallOf(GamePicture type,
      Iterable<RomResult> games, int columns, int rows) {
    final those = games.where((r) => hasPicture(r, type)).toList();
    return those.length < columns
        ? (wall(games, columns, rows), null)
        : (wall(those, columns, rows), type);
  }

  final next = pick([
    ...of(wantToPlayId),
    ...liked,
    ?dash.spotlight,
    ...dash.popularUnplayed,
    ...content.randomPicks,
  ]);
  final header = HomeHeader(
    style: HomeHeaderStyle.picture,
    title: switch (preset) {
      HomePreset.trophies => HomeEditStrings.trophiesTitle,
      HomePreset.diary => HomeEditStrings.diary,
      _ => HomeEditStrings.shelfTitle,
    },
    line: preset == HomePreset.trophies
        ? HomeHeaderLine.mastered
        : HomeHeaderLine.library,
    game: pick([
      ...content.jumpBackIn,
      ...liked,
      ...content.randomPicks,
    ], not: next?.path),
  );
  // Each line: how many rows tall, and the sections sharing its width.
  final (top, lines) = switch (preset) {
    HomePreset.shelf => (
        header,
        [
          (10, [s(HomeKind.systems, HomeDesign.pictures)]),
          (
            13,
            [
              s(HomeKind.game, HomeDesign.banner,
                  title: HomeEditStrings.nextGame, game: next),
              s(HomeKind.playlist, HomeDesign.stack, playlist: favoritesId),
            ]
          ),
          for (final pl in [...custom, wantToPlayId]
              .where((i) => of(i).isNotEmpty)
              .take(1))
            (12, [s(HomeKind.playlist, HomeDesign.covers, playlist: pl)]),
          (12, [s(HomeKind.randomPicks, HomeDesign.covers)]),
        ]
      ),
    HomePreset.nowPlaying => (
        const HomeHeader(style: HomeHeaderStyle.none),
        // One game drawn large, without a title over it.
        content.jumpBackIn.isEmpty
            ? [
                (
                  26,
                  [
                    s(HomeKind.game, HomeDesign.banner,
                        game: next, showTitle: false)
                  ]
                ),
                (14, [s(HomeKind.randomPicks, HomeDesign.namedCovers)]),
              ]
            : [
                (
                  26,
                  [s(HomeKind.jumpBackIn, HomeDesign.banner, showTitle: false)]
                ),
                (14, [s(HomeKind.jumpBackIn, HomeDesign.namedCovers)]),
              ]
      ),
    HomePreset.trophies => (
        header,
        [
          (5, [s(HomeKind.numbers, HomeDesign.tiles)]),
          (
            13,
            [
              s(HomeKind.closestToBeat, HomeDesign.banner),
              s(HomeKind.closestToMastery, HomeDesign.banner),
            ]
          ),
          (
            15,
            [
              s(HomeKind.closestToMastery, HomeDesign.list,
                  title: HomeEditStrings.almostThere),
              s(HomeKind.unlocks, HomeDesign.badges,
                  title: HomeEditStrings.latestBadges),
            ]
          ),
        ]
      ),
    HomePreset.icons => (
        const HomeHeader(style: HomeHeaderStyle.none),
        switch (wallOf(GamePicture.icon, [
          ...liked,
          ...of(wantToPlayId),
          ...content.jumpBackIn,
          ...mixed(),
        ], 9, 5)) {
          (final grid, final picture) => [
              (
                grid.rows * 7 + 1,
                [
                  s(HomeKind.gameGrid, HomeDesign.grid,
                      grid: grid, picture: picture, showTitle: false)
                ]
              ),
            ],
        }
      ),
    HomePreset.consoles => (
        const HomeHeader(style: HomeHeaderStyle.none),
        [
          (10, [s(HomeKind.systems, HomeDesign.pictures)]),
          for (final sys in content.systems.take(5))
            (
              12,
              [
                s(HomeKind.ownRow, HomeDesign.covers,
                    title: sys.name,
                    rules: HomeRules(
                        systems: sys.paths.toSet(),
                        order: HomeRowOrder.players))
              ]
            ),
        ]
      ),
    HomePreset.oneConsole => (
        const HomeHeader(style: HomeHeaderStyle.none),
        switch (content.systems.firstOrNull) {
          null => const <(int, List<HomeSection>)>[],
          final sys => [
              (
                20,
                [
                  s(HomeKind.game, HomeDesign.banner,
                      share: 7, game: pick(mixed(sys)), title: sys.name),
                  if (wallOf(GamePicture.media, mixed(sys), 4, 2) case (final grid, final type))
                    s(HomeKind.gameGrid, HomeDesign.grid,
                        share: 5,
                        grid: grid,
                        picture: type,
                        title: HomeEditStrings.collectionTitle),
                ]
              ),
              for (final (title, order) in const [
                (HomeEditStrings.newestTitle, HomeRowOrder.added),
                (HomeEditStrings.alphabetTitle, HomeRowOrder.name),
              ])
                (
                  12,
                  [
                    s(HomeKind.ownRow, HomeDesign.covers,
                        title: title,
                        rules: HomeRules(
                            systems: sys.paths.toSet(), order: order))
                  ]
                ),
            ],
        }
      ),
    HomePreset.surprise => (
        const HomeHeader(style: HomeHeaderStyle.none),
        [
          (
            24,
            [
              s(HomeKind.randomPicks, HomeDesign.banner, share: 2),
              s(HomeKind.popular, HomeDesign.list),
            ]
          ),
          (14, [s(HomeKind.randomPicks, HomeDesign.namedCovers)]),
        ]
      ),
    HomePreset.diary => (
        header,
        [
          (5, [s(HomeKind.numbers, HomeDesign.tiles)]),
          (
            14,
            [
              s(HomeKind.mostPlayed, HomeDesign.namedCovers, share: 5),
              s(HomeKind.sessions, HomeDesign.list, share: 3),
            ]
          ),
          (
            14,
            [
              s(HomeKind.recentlyAdded, HomeDesign.namedCovers, share: 5),
              s(HomeKind.unlocks, HomeDesign.list, share: 3),
            ]
          ),
          (12, [s(HomeKind.jumpBackIn, HomeDesign.covers)]),
        ]
      ),
  };
  // What is empty is left out, and a line's other sections take its room.
  final all = HomeLayout(
      header: top, sections: [for (final (_, line) in lines) ...line]);
  final sections = <HomeSection>[];
  var y = 0;
  for (final (h, line) in lines) {
    final kept = line.where((s) => !content.isEmpty(s, all)).toList();
    if (kept.isEmpty) continue;
    final shares = kept.fold(0, (n, s) => n + s.rect.w);
    var x = 0;
    for (final s in kept) {
      final w = homeColumns * s.rect.w ~/ shares;
      sections.add(s.copyWith(rect: HomeRect(x, y, w, h)));
      x += w;
    }
    y += h;
  }
  return all.withSections(sections);
}
