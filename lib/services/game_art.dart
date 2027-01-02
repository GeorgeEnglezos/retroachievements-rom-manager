import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/rom_result.dart';
import '../models/scraped_game.dart';
import 'pref_keys.dart';

/// A picture that can stand for a game in the app and on its shortcut. The
/// names are saved: never change them.
enum GameArt {
  retroAchievements([]),
  media(['support', 'media']),
  cover(['boxart']),
  screenshot(['screenshot', 'title']),
  logo(['marquee', 'wheel']),
  fanArt(['fanart']);

  /// Its keys in [ScrapedGame.images], the best first.
  final List<String> images;
  const GameArt(this.images);
}

/// A picture on disk or one of RetroAchievements' own; never both.
typedef ArtSource = ({String? file, String? raPath});

/// The order in which a game's pictures are tried, everywhere one is shown
/// small and for its shortcut. Settings writes it.
final gameArtListenable = GameArtOrder();

class GameArtOrder extends ValueNotifier<List<GameArt>> {
  GameArtOrder() : super(GameArt.values);

  /// Reads the saved order. Call once at startup.
  Future<void> init() async {
    final saved = (await SharedPreferences.getInstance())
            .getStringList(PrefKeys.shortcutArtOrder) ??
        const [];
    final names = GameArt.values.asNameMap();
    // A kind added since the order was saved goes last.
    value = {for (final n in saved) ?names[n], ...GameArt.values}.toList();
  }

  /// Moves the kind at [from] so that it ends up at [to], and saves.
  Future<void> move(int from, int to) async {
    final next = [...value];
    next.insert(to, next.removeAt(from));
    value = next;
    await (await SharedPreferences.getInstance()).setStringList(
        PrefKeys.shortcutArtOrder, [for (final a in next) a.name]);
  }
}

/// Every picture that can stand for [rom], the best first: the icon and the
/// cover the user picked, then [order], then whatever else was imported.
List<ArtSource> gameArt(
    RomResult rom, ScrapedGame? scraped, List<GameArt> order) {
  final images = scraped?.images ?? const <String, String>{};
  // One file can be there under two names.
  return {
    if (images[ScrapedGame.icon] case final icon?)
      icon.startsWith(ScrapedGame.raPrefix)
          ? (file: null, raPath: icon.substring(ScrapedGame.raPrefix.length))
          : (file: icon, raPath: null),
    if (scraped?.chosenCover case final chosen?) (file: chosen, raPath: null),
    for (final art in order) ..._picturesOf(art, rom, images),
    for (final e in images.entries)
      if (e.key != 'video' && e.key != ScrapedGame.icon)
        (file: e.value, raPath: null),
  }.toList();
}

/// The pictures of [rom] that suit a wide banner: a screenshot or fan art,
/// whichever comes first in [order], else its cover.
List<ArtSource> wideArt(
        RomResult rom, ScrapedGame? scraped, List<GameArt> order) =>
    [
      for (final art in [
        ...order.where((a) => a == GameArt.screenshot || a == GameArt.fanArt),
        GameArt.cover,
      ])
        ..._picturesOf(art, rom, scraped?.images ?? const {}),
    ];

/// Only the box of [rom], the best first: the one the user picked, then
/// RetroAchievements' own, then an imported one.
List<ArtSource> boxArtOf(RomResult rom, ScrapedGame? scraped) => [
      if (scraped?.chosenCover case final chosen?) (file: chosen, raPath: null),
      ..._picturesOf(GameArt.cover, rom, scraped?.images ?? const {}),
    ];

Iterable<ArtSource> _picturesOf(
    GameArt art, RomResult rom, Map<String, String> images) sync* {
  final ra = rom.status == RomStatus.supported;
  // Imported "covers" are often screenshots, so the real box goes first.
  if (art == GameArt.cover && ra && rom.boxArt != null) {
    yield (file: null, raPath: rom.boxArt);
  }
  for (final key in art.images) {
    if (images[key] case final file?) yield (file: file, raPath: null);
  }
  if (!ra) return;
  for (final path in switch (art) {
    GameArt.retroAchievements => [rom.thumbArt],
    GameArt.screenshot => [rom.imageIngame, rom.imageTitle],
    _ => const <String?>[],
  }) {
    if (path != null) yield (file: null, raPath: path);
  }
}

/// One type of picture a section of Home can be told to show for its games.
/// The names are saved: never change them.
enum GamePicture {
  boxArt,
  box3d,
  media,
  screenshot,
  titleScreen,
  logo,
  fanArt,
  icon;

  /// Cut-out shapes: shown whole, never cropped or put on a backdrop.
  bool get whole => this == box3d || this == media || this == logo;
}

/// The pictures of [rom] that are of [type], the best first. Empty when it
/// has none, and the caller shows what it would without a type.
List<ArtSource> artOfType(
    GamePicture type, RomResult rom, ScrapedGame? scraped) {
  final images = scraped?.images ?? const <String, String>{};
  final ra = rom.status == RomStatus.supported;
  List<ArtSource> of(String key, [String? raPath]) => [
        if (images[key] case final file?) (file: file, raPath: null),
        if (ra && raPath != null) (file: null, raPath: raPath),
      ];
  return switch (type) {
    GamePicture.boxArt => boxArtOf(rom, scraped),
    GamePicture.box3d => of('box3d'),
    GamePicture.media => _picturesOf(GameArt.media, rom, images).toList(),
    GamePicture.screenshot => of('screenshot', rom.imageIngame),
    GamePicture.titleScreen => of('title', rom.imageTitle),
    GamePicture.logo => _picturesOf(GameArt.logo, rom, images).toList(),
    GamePicture.fanArt => _picturesOf(GameArt.fanArt, rom, images).toList(),
    // The icon the user picked, else RetroAchievements' own.
    GamePicture.icon => [
        if (images[ScrapedGame.icon] case final icon?)
          icon.startsWith(ScrapedGame.raPrefix)
              ? (
                  file: null,
                  raPath: icon.substring(ScrapedGame.raPrefix.length)
                )
              : (file: icon, raPath: null),
        ..._picturesOf(GameArt.retroAchievements, rom, images),
      ],
  };
}

/// The types at least one of [games] has a picture of.
Set<GamePicture> availablePictures(
        Iterable<RomResult> games, ScrapedGame? Function(String path) scraped) {
  final found = <GamePicture>{};
  for (final rom in games) {
    final s = scraped(rom.filePath);
    for (final type in GamePicture.values) {
      if (!found.contains(type) && artOfType(type, rom, s).isNotEmpty) {
        found.add(type);
      }
    }
    if (found.length == GamePicture.values.length) break;
  }
  return found;
}
