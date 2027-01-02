import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/folder_stats.dart' show groupedCount;
import '../../models/rom_result.dart';
import '../../models/scraped_game.dart';
import '../../services/game_art.dart';
import '../../services/home_content.dart';
import '../../services/home_layout.dart';
import '../../services/play_view.dart' show listingTitle;
import '../../services/playlist_store.dart';
import '../../services/ra_image_cache.dart';
import '../../services/ra_points.dart';
import '../../services/ra_service.dart' show raHeaders;
import '../../services/scraper/scraped_store.dart';
import '../../strings.dart';
import '../../theme/ui_tokens.dart';
import '../bigpicture/couch_hero.dart';
import '../bigpicture/home_shelf.dart';
import '../dashboard_stats.dart';
import '../folder_card.dart' show ConsoleLogo;
import '../ra_image.dart';
import '../rom_actions.dart';
import '../rom_thumb.dart';
import '../ui/console_card.dart';
import '../ui/marquee_text.dart';
import '../ui/ui_focusable.dart';
import '../ui/ui_progress_bar.dart';
import '../unlock_history.dart';
import 'cover_art.dart';

/// What can be done with the things on Home; the screen owns it.
class HomeActions {
  final PlaylistStore store;
  final void Function(RomResult rom) onOpen;
  final void Function(RomResult rom) onPlay;
  final void Function(RomResult rom) onDetails;
  final void Function(RomResult rom) onIgnore;
  final void Function(HomeSystem system) onSystem;
  final void Function(Playlist playlist) onPlaylist;

  /// Asks for a picture of the user's own and copies it into the app's
  /// folder. Gives the copy's path, or null when none was chosen.
  final Future<String?> Function()? choosePicture;

  const HomeActions({
    required this.store,
    required this.onOpen,
    required this.onPlay,
    required this.onDetails,
    required this.onIgnore,
    required this.onSystem,
    required this.onPlaylist,
    this.choosePicture,
  });
}

/// A section's title: the user's own, else what it shows.
String homeTitle(HomeSection s, HomeContent content) =>
    s.title ??
    switch (s.kind) {
      HomeKind.playlist =>
        content.playlistOf(s)?.name ?? HomeEditStrings.playlist,
      _ => s.single ? homeSingleName(s.kind) : homeKindName(s.kind),
    };

String homeKindName(HomeKind kind) => switch (kind) {
      HomeKind.game => HomeEditStrings.pinned,
      HomeKind.playlist => HomeEditStrings.playlist,
      HomeKind.systems => HomeEditStrings.systems,
      HomeKind.jumpBackIn => HomeStrings.rowJumpBackIn,
      HomeKind.closestToBeat => HomeStrings.closestToBeat,
      HomeKind.closestToMastery => HomeStrings.mastery,
      HomeKind.popular => HomeStrings.rowPopularUnplayed,
      HomeKind.randomPicks => HomeEditStrings.randomPicks,
      HomeKind.unlocks => HomeStrings.recentUnlocks,
      HomeKind.numbers => HomeEditStrings.numbers,
      HomeKind.ownRow => HomeEditStrings.ownRow,
      HomeKind.gameGrid => HomeEditStrings.gameGrid,
      HomeKind.mostPlayed => HomeEditStrings.mostPlayed,
      HomeKind.sessions => HomeEditStrings.sessions,
      HomeKind.recentlyAdded => HomeEditStrings.recentlyAdded,
      HomeKind.picture => HomeEditStrings.picture,
      HomeKind.text => HomeEditStrings.text,
    };

/// What a section showing one game of [kind] is called, where that is not
/// the name of its row.
String homeSingleName(HomeKind kind) => switch (kind) {
      HomeKind.jumpBackIn => HomeEditStrings.lastPlayedGame,
      HomeKind.popular => HomeEditStrings.popularGame,
      HomeKind.randomPicks => HomeEditStrings.surprise,
      _ => homeKindName(kind),
    };

/// Whether Home draws the title: the numbers, a picture and a text speak for
/// themselves unless the user named them. What the user chose wins.
bool homeShowsTitle(HomeSection s) =>
    s.showTitle ??
    (s.title != null ||
        !const {HomeKind.numbers, HomeKind.picture, HomeKind.text}
            .contains(s.kind));

String homePictureName(GamePicture type) => switch (type) {
      GamePicture.boxArt => HomeEditStrings.pictureBoxArt,
      GamePicture.box3d => HomeEditStrings.pictureBox3d,
      GamePicture.media => HomeEditStrings.pictureMedia,
      GamePicture.screenshot => HomeEditStrings.pictureScreenshot,
      GamePicture.titleScreen => HomeEditStrings.pictureTitleScreen,
      GamePicture.logo => HomeEditStrings.pictureLogo,
      GamePicture.fanArt => HomeEditStrings.pictureFanArt,
      GamePicture.icon => HomeEditStrings.pictureIcon,
    };

