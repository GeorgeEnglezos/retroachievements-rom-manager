import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/rom_result.dart';
import 'game_art.dart' show GamePicture;
import 'home_grid.dart';
import 'member_key.dart';
import 'pref_keys.dart';
import 'rom_filter.dart' show ProgressState;

export 'home_grid.dart' show HomeRect;

/// What a section of Home shows. The names are saved: never change them.
enum HomeKind {
  game,
  playlist,
  systems,
  jumpBackIn,
  closestToBeat,
  closestToMastery,
  popular,
  randomPicks,
  unlocks,
  numbers,
  ownRow,
  gameGrid,
  mostPlayed,
  sessions,
  recentlyAdded,
  picture,
  text;

  /// The designs it can be saved with, its default first. One game
  /// ([HomeDesign.banner]) and several are two families: a section is added
  /// as one of them and never offered the other.
  List<HomeDesign> get designs => switch (this) {
        game => const [HomeDesign.banner],
        systems => const [HomeDesign.pictures],
        numbers => const [HomeDesign.tiles],
        unlocks => const [HomeDesign.list, HomeDesign.badges],
        gameGrid => const [HomeDesign.grid],
        sessions => const [HomeDesign.list],
        picture => const [HomeDesign.image],
        text => const [HomeDesign.text],
        // With names first: under them it says how often each was started,
        // or when it was added.
        mostPlayed || recentlyAdded => const [
            HomeDesign.namedCovers,
            HomeDesign.covers,
            HomeDesign.icons,
            HomeDesign.list,
            HomeDesign.stack,
          ],
        playlist => const [
            HomeDesign.stack,
            HomeDesign.covers,
            HomeDesign.namedCovers,
            HomeDesign.icons,
            HomeDesign.list,
          ],
        ownRow => const [
            HomeDesign.covers,
            HomeDesign.stack,
            HomeDesign.list,
            HomeDesign.namedCovers,
            HomeDesign.icons,
          ],
        _ => const [
            HomeDesign.namedCovers,
            HomeDesign.covers,
            HomeDesign.icons,
            HomeDesign.list,
            HomeDesign.stack,
            HomeDesign.banner,
          ],
      };

  /// Whether it is about achievements: such a section has nothing to show
  /// without a RetroAchievements account.
  bool get needsAchievements => const {
        closestToBeat,
        closestToMastery,
        popular,
        unlocks,
        numbers,
      }.contains(this);
}

/// How a section looks. The names are saved: never change them.
enum HomeDesign {
  /// One game on its picture. Where the section is large it is drawn large.
  banner,
  covers,
  namedCovers,
  icons,
  stack,
  list,
  badges,
  pictures,
  tiles,
  grid,
  image,
  text;

  /// The designs of a row of several games, in the order they are offered.
  static const rows = [covers, namedCovers, icons, list, stack];
}

/// A game the user chose for Home. The path finds the exact file, the key the
/// same game after that file is gone; the title is for when neither is there.
@immutable
class HomeGame {
  final String key;
  final String path;
  final String title;

  const HomeGame({required this.key, required this.path, required this.title});

  factory HomeGame.of(RomResult rom, String title) => HomeGame(
        key: memberKeyFor(
            gameId: rom.gameId, version: rom.version, filePath: rom.filePath),
        path: rom.filePath,
        title: title,
      );

  static HomeGame? fromJson(Object? j) => switch (j) {
        {
          'key': final String key,
          'path': final String path,
          'title': final String title,
        } =>
          HomeGame(key: key, path: path, title: title),
        _ => null,
      };

  Map<String, Object?> toJson() => {'key': key, 'path': path, 'title': title};

  HomeGame renamed(String Function(String key) rename) {
    final prefix = memberKeyFor(gameId: null, filePath: '');
    return HomeGame(
      key: rename(key),
      path: rename('$prefix$path').substring(prefix.length),
      title: title,
    );
  }
}

