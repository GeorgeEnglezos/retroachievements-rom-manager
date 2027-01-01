import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../models/scraped_game.dart';
import '../atomic_write.dart';
import '../log_service.dart';
import 'frontend.dart';
import 'rom_path_key.dart';
import 'scraper_lists.dart';
import 'screenscraper.dart';
import 'thegamesdb.dart';

/// Path-keyed store of imported and downloaded [ScrapedGame]s (one JSON file). Separate from RA
/// persistence. Keys are normalized+lowercased ROM paths so lookups survive case
/// differences. What each app said is kept apart, so importing from one never
/// loses what another had; [get] returns them combined. Pass [baseDir] in tests.
/// The saved path of a picture in `data/thegamesdb`, as Windows or any other
/// system writes it in JSON.
final _downloaded =
    RegExp(r'"[^"]*[/\\]data[/\\]+thegamesdb[/\\]+([^"/\\]+)"');

class ScrapedStore extends ChangeNotifier {
  ScrapedStore({this._baseDir});

  /// App-wide shared store; tests build their own with a [baseDir].
  static final ScrapedStore instance = ScrapedStore();

  /// The covers the user picked by hand, kept like one more app's.
  static const chosenId = 'chosen';

  /// The icons the user picked by hand, apart from the covers: taking one back
  /// leaves the other.
  static const iconId = 'icon';

  /// What a file has from another one of the same game, its update say. Comes
  /// after everything else.
  static const sharedId = 'shared';

  final Directory? _baseDir;

  /// ROM key -> [Frontend.id] -> what that app has.
  final Map<String, Map<String, ScrapedGame>> _byApp = {};

  /// ROM key -> everything known, combined.
  final Map<String, ScrapedGame> _mem = {};
  bool _loaded = false;

  Future<File> _file() async {
    final base = _baseDir ?? await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'data'));
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'scraped.json'));
  }

  /// Loads the file into memory once. Safe to call repeatedly.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (!await f.exists()) return;
      // Downloaded pictures sit beside this file, which may have come from
      // another computer in a backup.
      final text = (await f.readAsString()).replaceAllMapped(
          _downloaded,
          (m) => jsonEncode(p.join(f.parent.path, 'thegamesdb', m[1]!)));
      final data = jsonDecode(text) as Map<String, dynamic>;
      for (final e in data.entries) {
        final saved = e.value as Map<String, dynamic>;
        // Up to 0.1.0 only these lists were read, one plain game per ROM.
        final apps = saved['apps'] as Map<String, dynamic>? ??
            {const ScraperLists().id: saved};
        _byApp[e.key] = {
          for (final app in apps.entries)
            app.key: ScrapedGame.fromJson(app.value as Map<String, dynamic>),
        };
        _combine(e.key);
      }
    } catch (e) {
      LogService.error('ScrapedStore', 'load failed', err: e);
    }
    notifyListeners();
  }

  void _combine(String key) {
    final apps = _byApp[key]!;
    if (apps.isEmpty) {
      _byApp.remove(key);
      _mem.remove(key);
      return;
    }
    // Downloads come last: they only fill what the user's own apps lack.
    final order = [
      chosenId,
      iconId,
      for (final f in frontends) f.id,
      ScreenScraper.siteId,
      TheGamesDb.siteId,
    ];
    _mem[key] = [
      for (final id in order) ?apps[id],
      for (final a in apps.entries)
        if (!order.contains(a.key)) a.value,
    ].reduce((game, next) => game.filledFrom(next));
  }

  /// Imported data for a ROM path, or null. Call [load] first.
  ScrapedGame? get(String romPath) => _mem[romPathKey(romPath)];

  /// Whether any game still shows the picture at [path].
  bool uses(String path) =>
      _byApp.values.any((apps) => apps.values.any((g) => g.images.containsValue(path)));

  /// Whether every one of [games] was imported from [app] before.
  Future<bool> hasAll(String app, Iterable<ScrapedGame> games) async {
    await load();
    return games
        .every((g) => _byApp[romPathKey(g.romPath)]?.containsKey(app) ?? false);
  }

  /// Puts [g] straight into memory, for widget tests to seed the shared
  /// [instance] without touching path_provider or disk. Not for app code.
  @visibleForTesting
  void seed(ScrapedGame g) => _mem[romPathKey(g.romPath)] = g;

  /// Empties the store. Used by a data wipe, and by tests so seeds don't leak
  /// between cases. The next [load] re-reads from disk.
  void clear() {
    _byApp.clear();
    _mem.clear();
    _loaded = false;
    notifyListeners();
  }

  /// Adds what each app has ([Frontend.id] -> games) and persists. A second
  /// import from an app updates its first one, keeping what only that one had.
  Future<void> putAll(Map<String, Iterable<ScrapedGame>> byApp) async {
    await load();
    for (final MapEntry(key: app, value: games) in byApp.entries) {
      for (final g in games) {
        final key = romPathKey(g.romPath);
        final apps = _byApp[key] ??= {};
        final before = apps[app];
        apps[app] = before == null ? g : g.filledFrom(before);
        _combine(key);
      }
    }
    await _save();
  }

  /// Forgets what [app] had for [romPaths] and persists.
  Future<void> remove(String app, Iterable<String> romPaths) async {
    await load();
    for (final key in romPaths.map(romPathKey)) {
      if (_byApp[key]?.remove(app) != null) _combine(key);
    }
    await _save();
  }

  /// Hands what the ROM at [from] has to the file that replaced it.
  Future<void> move(String from, String to) async {
    await load();
    final apps = _byApp.remove(romPathKey(from));
    if (apps == null) return;
    _mem.remove(romPathKey(from));
    final key = romPathKey(to);
    _byApp[key] = {
      for (final a in apps.entries) a.key: a.value.copyWith(romPath: to),
    };
    _combine(key);
    await _save();
  }

  /// The ROMs and pictures that were in a folder are somewhere else now;
  /// [moved] gives a path's new place, or the path itself.
  Future<void> moveAll(String Function(String) moved) async {
    await load();
    final before = {..._byApp};
    _byApp.clear();
    _mem.clear();
    for (final apps in before.values) {
      for (final MapEntry(key: app, value: g) in apps.entries) {
        final path = moved(g.romPath);
        (_byApp[romPathKey(path)] ??= {})[app] = g.copyWith(
          romPath: path,
          images: g.images.map((k, v) => MapEntry(k, moved(v))),
        );
      }
    }
    _byApp.keys.toList().forEach(_combine);
    await _save();
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await writeAtomic(f,
          jsonEncode({
            for (final e in _byApp.entries)
              e.key: {
                'apps': {for (final a in e.value.entries) a.key: a.value.toJson()},
              },
          }));
    } catch (e) {
      LogService.error('ScrapedStore', 'write failed', err: e);
    }
    notifyListeners();
  }
}