// What was found last, and the library it was found in.
(HomeContent, Set<GamePicture>)? _pictureTypes;
bool _watchingPictures = false;

/// The types of picture some games have, and what to say of the others.
typedef FoundPictures = ({Set<GamePicture> found, String none});

/// What the whole library has. Looked up once for each load of it, and again
/// when pictures were downloaded.
FoundPictures homeLibraryPictures(HomeContent content) {
  if (!_watchingPictures) {
    _watchingPictures = true;
    ScrapedStore.instance.addListener(() => _pictureTypes = null);
  }
  final found = switch (_pictureTypes) {
    (final of, final types) when identical(of, content) => types,
    _ => (_pictureTypes = (
        content,
        availablePictures(content.choices, ScrapedStore.instance.get)
      ))
          .$2,
  };
  return (found: found, none: HomeEditStrings.noneInLibrary);
}

/// What the games of [s] have: any other type would change nothing there.
FoundPictures homeSectionPictures(HomeSection s, HomeContent content) {
  final games = content.gamesOf(s);
  if (games.isEmpty) return homeLibraryPictures(content);
  return (
    found: availablePictures(games, ScrapedStore.instance.get),
    none: games.length == 1
        ? HomeEditStrings.noneForGame
        : HomeEditStrings.noneForGames,
  );
}

/// The name of [type] in a list to pick from, with the reason when it can't
/// be.
String homePictureChoice(GamePicture type, FoundPictures pictures) =>
    pictures.found.contains(type)
        ? homePictureName(type)
        : HomeEditStrings.missing(homePictureName(type), pictures.none);

/// One section of Home without its title. Given a height (the grid of a wide
/// window) it fills it: more covers, lines or badges where there is room. On a
/// phone it takes the height it needs.
class HomeSectionBody extends StatelessWidget {
  final HomeSection section;
  final HomeContent content;

  /// The layout it is in: a game shown large isn't repeated in a row.
  final HomeLayout layout;
  final HomeActions actions;

  /// Sits in a large picture's corner.
  final Widget? corner;

  /// In the editor, where a picture that can't be shown says so.
  final bool editing;

  const HomeSectionBody({
    super.key,
    required this.section,
    required this.content,
    required this.layout,
    required this.actions,
    this.corner,
    this.editing = false,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          if (!c.hasBoundedHeight) return _body(context, null);
          if (c.maxWidth <= 0 || c.maxHeight <= 0) {
            return const SizedBox.shrink();
          }
          // A narrow window makes the columns narrower than the design can
          // be laid out in. It is then drawn at its smallest and shrunk, so
          // nothing is cut off.
          final least = _least(context);
          final scale = math.min(1.0,
              math.min(c.maxWidth / least.width, c.maxHeight / least.height));
          final box = Size(c.maxWidth / scale, c.maxHeight / scale);
          final body =
              SizedBox.fromSize(size: box, child: _body(context, box));
          return scale == 1 ? body : FittedBox(child: body);
        },
      );

  /// The smallest box its design can be laid out in, in pixels.
  Size _least(BuildContext context) {
    final text = MediaQuery.textScalerOf(context).scale(1);
    return switch (section.design) {
      // As wide as the two buttons side by side.
      // Surprise me has a third button, an icon where it is narrow.
      HomeDesign.banner => (section.large
              ? Size(292 + 76 * text, 120 + 94 * text)
              : Size(260 + 76 * text, 88 + 76 * text)) +
          Offset(section.surprise ? 52 : 0, 0),
      HomeDesign.image => const Size(24, 24),
      HomeDesign.text => const Size(90, 40),
      HomeDesign.grid => Size(
          24.0 * (section.grid?.columns ?? 1),
          32.0 * (section.grid?.rows ?? 1),
        ),
      HomeDesign.covers => const Size(56, 80),
      HomeDesign.namedCovers => Size(56, 88 + 20 * text),
      HomeDesign.icons => Size(60, 70 + 33 * text),
      HomeDesign.stack => const Size(110, 108),
      HomeDesign.list => section.kind == HomeKind.unlocks ||
              section.kind == HomeKind.sessions
          ? Size(150, 24 + 56 * text)
          : Size(150, 20 + math.max(44, 38 * text)),
      HomeDesign.badges => Size(110, 84 + 18 * text),
      HomeDesign.pictures => Size(76, 56 + 36 * text),
      HomeDesign.tiles => Size(
          56.0 * homeNumberColumns(section.rect.w),
          48.0 * (4 ~/ homeNumberColumns(section.rect.w)) - 12,
        ),
    };
  }