/// The smallest a section of this [kind] and [design] may be, so that nothing
/// in it is cut off at the usual text size. Rows grow with the text.
HomeMin homeMinSize(HomeKind kind, HomeDesign design) => switch (design) {
      HomeDesign.banner => (w: 6, h: (_) => 11),
      // One with more cells needs more: see [HomeSection.min].
      HomeDesign.grid => (w: 3, h: (_) => 6),
      HomeDesign.image => (w: 3, h: (_) => 4),
      HomeDesign.text => (w: 3, h: (_) => 3),
      HomeDesign.covers => (w: 3, h: (_) => 7),
      HomeDesign.namedCovers => (w: 3, h: (_) => 8),
      HomeDesign.icons => (w: 3, h: (_) => 8),
      HomeDesign.stack => (w: 4, h: (_) => 8),
      HomeDesign.list => (w: 5, h: (_) => kind == HomeKind.unlocks ? 7 : 6),
      HomeDesign.badges => (w: 4, h: (_) => 8),
      HomeDesign.pictures => (w: 3, h: (_) => 8),
      // Four in a row, two by two, or one under the other.
      HomeDesign.tiles => (w: 3, h: (w) => homeNumberColumns(w) == 4
          ? 5
          : homeNumberColumns(w) == 2
              ? 7
              : 12),
    };

/// How many number tiles stand side by side in a section [w] columns wide.
int homeNumberColumns(int w) => w >= 12 ? 4 : w >= 6 ? 2 : 1;

/// The size a new section of this [kind] and [design] starts with.
({int w, int h}) homeStartSize(HomeKind kind, HomeDesign design) =>
    switch (design) {
      HomeDesign.banner || HomeDesign.stack => (w: 12, h: 13),
      HomeDesign.grid => (w: homeColumns, h: 18),
      HomeDesign.image => (w: 12, h: 14),
      HomeDesign.text => (w: 12, h: 8),
      HomeDesign.covers || HomeDesign.icons => (w: homeColumns, h: 12),
      HomeDesign.namedCovers => (w: homeColumns, h: 14),
      HomeDesign.list || HomeDesign.badges => (w: 12, h: 15),
      HomeDesign.pictures => (w: homeColumns, h: 10),
      HomeDesign.tiles => (w: homeColumns, h: 5),
    };

/// How an own row puts its games in order.
enum HomeRowOrder {
  name,
  players,
  lastPlayed,
  progress,
  achievements,
  random,
  mostPlayed,
  added,
}

/// What decides which games an own row shows. Several values in one rule mean
/// any of them; the rules that have values must all match.
@immutable
class HomeRules {
  /// System folders, by path. A folder that is gone is still found by its
  /// name, as favorite systems are.
  final Set<String> systems;
  final Set<ProgressState> progress;
  final Set<String> genres;
  final Set<String> tags;
  final Set<String> playlists;
  final HomeRowOrder order;

  /// The most games to show; null shows as many as fit.
  final int? count;

  const HomeRules({
    this.systems = const {},
    this.progress = const {},
    this.genres = const {},
    this.tags = const {},
    this.playlists = const {},
    this.order = HomeRowOrder.name,
    this.count,
  });

  static HomeRules? fromJson(Object? j) {
    if (j is! Map) return null;
    Set<String> texts(String key) =>
        {...(j[key] is List ? j[key] as List : const []).whereType<String>()};
    final count = j['count'];
    return HomeRules(
      systems: texts('systems'),
      progress: {
        for (final name in texts('progress'))
          ?ProgressState.values.asNameMap()[name],
      },
      genres: texts('genres'),
      tags: texts('tags'),
      playlists: texts('playlists'),
      order: HomeRowOrder.values.asNameMap()[j['order']] ?? HomeRowOrder.name,
      count: count is int && count > 0 ? count : null,
    );
  }

  Map<String, Object?> toJson() => {
        if (systems.isNotEmpty) 'systems': systems.toList(),
        if (progress.isNotEmpty)
          'progress': [for (final p in progress) p.name],
        if (genres.isNotEmpty) 'genres': genres.toList(),
        if (tags.isNotEmpty) 'tags': tags.toList(),
        if (playlists.isNotEmpty) 'playlists': playlists.toList(),
        'order': order.name,
        'count': ?count,
      };

