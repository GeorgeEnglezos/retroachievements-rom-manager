import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/rom_result.dart';
import '../models/scraped_game.dart';
import 'pref_keys.dart';

/// A picture a game's shortcut can use as its icon. The names are saved: never
/// change them.
enum ShortcutArt {
  retroAchievements([]),
  media(['support', 'media']),
  cover(['boxart']),
  screenshot(['screenshot', 'title']),
  logo(['marquee', 'wheel']),
  fanArt(['fanart']);

  /// Its keys in [ScrapedGame.images], the best first.
  final List<String> images;
  const ShortcutArt(this.images);
}

/// A picture on disk or one of RetroAchievements' own; never both.
typedef ArtSource = ({String? file, String? raPath});

/// The order in which a shortcut tries a game's pictures. Settings writes it.
final shortcutArtListenable = ShortcutArtOrder();

class ShortcutArtOrder extends ValueNotifier<List<ShortcutArt>> {
  ShortcutArtOrder() : super(ShortcutArt.values);

  /// Reads the saved order. Call once at startup.
  Future<void> init() async {
    final saved = (await SharedPreferences.getInstance())
            .getStringList(PrefKeys.shortcutArtOrder) ??
        const [];
    final names = ShortcutArt.values.asNameMap();
    // A kind added since the order was saved goes last.
    value = {for (final n in saved) ?names[n], ...ShortcutArt.values}.toList();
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

/// Every picture [rom] has for a shortcut icon, the best first: the cover the
/// user picked, then [order], then whatever else was imported.
List<ArtSource> shortcutArt(
    RomResult rom, ScrapedGame? scraped, List<ShortcutArt> order) {
  final images = scraped?.images ?? const <String, String>{};
  final files = {?scraped?.chosenCover};
  final out = <ArtSource>[for (final f in files) (file: f, raPath: null)];
  for (final art in order) {
    for (final key in art.images) {
      final file = images[key];
      if (file != null && files.add(file)) out.add((file: file, raPath: null));
    }
    for (final path in switch (art) {
      ShortcutArt.retroAchievements => [rom.thumbArt],
      ShortcutArt.cover => [rom.boxArt],
      ShortcutArt.screenshot => [rom.imageIngame, rom.imageTitle],
      _ => const <String?>[],
    }) {
      if (path != null) out.add((file: null, raPath: path));
    }
  }
  for (final e in images.entries) {
    if (e.key != 'video' && files.add(e.value)) {
      out.add((file: e.value, raPath: null));
    }
  }
  return out;
}