  /// [box] is the room it fills, null on a phone.
  Widget _body(BuildContext context, Size? box) {
    switch (section.kind) {
      case HomeKind.systems:
        return _Systems(
            systems: content.systems, onTap: actions.onSystem, box: box);
      case HomeKind.numbers:
        return _Numbers(
          content: content,
          columns: box == null ? null : homeNumberColumns(section.rect.w),
        );
      case HomeKind.unlocks:
        final badges = section.design == HomeDesign.badges;
        return UnlockHistory(
          showTitle: false,
          badges: badges,
          fillHeight: box != null,
          limit: badges || box != null ? null : 5,
        );
      case HomeKind.picture when section.image != null:
        return _OwnPicture(
            path: section.image!,
            fill: section.fill,
            box: box,
            editing: editing);
      case HomeKind.text when section.text != null:
        return _OwnText(text: section.text!, box: box);
      case HomeKind.sessions when content.sessions.isNotEmpty:
        return _Sessions(
            sessions: content.sessions,
            actions: actions,
            picture: section.picture,
            box: box);
      default:
    }
    final games = content.gamesOf(section, layout);
    if (games.isEmpty) {
      return HomeNote(
        switch (section.kind) {
          HomeKind.game => HomeEditStrings.gone(section.game?.title ?? ''),
          HomeKind.gameGrid => HomeEditStrings.gridEmpty,
          HomeKind.mostPlayed || HomeKind.sessions => HomeEditStrings.startFirst,
          HomeKind.jumpBackIn when !content.dashboard.hasContent =>
            HomeEditStrings.startFirst,
          HomeKind.recentlyAdded => HomeEditStrings.scanFirst,
          _ => HomeEditStrings.noMatch,
        },
        height: box == null ? CouchHero.naturalHeight : null,
      );
    }
    final picture = section.picture;
    // How often it was started, where the row is about that.
    final now = DateTime.now();
    final note = switch (section.kind) {
      HomeKind.mostPlayed => (RomResult rom) =>
          HomeEditStrings.started(content.startsOf(rom)),
      HomeKind.recentlyAdded => (RomResult rom) {
          final when = dayName(rom.added!, now);
          return HomeEditStrings.addedWhen(when,
              on: when != HomeEditStrings.today &&
                  when != HomeEditStrings.yesterday);
        },
      _ => null,
    };
    return switch (section.design) {
      HomeDesign.banner when section.surprise => _Surprise(
          games: games,
          hero: (rom, another) => _hero(context, rom, box, another),
        ),
      HomeDesign.banner => _hero(context, games.first, box),
      HomeDesign.grid => _GameGrid(
          grid: section.grid!,
          cells: content.cellsOf(section),
          actions: actions,
          picture: picture,
          box: box,
        ),
      HomeDesign.icons => _Icons(
          games: games,
          actions: actions,
          box: box,
          picture: picture,
          note: note),
      HomeDesign.stack => _Stack(
          games: games,
          actions: actions,
          playlist: content.playlistOf(section),
          height: box?.height ?? CouchHero.naturalHeight,
          picture: picture,
        ),
      HomeDesign.list => _GameList(
          games: games,
          actions: actions,
          box: box,
          picture: picture,
          note: note),
      _ => _Covers(
          games: games,
          actions: actions,
          names: section.design == HomeDesign.namedCovers,
          box: box,
          picture: picture,
          note: note,
        ),
    };
  }

  Widget _hero(BuildContext context, RomResult rom, Size? box,
      [VoidCallback? onAnother]) {
    final big = section.large;
    final suggested = section.kind == HomeKind.closestToBeat ||
        section.kind == HomeKind.closestToMastery;
    final last = content.lastPlayedOf(rom);
    return CouchHero(
      rom: rom,
      title: null,
      big: big,
      height: box?.height ?? (big ? 300 : CouchHero.naturalHeight),
      showProgress: section.showProgress,
      showButtons: section.showButtons,
      picture: section.picture,
      onAnother: onAnother,
      // A game only known from being started here has no achievement date.
      line: section.kind == HomeKind.jumpBackIn && last != null
          ? (last == rom.lastPlayed
              ? HomeEditStrings.lastAchievement
              : HomeEditStrings.lastPlayed)(
              rom.consoleName ?? '', dayName(last, DateTime.now()))
          : null,
      corner: corner,
      onPlay: () => actions.onPlay(rom),
      onDetails: () => actions.onDetails(rom),
      onIgnore: suggested ? () => actions.onIgnore(rom) : null,
    );
  }
}

/// "today", "yesterday", or the date.
String dayName(DateTime date, DateTime now) {
  final d = date.toLocal();
  final days = DateTime.utc(now.year, now.month, now.day)
      .difference(DateTime.utc(d.year, d.month, d.day))
      .inDays;
  return switch (days) {
    0 => HomeEditStrings.today,
    1 => HomeEditStrings.yesterday,
    _ => HomeEditStrings.on(d, year: d.year != now.year),
  };
}