  HomeRules copyWith({
    Set<String>? systems,
    Set<ProgressState>? progress,
    Set<String>? genres,
    Set<String>? tags,
    Set<String>? playlists,
    HomeRowOrder? order,
    int? Function()? count,
  }) =>
      HomeRules(
        systems: systems ?? this.systems,
        progress: progress ?? this.progress,
        genres: genres ?? this.genres,
        tags: tags ?? this.tags,
        playlists: playlists ?? this.playlists,
        order: order ?? this.order,
        count: count == null ? this.count : count(),
      );

  HomeRules renamed(String Function(String key) rename) =>
      copyWith(systems: {for (final path in systems) _renamedPath(path, rename)});
}

/// [path] as [rename], which speaks in the keys of unmatched games, has it.
String _renamedPath(String path, String Function(String key) rename) {
  final prefix = memberKeyFor(gameId: null, filePath: '');
  final key = rename('$prefix$path');
  return key.startsWith(prefix) ? key.substring(prefix.length) : path;
}

enum HomeTextSize { small, medium, large }

/// What the user wrote for a text section, and how it is set.
@immutable
class HomeText {
  final String body;
  final HomeTextSize size;
  final bool centred;

  /// Whether it stands on a card.
  final bool card;

  const HomeText({
    this.body = '',
    this.size = HomeTextSize.medium,
    this.centred = false,
    this.card = true,
  });

  /// The longest it may be, and the longest heading.
  static const maxLength = 2000, maxHeading = 80;

  static HomeText fromJson(Object? j) {
    if (j is! Map) return const HomeText();
    final body = j['body'];
    return HomeText(
      body: body is String
          ? (body.length > maxLength ? body.substring(0, maxLength) : body)
          : '',
      size: HomeTextSize.values.asNameMap()[j['size']] ?? HomeTextSize.medium,
      centred: j['centred'] == true,
      card: j['card'] != false,
    );
  }

  Map<String, Object?> toJson() => {
        'body': body,
        'size': size.name,
        if (centred) 'centred': true,
        if (!card) 'card': false,
      };

  HomeText copyWith(
          {String? body, HomeTextSize? size, bool? centred, bool? card}) =>
      HomeText(
        body: body ?? this.body,
        size: size ?? this.size,
        centred: centred ?? this.centred,
        card: card ?? this.card,
      );
}

/// One cell of a grid of games: the game, and its own type of picture where
/// the user chose one for it.
@immutable
class HomeSlot {
  final HomeGame game;
  final GamePicture? picture;
  const HomeSlot(this.game, {this.picture});

  static HomeSlot? fromJson(Object? j) => switch (HomeGame.fromJson(j)) {
        null => null,
        final game => HomeSlot(game,
            picture: GamePicture.values.asNameMap()[(j as Map)['picture']]),
      };

  Map<String, Object?> toJson() =>
      {...game.toJson(), 'picture': ?picture?.name};
}

/// The games the user put in a grid, cell by cell from the top left. A cell
/// may be empty. Games past the last cell are kept: they show again when the
/// grid gets more rows or columns.
@immutable
class HomeGameGrid {
  final int columns;
  final int rows;
  final List<HomeSlot?> slots;

  const HomeGameGrid({this.columns = 4, this.rows = 2, this.slots = const []});

  static const maxColumns = 12, maxRows = 8;

  /// Anything out of shape is brought into range or left out.
  static HomeGameGrid fromJson(Object? j) {
    if (j is! Map) return const HomeGameGrid();
    int within(Object? n, int max, int or) => n is int ? n.clamp(1, max) : or;
    final slots = j['slots'];
    return HomeGameGrid(
      columns: within(j['columns'], maxColumns, 4),
      rows: within(j['rows'], maxRows, 2),
      slots: [
        if (slots is List)
          for (final s in slots.take(maxColumns * maxRows))
            HomeSlot.fromJson(s),
      ],
    );
  }

  Map<String, Object?> toJson() => {
        'columns': columns,
        'rows': rows,
        'slots': [for (final s in slots) s?.toJson()],
      };

  /// How many cells it shows.
  int get size => columns * rows;

  /// What each cell it shows holds.
  List<HomeSlot?> get cells =>
      [for (var i = 0; i < size; i++) i < slots.length ? slots[i] : null];

  /// The cells it shows that have no game yet.
  int get free => cells.where((s) => s == null).length;

  /// The games kept past its last cell.
  int get hidden => slots.skip(size).nonNulls.length;

  HomeGameGrid sized(int columns, int rows) => HomeGameGrid(
        columns: columns.clamp(1, maxColumns),
        rows: rows.clamp(1, maxRows),
        slots: slots,
      );

  HomeGameGrid _with(List<HomeSlot?> slots) {
    // Nothing is kept for the empty cells at the end.
    while (slots.isNotEmpty && slots.last == null) {
      slots.removeLast();
    }
    return HomeGameGrid(columns: columns, rows: rows, slots: slots);
  }

  /// Cell [i] holding [slot], or nothing.
  HomeGameGrid setting(int i, HomeSlot? slot) => i < 0 || i >= size
      ? this
      : _with([...cells, ...slots.skip(size)]..[i] = slot);

  /// What cells [a] and [b] hold, changed over.
  HomeGameGrid swapped(int a, int b) {
    if (a < 0 || b < 0 || a >= size || b >= size || a == b) return this;
    final next = [...cells, ...slots.skip(size)];
    final moved = next[a];
    next[a] = next[b];
    next[b] = moved;
    return _with(next);
  }

  /// [games] in the free cells, the first in cell [from] or the next free one
  /// after it, going round. Those that find no free cell are left out.
  HomeGameGrid filling(List<HomeGame> games, {int from = 0}) {
    final next = [...cells, ...slots.skip(size)];
    final left = [...games];
    for (var n = 0; n < size && left.isNotEmpty; n++) {
      final i = (from + n) % size;
      if (next[i] == null) next[i] = HomeSlot(left.removeAt(0));
    }
    return _with(next);
  }

  HomeGameGrid renamed(String Function(String key) rename) => HomeGameGrid(
        columns: columns,
        rows: rows,
        slots: [
          for (final s in slots)
            s == null ? null : HomeSlot(s.game.renamed(rename), picture: s.picture),
        ],
      );
}

@immutable
class HomeSection {
  /// Tells sections apart while they move; unique within a layout.
  final int id;
  final HomeKind kind;
  final HomeDesign design;

  /// Its place on the grid of a wide window. A phone shows the sections one
  /// under the other, in the order of the list.
  final HomeRect rect;

  /// The user's own title; null shows the kind's.
  final String? title;

  /// Whether Home draws the title; null until the user chooses.
  final bool? showTitle;
  final String? playlistId;
  final HomeGame? game;

  /// What an own row shows.
  final HomeRules? rules;

  /// The cells of a grid of games.
  final HomeGameGrid? grid;

  /// The type of picture its games are shown with; null leaves the choice to
  /// the design.
  final GamePicture? picture;

  /// One game's progress bar, and its Play and Details buttons.
  final bool showProgress;
  final bool showButtons;

  /// Whether games without achievements are shown too, where that is a
  /// choice: games last played, random picks and own rows.
  final bool includeAll;

  /// Surprise me: whether mastered games are left out.
  final bool skipFinished;

  /// A picture section's file, a copy in the app's folder, and whether it
  /// fills the space (a part may be cut off) or is shown whole.
  final String? image;
  final bool fill;

  /// What a text section says.
  final HomeText? text;

  const HomeSection({
    required this.id,
    required this.kind,
    required this.design,
    this.rect = HomeRect.none,
    this.title,
    this.showTitle,
    this.playlistId,
    this.game,
    this.rules,
    this.grid,
    this.picture,
    this.showProgress = true,
    this.showButtons = true,
    this.includeAll = true,
    this.skipFinished = true,
    this.image,
    this.fill = true,
    this.text,
  });