/// A card with a line of text where there is nothing to draw. It fills the
/// room it is given unless it has a [height] of its own.
class HomeNote extends StatelessWidget {
  final String text;
  final double? height;
  const HomeNote(this.text, {super.key, this.height});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ui.surface,
        border: Border.all(color: ui.hairline),
        borderRadius: ui.roundLg,
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        overflow: TextOverflow.fade,
        style: ui.body.copyWith(color: ui.muted),
      ),
    );
  }
}

/// Equal tiles with a picture [shape] wide for its height. In a [box] it
/// fills it: as many lines as are near [ideal] tall, and as many tiles in a
/// line as keep that shape. On a phone they slide sideways in one line,
/// [phoneWidth] wide.
class _TileGrid extends StatelessWidget {
  final int count;
  final Size? box;
  final double shape;
  final double ideal;

  /// The height of what stands under the picture.
  final double under;
  final double phoneWidth;
  final Widget Function(int i) tile;

  const _TileGrid({
    required this.count,
    required this.box,
    required this.shape,
    required this.ideal,
    this.under = 0,
    required this.phoneWidth,
    required this.tile,
  });

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final box = this.box;
    if (box == null) {
      return SizedBox(
        height: phoneWidth / shape + under,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(width: _gap),
          itemBuilder: (_, i) => SizedBox(width: phoneWidth, child: tile(i)),
        ),
      );
    }
    final lines =
        math.max(1, ((box.height + _gap) / (ideal + under + _gap)).round());
    final height = (box.height - _gap * (lines - 1)) / lines;
    final across = math.max(
        1,
        ((box.width + _gap) / (math.max(8, height - under) * shape + _gap))
            .round());
    final width = (box.width - _gap * (across - 1)) / across;
    return Column(
      children: [
        for (var line = 0; line < lines; line++) ...[
          if (line > 0) const SizedBox(height: _gap),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = line * across;
                    i < math.min(count, (line + 1) * across);
                    i++) ...[
                  if (i > line * across) const SizedBox(width: _gap),
                  SizedBox(width: width, child: tile(i)),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Covers extends StatelessWidget {
  final List<RomResult> games;
  final HomeActions actions;
  final bool names;
  final Size? box;
  final GamePicture? picture;
  final String Function(RomResult)? note;

  const _Covers({
    required this.games,
    required this.actions,
    required this.names,
    required this.box,
    this.picture,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final text = MediaQuery.textScalerOf(context);
    final line = text.scale(20);
    final noted = text.scale(18);
    return _TileGrid(
      count: games.length,
      box: box,
      shape: names ? 1 / 1.5 : 1 / 1.37,
      ideal: 178,
      under: names ? 8 + line + (note == null ? 0 : noted) : 0,
      phoneWidth: 92,
      tile: (i) => _GameTap(
        rom: games[i],
        actions: actions,
        child: names
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: HomeCover(rom: games[i], picture: picture)),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: line,
                    child: MarqueeText(_name(games[i]),
                        style: ui.body.copyWith(height: 20 / 14)),
                  ),
                  if (note case final note?)
                    SizedBox(
                      height: noted,
                      child: Text(note(games[i]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                              fontSize: 13, height: 18 / 13, color: ui.muted)),
                    ),
                ],
              )
            : HomeCover(rom: games[i], named: true, picture: picture),
      ),
    );
  }
}

/// Icons with the name, the system and the progress under each, as many lines
/// of them as fit.
class _Icons extends StatelessWidget {
  final List<RomResult> games;
  final HomeActions actions;

  /// Null on a phone, where they slide sideways in one line.
  final Size? box;
  final GamePicture? picture;
  final String Function(RomResult)? note;

  const _Icons({
    required this.games,
    required this.actions,
    required this.box,
    this.picture,
    this.note,
  });

  Widget _tile(RomResult rom, [double size = HomeTile.naturalSize]) => HomeTile(
        rom: rom,
        size: size,
        store: actions.store,
        onOpen: () => actions.onOpen(rom),
        picture: picture,
        line: note?.call(rom),
      );