  /// Null for one this version doesn't know.
  static HomeSection? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = HomeKind.values.asNameMap()[j['kind']];
    final id = j['id'];
    if (kind == null || id is! int) return null;
    // Once there was a large picture too. It is the banner now, which was
    // drawn without a title.
    final wasBig = j['design'] == 'big';
    final design = wasBig
        ? HomeDesign.banner
        : HomeDesign.values.asNameMap()[j['design']];
    final title = j['title'], playlist = j['playlist'], image = j['image'];
    final showTitle =
        j['showTitle'] ?? (wasBig && title is! String ? false : null);
    final rules = HomeRules.fromJson(j['rules']);
    if (kind == HomeKind.ownRow && rules == null) return null;
    return HomeSection(
      id: id,
      kind: kind,
      design: kind.designs.contains(design) ? design! : kind.designs.first,
      rect: switch (j) {
        {'x': final int x, 'y': final int y, 'w': final int w, 'h': final int h} =>
          HomeRect(x, y, w, h),
        _ => HomeRect.none,
      },
      title: title is String ? title : null,
      showTitle: showTitle is bool ? showTitle : null,
      playlistId: playlist is String ? playlist : null,
      game: HomeGame.fromJson(j['game']),
      rules: rules,
      grid: kind == HomeKind.gameGrid ? HomeGameGrid.fromJson(j['grid']) : null,
      picture: GamePicture.values.asNameMap()[j['picture']],
      showProgress: j['showProgress'] != false,
      showButtons: j['showButtons'] != false,
      includeAll: j['includeAll'] != false,
      skipFinished: j['skipFinished'] != false,
      image: image is String ? image : null,
      fill: j['fill'] != false,
      text: kind == HomeKind.text ? HomeText.fromJson(j['text']) : null,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        'design': design.name,
        'x': rect.x,
        'y': rect.y,
        'w': rect.w,
        'h': rect.h,
        'title': ?title,
        'showTitle': ?showTitle,
        'playlist': ?playlistId,
        'game': ?game?.toJson(),
        'rules': ?rules?.toJson(),
        'grid': ?grid?.toJson(),
        'picture': ?picture?.name,
        if (!showProgress) 'showProgress': false,
        if (!showButtons) 'showButtons': false,
        if (!includeAll) 'includeAll': false,
        if (!skipFinished) 'skipFinished': false,
        'image': ?image,
        if (!fill) 'fill': false,
        'text': ?text?.toJson(),
      };

  /// Whether it shows one game, not a row of them.
  bool get single => design == HomeDesign.banner;

  /// Surprise me: one random game, and another when the user asks.
  bool get surprise => single && kind == HomeKind.randomPicks;

  /// Whether its one game is drawn large: that follows from its size.
  bool get large => single && rect.w >= 12 && rect.h >= 18;

  /// A grid needs room for each of its cells.
  HomeMin get min => switch (grid) {
        final grid? => (
            w: grid.columns < 3 ? 3 : grid.columns,
            h: (_) => grid.rows * 4 + 2,
          ),
        null => homeMinSize(kind, design),
      };

  /// The size it starts with when it is added.
  ({int w, int h}) get start => switch (grid) {
        final grid? => (
            w: grid.columns > 6 ? homeColumns : 12,
            h: grid.rows * 8 + 2 > homeMaxRows ? homeMaxRows : grid.rows * 8 + 2,
          ),
        null => homeStartSize(kind, design),
      };

  HomeSection copyWith({
    HomeDesign? design,
    HomeRect? rect,
    HomeGame? game,
    HomeRules? rules,
    HomeGameGrid? grid,
    String? Function()? title,
    GamePicture? Function()? picture,
    bool? showTitle,
    bool? showProgress,
    bool? showButtons,
    bool? includeAll,
    bool? skipFinished,
    String? image,
    bool? fill,
    HomeText? text,
  }) =>
      HomeSection(
        id: id,
        kind: kind,
        design: design ?? this.design,
        rect: rect ?? this.rect,
        title: title == null ? this.title : title(),
        showTitle: showTitle ?? this.showTitle,
        playlistId: playlistId,
        game: game ?? this.game,
        rules: rules ?? this.rules,
        grid: grid ?? this.grid,
        picture: picture == null ? this.picture : picture(),
        showProgress: showProgress ?? this.showProgress,
        showButtons: showButtons ?? this.showButtons,
        includeAll: includeAll ?? this.includeAll,
        skipFinished: skipFinished ?? this.skipFinished,
        image: image ?? this.image,
        fill: fill ?? this.fill,
        text: text ?? this.text,
      );