  @override
  Widget build(BuildContext context) {
    const gap = HomeShelf.gap;
    final under = HomeTile.under(context);
    final box = this.box;
    if (box == null) {
      return SizedBox(
        height: HomeTile.naturalSize + under,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: games.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, i) => _tile(games[i]),
        ),
      );
    }
    var across = HomeShelf.tilesFor(box.width);
    var size = (box.width - gap * (across - 1)) / across;
    // One line of them always fits: smaller icons before a cut-off name.
    if (size + under > box.height) {
      size = math.max(16, box.height - under);
      across = HomeShelf.tilesFor(box.width, size);
    }
    final lines =
        math.max(1, ((box.height + gap) / (size + under + gap)).floor());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var line = 0; line < lines; line++) ...[
          if (line > 0) const SizedBox(height: gap),
          SizedBox(
            height: size + under,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = line * across;
                    i < math.min(games.length, (line + 1) * across);
                    i++) ...[
                  if (i > line * across) const SizedBox(width: gap),
                  _tile(games[i], size),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

String _name(RomResult rom) => listingTitle(rom.gameTitle, rom.fileName);

/// Opens the game on a click and its menu on a right-click or long press.
class _GameTap extends StatelessWidget {
  final RomResult rom;
  final HomeActions actions;
  final Widget child;

  const _GameTap(
      {required this.rom, required this.actions, required this.child});

  @override
  Widget build(BuildContext context) {
    void menu(Offset at) =>
        RomActions(rom: rom, store: actions.store).showContextMenu(context, at);
    return Semantics(
      button: true,
      label: _name(rom),
      excludeSemantics: true,
      child: UiFocusable(
        onPressed: () => actions.onOpen(rom),
        borderRadius: context.ui.roundMd,
        flourish: FocusFlourish.none,
        showShadow: false,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => actions.onOpen(rom),
          onSecondaryTapDown: (d) => menu(d.globalPosition),
          onLongPressStart: (d) => menu(d.globalPosition),
          child: child,
        ),
      ),
    );
  }
}

/// The game's box filling this space; without one, its icon at its own size
/// on a plain card, with the name when nothing else on the tile says it
/// ([named]).
class HomeCover extends StatelessWidget {
  final RomResult rom;
  final bool named;

  /// The type of picture to show where the game has one. Cut-out shapes
  /// (a cartridge, a logo) stand whole on nothing.
  final GamePicture? picture;

  /// Shows any picture whole, never filling the space with a part of it.
  final bool whole;

  /// Fills the space with any picture that is not a cut-out shape.
  final bool fill;

  const HomeCover({
    super.key,
    required this.rom,
    this.named = false,
    this.picture,
    this.whole = false,
    this.fill = false,
  });

  ScrapedGame? get _scraped => ScrapedStore.instance.get(rom.filePath);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return ClipRRect(
      borderRadius: ui.roundMd,
      child: ListenableBuilder(
        listenable: gamePictureChanges,
        builder: (_, _) {
          // Box art is what a cover shows anyway, the user's own pick first.
          final typed = switch (picture) {
            null || GamePicture.boxArt => const <ArtSource>[],
            final type => artOfType(type, rom, _scraped),
          };
          final bare = whole || (typed.isNotEmpty && picture!.whole);
          return CoverArt(
            pictures: [
              for (final art in [...typed, ...boxArtOf(rom, _scraped)])
                art.file != null
                    ? ResizeImage(FileImage(File(art.file!)), width: 400)
                    : CachedNetworkImageProvider(raImageUrl(art.raPath!),
                        cacheManager: raCacheManager, headers: raHeaders),
            ],
            whole: bare,
            fill: fill,
            fallback: LayoutBuilder(
              builder: (context, c) => ColoredBox(
                color: ui.surfaceAlt,
                child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: SizedBox.square(
                        dimension: math.min(c.maxWidth * 0.62, 96),
                        child: ClipRRect(
                          borderRadius: ui.roundSm,
                          child: RomThumb(rom: rom, size: null),
                        ),
                      ),
                    ),
                    if (named && c.maxHeight > 110 && c.maxWidth > 40) ...[
                      const SizedBox(height: 8),
                      Text(
                        _name(rom),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: ui.body.copyWith(fontSize: 12, height: 16 / 12),
                      ),
                    ],
                  ],
                ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Covers laid over each other on a card, as many as fit, and the whole
/// playlist one click away.
class _Stack extends StatelessWidget {
  final List<RomResult> games;
  final HomeActions actions;
  final Playlist? playlist;

  final double height;
  final GamePicture? picture;

  const _Stack({
    required this.games,
    required this.actions,
    required this.playlist,
    required this.height,
    this.picture,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      height: height,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: ui.surface,
        border: Border.all(color: ui.hairline),
        borderRadius: ui.roundLg,
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          // The covers are as tall as the card, each showing most of itself.
          final wide = math.min(c.maxHeight * 0.683, c.maxWidth);
          final step = wide * 0.714;
          // See all only where it leaves room for a cover.
          final pl = c.maxWidth >= wide + 130 ? playlist : null;
          final room = c.maxWidth - (pl == null ? 0 : 130);
          final shown = games
              .take(math.max(1, ((room - wide) / step).floor() + 1))
              .toList();
          return Row(
            children: [
              SizedBox(
                width: wide + step * (shown.length - 1),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final (i, rom) in shown.indexed)
                      Positioned(
                        left: i * step,
                        top: 0,
                        bottom: 0,
                        width: wide,
                        child: _GameTap(
                          rom: rom,
                          actions: actions,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: ui.roundMd,
                              boxShadow: [
                                BoxShadow(
                                  color: kScrim.withValues(alpha: 0.4),
                                  blurRadius: 10,
                                  offset: const Offset(-2, 2),
                                ),
                              ],
                            ),
                            child: HomeCover(
                                rom: rom,
                                named: true,
                                picture: picture,
                                fill: true),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (pl != null) ...[
                const SizedBox(width: 20),
                Expanded(
                  child: UiFocusable(
                    onPressed: () => actions.onPlaylist(pl),
                    borderRadius: ui.roundMd,
                    flourish: FocusFlourish.none,
                    showShadow: false,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => actions.onPlaylist(pl),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            HomeEditStrings.games(games.length),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.body.copyWith(
                                fontSize: 16,
                                height: 22 / 16,
                                fontWeight: FontWeight.w600),
                          ),
                          Text(
                            HomeEditStrings.seeAll,
                            style: ui.body.copyWith(
                                height: 20 / 14,
                                fontWeight: FontWeight.w500,
                                color: ui.primary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// A line for each game with its progress: as many as fit the [box], the
/// first four on a phone.
class _GameList extends StatelessWidget {
  final List<RomResult> games;
  final HomeActions actions;
  final Size? box;
  final GamePicture? picture;
  final String Function(RomResult)? note;
  const _GameList({
    required this.games,
    required this.actions,
    this.box,
    this.picture,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    // The icon or the two lines of text, whichever is taller.
    final line =
        16.0 + math.max(44, MediaQuery.textScalerOf(context).scale(38));
    final shown = games
        .take(box == null
            ? 4
            : math.max(1, ((box!.height - 1) / (line + 1)).floor()))
        .toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.topCenter,
      decoration: BoxDecoration(
        color: ui.surface,
        border: Border.all(color: ui.hairline),
        borderRadius: ui.roundLg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, rom) in shown.indexed) ...[
            if (i > 0) Container(height: 1, color: ui.hairline),
            SizedBox(
              height: line,
              child: _GameTap(
                rom: rom,
                actions: actions,
                child: _GameLine(
                    rom: rom, picture: picture, note: note?.call(rom)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GameLine extends StatelessWidget {
  final RomResult rom;
  final GamePicture? picture;

  /// Stands after the system.
  final String? note;
  const _GameLine({required this.rom, this.picture, this.note});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final total = rom.achievementCount ?? 0;
    final earned = rom.earnedAchievements ?? 0;
    return LayoutBuilder(
      builder: (context, c) => Row(
        children: [
          SizedBox.square(
            dimension: 44,
            child: ClipRRect(
                borderRadius: ui.roundSm,
                child: RomThumb(rom: rom, size: null, picture: picture)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MarqueeText(_name(rom),
                    style: ui.body.copyWith(
                        height: 20 / 14, fontWeight: FontWeight.w600)),
                Text(
                    [?rom.consoleName, ?note].join(CommonStrings.listSep),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(
                        fontSize: 13, height: 18 / 13, color: ui.muted)),
              ],
            ),
          ),
          // A narrow line keeps the name: first the bar goes, then the count.
          if (total > 0 && c.maxWidth >= 380) ...[
            const SizedBox(width: 14),
            SizedBox(
              width: c.maxWidth * 0.345,
              child: UiProgressBar.count(earned: earned, total: total),
            ),
          ],
          if (total > 0 && c.maxWidth >= 240)
            SizedBox(
              width: 74,
              child: Text(
                CommonStrings.fraction(earned, total),
                textAlign: TextAlign.end,
                maxLines: 1,
                style: ui.mono
                    .copyWith(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

class _Systems extends StatelessWidget {
  final List<HomeSystem> systems;
  final void Function(HomeSystem) onTap;
  final Size? box;
  const _Systems({required this.systems, required this.onTap, this.box});

  @override
  Widget build(BuildContext context) {
    final text = MediaQuery.textScalerOf(context).scale(44);
    return _TileGrid(
      count: systems.length,
      box: box,
      // A phone's tile is 118 wide and as tall as its logo and two lines.
      shape: box == null ? 118 / (100 + text) : 1.1,
      ideal: 144,
      phoneWidth: 118,
      tile: (i) {
        final s = systems[i];
        return ConsoleCard(
          onTap: () => onTap(s),
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
          child: Builder(builder: (context) {
            final ui = context.ui;
            return Column(
              children: [
                Expanded(
                    child: Center(child: ConsoleLogo(consoleId: s.consoleId))),
                const SizedBox(height: 10),
                Text(s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(
                        fontSize: 13,
                        height: 18 / 13,
                        fontWeight: FontWeight.w600)),
                Text(HomeEditStrings.games(s.games),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(
                        fontSize: 13, height: 18 / 13, color: ui.muted)),
              ],
            );
          }),
        );
      },
    );
  }
}

/// The user's numbers. On the grid [columns] of them stand side by side and
/// share the height; a phone (null) has two and two at their own height.
class _Numbers extends StatefulWidget {
  final HomeContent content;
  final int? columns;
  const _Numbers({required this.content, required this.columns});

  @override
  State<_Numbers> createState() => _NumbersState();
}

class _NumbersState extends State<_Numbers> {
  final Future<int?> _points = loadRaPoints();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final stats = widget.content.dashboard.stats;
    return FutureBuilder<int?>(
      future: _points,
      builder: (context, points) {
        final numbers = [
          (
            HomeEditStrings.numAchievements,
            HomeEditStrings.numAchievementsShort,
            groupedCount(stats.achievementsEarned),
            ui.supported
          ),
          (
            HomeEditStrings.numMastered,
            HomeEditStrings.numMasteredShort,
            groupedCount(stats.mastered),
            null
          ),
          (
            HomeEditStrings.numBeaten,
            HomeEditStrings.numBeatenShort,
            groupedCount(stats.beaten),
            null
          ),
          (
            HomeEditStrings.numPoints,
            HomeEditStrings.numPoints,
            points.data == null
                ? CommonStrings.noValue
                : groupedCount(points.data!),
            null
          ),
        ];
        const gap = 12.0;
        final columns = widget.columns;
        if (columns != null) {
          return Column(
            children: [
              for (var at = 0; at < numbers.length; at += columns) ...[
                if (at > 0) const SizedBox(height: gap),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, n)
                          in numbers.skip(at).take(columns).indexed) ...[
                        if (i > 0) const SizedBox(width: gap),
                        Expanded(
                          child: _NumberTile(
                              label: n.$1, short: n.$2, value: n.$3, color: n.$4),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        }
        return LayoutBuilder(
          builder: (context, c) {
            // A hair less, so two never wrap over a rounding error.
            final width = (c.maxWidth - gap) / 2 - 0.01;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final n in numbers)
                  DashboardStatTile(
                      value: n.$3,
                      label: n.$1,
                      color: n.$4,
                      width: width,
                      large: true),
              ],
            );
          },
        );
      },
    );
  }
}

/// One number filling its place on the grid. In a small place it shrinks and
/// takes the [short] label.
class _NumberTile extends StatelessWidget {
  final String label;
  final String short;
  final String value;
  final Color? color;

  const _NumberTile({
    required this.label,
    required this.short,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: ui.surface,
        borderRadius: ui.roundLg,
        border: Border.all(
          color: color != null
              ? Color.alphaBlend(color!.withValues(alpha: 0.4), ui.border)
              : ui.border,
          width: ui.borderWidth,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final roomy = c.maxWidth >= 190 && c.maxHeight >= 64;
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(value,
                    maxLines: 1,
                    style: ui.display.copyWith(
                        fontSize: roomy ? 34 : 28,
                        height: roomy ? 40 / 34 : 34 / 28,
                        color: color ?? ui.text)),
                Text(roomy ? label : short,
                    maxLines: 1,
                    style: ui.body.copyWith(
                        fontSize: 13, height: 18 / 13, color: ui.muted)),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The games the user put in a grid. In a [box] its rows and columns share
/// the room. On a phone it keeps its columns while a picture stays 72 wide,
/// else it wraps to fewer, in the same order and without the empty cells.
class _GameGrid extends StatelessWidget {
  final HomeGameGrid grid;
  final List<({HomeSlot? slot, RomResult? rom})> cells;
  final HomeActions actions;
  final GamePicture? picture;
  final Size? box;

  const _GameGrid({
    required this.grid,
    required this.cells,
    required this.actions,
    required this.picture,
    required this.box,
  });

  static const double _gap = 12;

  Widget _cell(({HomeSlot? slot, RomResult? rom}) cell) =>
      switch (cell.rom) {
        // An empty cell, or a game whose file is gone.
        null => const SizedBox.shrink(),
        final rom => _GameTap(
            rom: rom,
            actions: actions,
            child: HomeCover(
              rom: rom,
              named: true,
              whole: true,
              picture: cell.slot?.picture ?? picture,
            ),
          ),
      };

  Widget _lines(int columns, List<({HomeSlot? slot, RomResult? rom})> cells,
          {double? height}) =>
      Column(
        children: [
          for (var at = 0; at < cells.length; at += columns) ...[
            if (at > 0) const SizedBox(height: _gap),
            () {
              final line = Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = at; i < at + columns; i++) ...[
                    if (i > at) const SizedBox(width: _gap),
                    Expanded(
                      child: i < cells.length
                          ? _cell(cells[i])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              );
              return height == null
                  ? Expanded(child: line)
                  : SizedBox(height: height, child: line);
            }(),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (box != null) return _lines(grid.columns, cells);
    return LayoutBuilder(builder: (context, c) {
      final fit = math.max(1, ((c.maxWidth + _gap) / (72 + _gap)).floor());
      final columns = math.min(grid.columns, fit);
      final width = (c.maxWidth - _gap * (columns - 1)) / columns;
      return _lines(
        columns,
        columns == grid.columns
            ? cells
            : [
                for (final cell in cells)
                  if (cell.rom != null) cell,
              ],
        height: width * 1.37,
      );
    });
  }
}

/// The latest starts from this app, one line each: in a [box] as a list that
/// scrolls inside its card, the first five on a phone.
class _Sessions extends StatelessWidget {
  final List<({RomResult rom, DateTime at})> sessions;
  final HomeActions actions;
  final GamePicture? picture;
  final Size? box;

  const _Sessions({
    required this.sessions,
    required this.actions,
    required this.picture,
    required this.box,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final height =
        16.0 + math.max(44, MediaQuery.textScalerOf(context).scale(38));
    Widget line(int i) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (i > 0) Container(height: 1, color: ui.hairline),
            SizedBox(
              height: height,
              child: _GameTap(
                rom: sessions[i].rom,
                actions: actions,
                child: _GameLine(
                  rom: sessions[i].rom,
                  picture: picture,
                  note: HomeStrings.dayTime(sessions[i].at),
                ),
              ),
            ),
          ],
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: ui.surface,
        border: Border.all(color: ui.hairline),
        borderRadius: ui.roundLg,
      ),
      child: box == null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < math.min(5, sessions.length); i++) line(i),
              ],
            )
          : ListView.builder(
              primary: false,
              itemCount: sessions.length,
              itemBuilder: (_, i) => line(i),
            ),
    );
  }
}

/// One random game of [games] (today's to start with), and another one when
/// the user asks: only this card changes, and the last few shown stay away.
class _Surprise extends StatefulWidget {
  final List<RomResult> games;

  /// Draws the game, with what its Pick another button does; null where
  /// there is no other game.
  final Widget Function(RomResult rom, VoidCallback? another) hero;

  const _Surprise({required this.games, required this.hero});

  @override
  State<_Surprise> createState() => _SurpriseState();
}

class _SurpriseState extends State<_Surprise> {
  // The file shown, and the ones before it.
  String? _path;
  final _recent = <String>[];

  RomResult get _rom => widget.games.firstWhere((r) => r.filePath == _path,
      orElse: () => widget.games.first);

  void _another() {
    final now = _rom.filePath;
    final others = [
      for (final r in widget.games)
        if (r.filePath != now) r,
    ];
    final fresh = [
      for (final r in others)
        if (!_recent.contains(r.filePath)) r,
    ];
    final from = fresh.isEmpty ? others : fresh;
    setState(() {
      _recent.add(now);
      if (_recent.length > 5) _recent.removeAt(0);
      _path = from[math.Random().nextInt(from.length)].filePath;
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.hero(_rom, widget.games.length > 1 ? _another : null);
}

/// The user's own picture. In a [box] it fills it or stands whole in it; on a
/// phone it is as wide as the page. A file that can't be shown leaves
/// nothing, and says so while [editing].
class _OwnPicture extends StatelessWidget {
  final String path;
  final bool fill;
  final Size? box;
  final bool editing;

  const _OwnPicture({
    required this.path,
    required this.fill,
    required this.box,
    required this.editing,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          final height = box?.height ?? (fill ? 200.0 : null);
          return ClipRRect(
            borderRadius: context.ui.roundLg,
            child: Image.file(
              File(path),
              width: c.maxWidth,
              height: height,
              fit: fill ? BoxFit.cover : BoxFit.contain,
              // No more pixels than it is drawn with.
              cacheWidth: (math.max(c.maxWidth, height ?? 0) *
                      MediaQuery.devicePixelRatioOf(context))
                  .round(),
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => editing
                  ? HomeNote(HomeEditStrings.pictureGone,
                      height: box == null ? 120 : null)
                  : const SizedBox.shrink(),
            ),
          );
        },
      );
}

/// What the user wrote. In a [box] a text that is too long scrolls.
class _OwnText extends StatelessWidget {
  final HomeText text;
  final Size? box;
  const _OwnText({required this.text, required this.box});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final size = switch (text.size) {
      HomeTextSize.small => 13.0,
      HomeTextSize.medium => 15.0,
      HomeTextSize.large => 20.0,
    };
    final words = SizedBox(
      width: double.infinity,
      child: Text(
        text.body,
        textAlign: text.centred ? TextAlign.center : TextAlign.start,
        style: ui.body.copyWith(fontSize: size, height: 1.45),
      ),
    );
    final pad = EdgeInsets.all(text.card ? 16 : 0);
    return Container(
      clipBehavior: text.card ? Clip.antiAlias : Clip.none,
      decoration: text.card
          ? BoxDecoration(
              color: ui.surface,
              border: Border.all(color: ui.hairline),
              borderRadius: ui.roundLg,
            )
          : null,
      child: box == null
          ? Padding(padding: pad, child: words)
          : SingleChildScrollView(primary: false, padding: pad, child: words),
    );
  }
}