  /// A blank [title] goes back to the kind's own.
  HomeSection withTitle(String title) =>
      copyWith(title: () => title.trim().isEmpty ? null : title.trim());
}

/// What stands above the sections: a picture with the title on it, the plain
/// page header, or nothing.
enum HomeHeaderStyle { picture, plain, none }

enum HomeHeaderLine { library, mastered }

@immutable
class HomeHeader {
  final HomeHeaderStyle style;
  final String? title;
  final HomeHeaderLine line;

  /// The game whose picture it shows.
  final HomeGame? game;

  const HomeHeader({
    this.style = HomeHeaderStyle.plain,
    this.title,
    this.line = HomeHeaderLine.library,
    this.game,
  });

  factory HomeHeader.fromJson(Object? j) {
    if (j is! Map) return const HomeHeader();
    final title = j['title'];
    return HomeHeader(
      style: HomeHeaderStyle.values.asNameMap()[j['style']] ??
          HomeHeaderStyle.plain,
      title: title is String ? title : null,
      line: HomeHeaderLine.values.asNameMap()[j['line']] ??
          HomeHeaderLine.library,
      game: HomeGame.fromJson(j['game']),
    );
  }

  Map<String, Object?> toJson() => {
        'style': style.name,
        'line': line.name,
        'title': ?title,
        'game': ?game?.toJson(),
      };

  HomeHeader copyWith(
          {HomeHeaderStyle? style, HomeHeaderLine? line, HomeGame? game}) =>
      HomeHeader(
        style: style ?? this.style,
        title: title,
        line: line ?? this.line,
        game: game ?? this.game,
      );

  HomeHeader withTitle(String title) => HomeHeader(
        style: style,
        title: title.trim().isEmpty ? null : title.trim(),
        line: line,
        game: game,
      );
}

/// One user's Home: its header and its sections, each with its place on the
/// grid. The order of the list is the order a phone shows them in.
@immutable
class HomeLayout {
  final HomeHeader header;
  final List<HomeSection> sections;

  const HomeLayout({this.header = const HomeHeader(), required this.sections});

  /// The standard Home as sections, what editing it starts from: the two
  /// suggested games, the rows under them and the unlocks down the right.
  static const standard = HomeLayout(sections: [
    HomeSection(
        id: 1,
        kind: HomeKind.closestToBeat,
        design: HomeDesign.banner,
        rect: HomeRect(0, 0, 12, 13)),
    HomeSection(
        id: 2,
        kind: HomeKind.closestToMastery,
        design: HomeDesign.banner,
        rect: HomeRect(12, 0, 12, 13)),
    HomeSection(
        id: 3,
        kind: HomeKind.jumpBackIn,
        design: HomeDesign.icons,
        rect: HomeRect(0, 13, 18, 12)),
    HomeSection(
        id: 6,
        kind: HomeKind.unlocks,
        design: HomeDesign.list,
        rect: HomeRect(18, 13, 6, 36)),
    HomeSection(
        id: 4,
        kind: HomeKind.closestToMastery,
        design: HomeDesign.icons,
        rect: HomeRect(0, 25, 18, 12)),
    HomeSection(
        id: 5,
        kind: HomeKind.popular,
        design: HomeDesign.icons,
        rect: HomeRect(0, 37, 18, 12)),
  ]);

  static HomeLayout? decode(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final seen = <int>{};
      return HomeLayout(
        header: HomeHeader.fromJson(j['header']),
        sections: [
          for (final s in j['sections'] as List)
            if (HomeSection.fromJson(s) case final section?)
              if (seen.add(section.id)) section,
        ],
      ).arranged();
    } catch (_) {
      return null;
    }
  }

  String encode() => jsonEncode({
        'header': header.toJson(),
        'sections': [for (final s in sections) s.toJson()],
      });

  int get nextId =>
      sections.fold(0, (max, s) => s.id > max ? s.id : max) + 1;

  HomeLayout withHeader(HomeHeader header) =>
      HomeLayout(header: header, sections: sections);

  HomeLayout withSections(List<HomeSection> sections) =>
      HomeLayout(header: header, sections: sections);

  HomeLayout removing(int id) =>
      withSections(sections.where((s) => s.id != id).toList());

  /// Moves the section at [from] so that it ends up at [to] in the list, the
  /// order a phone shows. The grid stays as it is.
  HomeLayout moved(int from, int to) {
    if (from < 0 || to < 0 || from >= sections.length || to >= sections.length) {
      return this;
    }
    final next = [...sections];
    next.insert(to, next.removeAt(from));
    return withSections(next);
  }

  Map<int, HomeRect> get rects => {for (final s in sections) s.id: s.rect};

  HomeLayout withRects(Map<int, HomeRect> rects) => mapEquals(rects, this.rects)
      ? this
      : withSections([
          for (final s in sections) s.copyWith(rect: rects[s.id] ?? s.rect),
        ]);

  /// Every section on the grid, no smaller than it may be and none over
  /// another. One without a place of its own goes under the rest.
  HomeLayout arranged() {
    final placed = <int, HomeRect>{};
    final unplaced = <HomeSection>[];
    for (final s in sections) {
      final fit = fitRect(s.rect, s.min);
      if (s.rect.valid && !placed.values.any(fit.overlaps)) {
        placed[s.id] = fit;
      } else {
        unplaced.add(s);
      }
    }
    for (final s in unplaced) {
      final start = s.start;
      final size = fitRect(
          s.rect.w > 0 && s.rect.h > 0
              ? s.rect.at(0, 0)
              : HomeRect(0, 0, start.w, start.h),
          s.min);
      placed[s.id] = freePlace(placed.values, size.w, size.h);
    }
    return withRects(placed);
  }

  /// [section] as a new one: in the first free place at the bottom, at the
  /// size its design starts with.
  HomeLayout adding(HomeSection section) =>
      withSections([...sections, section.copyWith(rect: HomeRect.none)])
          .arranged();

  /// Section [id] at [rect], as near as its smallest size and the columns
  /// allow. It wins its place: what it covers moves down.
  HomeLayout placing(int id, HomeRect rect) {
    final s = sections.where((s) => s.id == id).firstOrNull;
    if (s == null) return this;
    return withRects(settled({...rects, id: fitRect(rect, s.min)}, id));
  }

  /// [section] in place of the one with its id, grown where its design needs
  /// more room than it has.
  HomeLayout replacing(HomeSection section) => withSections(
          [for (final s in sections) s.id == section.id ? section : s])
      .placing(section.id, section.rect);

  /// The list in the order of the grid: from the top down, in a row from the
  /// left. A phone shows them in this order.
  HomeLayout byPlace() {
    final order = idsByPlace(rects);
    final next = [...sections]
      ..sort((a, b) => order.indexOf(a.id).compareTo(order.indexOf(b.id)));
    return listEquals(next, sections) ? this : withSections(next);
  }

  HomeLayout renamed(String Function(String key) rename) => HomeLayout(
        header: header.game == null
            ? header
            : header.copyWith(game: header.game!.renamed(rename)),
        sections: [
          for (final s in sections)
            s.copyWith(
              game: s.game?.renamed(rename),
              rules: s.rules?.renamed(rename),
              grid: s.grid?.renamed(rename),
            ),
        ],
      );
}

/// The Home this user made, or null for the standard one. Every change is
/// saved at once.
class HomeLayoutStore extends ValueNotifier<HomeLayout?> {
  HomeLayoutStore._() : super(null);
  static final HomeLayoutStore instance = HomeLayoutStore._();

  /// Reads the saved Home. Call once at startup.
  Future<void> init() async => value = HomeLayout.decode(
      (await SharedPreferences.getInstance()).getString(PrefKeys.homeLayout));

  /// Null goes back to the standard Home.
  Future<void> save(HomeLayout? layout) async {
    value = layout;
    final prefs = await SharedPreferences.getInstance();
    layout == null
        ? await prefs.remove(PrefKeys.homeLayout)
        : await prefs.setString(PrefKeys.homeLayout, layout.encode());
  }

  /// Keeps chosen games on Home when their files move.
  Future<void> renameAll(String Function(String key) rename) async {
    if (value case final layout?) await save(layout.renamed(rename));
  }
}
