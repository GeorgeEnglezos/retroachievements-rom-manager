import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../models/rom_result.dart';
import '../../models/scraped_game.dart';
import '../../strings.dart';
import '../atomic_write.dart';
import '../disc_grouping.dart';
import '../game_lookup.dart';
import '../library.dart';
import '../log_service.dart';
import '../rom_name.dart';
import '../scan_run.dart';
import '../switch_grouping.dart';
import 'artwork_site.dart';
import 'rom_path_key.dart';
import 'scraped_store.dart';
import 'screenscraper.dart';
import 'thegamesdb.dart';

/// A game in the library with no cover: one entry of the listing, so a
/// multi-disc set or a Switch title with its updates is looked up once.
class MissingArt {
  /// What to look it up as.
  final String title;
  final int consoleId;
  final List<String> romPaths;

  /// Every site that can be asked now was asked before and had no cover.
  final bool tried;

  /// The user was offered this download after a scan before.
  final bool offered;

  const MissingArt({
    required this.title,
    required this.consoleId,
    required this.romPaths,
    this.tried = false,
    this.offered = false,
  });
}

/// How a download ended.
class DownloadResult {
  final int covers;
  final int notFound;

  /// Games some site was not asked about.
  final int left;

  /// [ArtworkSite.id] -> why it stopped answering before the end.
  final Map<String, LookupStop> stops;

  const DownloadResult({
    required this.covers,
    required this.notFound,
    required this.left,
    this.stops = const {},
  });
}

/// Finds the games with no cover and downloads what the sites have for
/// them: ScreenScraper first once the user is signed in, then TheGamesDB.
/// Pictures, and which games were asked for, live in `data/thegamesdb`.
class ArtworkDownloads {
  ArtworkDownloads({
    this._baseDir,
    Library? library,
    ScrapedStore? store,
    ScreenScraper? screenScraper,
    TheGamesDb? theGamesDb,
  })  : _library = library ?? Library.instance,
        _store = store ?? ScrapedStore.instance,
        screenScraper = screenScraper ?? ScreenScraper(),
        theGamesDb = theGamesDb ?? TheGamesDb();

  static final ArtworkDownloads instance = ArtworkDownloads();

  /// The folder everything here is kept in, under the app's support folder.
  static final folder = p.join('data', 'thegamesdb');

  final Directory? _baseDir;
  final Library _library;
  final ScrapedStore _store;
  final ScreenScraper screenScraper;
  final TheGamesDb theGamesDb;

  /// The sites in use, in the order they are asked.
  List<ArtworkSite> get _sites =>
      [if (screenScraper.ready) screenScraper, theGamesDb];

  /// Whether a download could find anything now.
  bool get canDownload => _sites.any((s) => s.canAsk);

  /// Learns how many lookups are left where that isn't known, or was none.
  /// TheGamesDB charges one for the answer, so it is only asked when it is all
  /// there is.
  Future<void> checkLimits() async {
    await screenScraper.load();
    for (final site in _sites) {
      if (site.ready && (site.lookupsLeft ?? 0) == 0) await site.checkLimit();
      if (site.canAsk) break;
    }
  }

  /// Site id -> the ROM keys it had no cover for, and those the user was
  /// offered.
  final _tried = <String, Set<String>>{};
  final _offered = <String>{};
  bool _loaded = false;

  Future<File> _file(String name) async {
    final base = _baseDir ?? await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, folder));
    await dir.create(recursive: true);
    return File(p.join(dir.path, name));
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file('games.json');
      if (!await f.exists()) return;
      final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      // A plain list is from before there was a second site.
      final tried = json['tried'];
      final bySite = tried is List
          ? {TheGamesDb.siteId: tried}
          : tried as Map<String, dynamic>;
      for (final e in bySite.entries) {
        _tried[e.key] = {...(e.value as List).cast<String>()};
      }
      _offered.addAll((json['offered'] as List).cast<String>());
    } catch (e) {
      LogService.error('ArtworkDownloads', 'load failed', err: e);
    }
  }

  Future<void> _save() async {
    try {
      await writeAtomic(
        await _file('games.json'),
        jsonEncode({
          'tried': {for (final e in _tried.entries) e.key: [...e.value]},
          'offered': [..._offered],
        }),
      );
    } catch (e) {
      LogService.error('ArtworkDownloads', 'write failed', err: e);
    }
  }

  /// Forgets everything in memory. The files are the data wipe's to delete.
  void clear() {
    _tried.clear();
    _offered.clear();
    _loaded = false;
  }

  /// The visible games whose listing shows no cover, on the consoles
  /// the sites in use cover.
  Future<List<MissingArt>> missing() async {
    await _load();
    await _store.load();
    await screenScraper.load();
    final out = <MissingArt>[];
    for (final system in await _library.summaries()) {
      final consoleId = system.consoleId;
      final sites = [
        for (final s in _sites)
          if (s.consoles.containsKey(consoleId)) s,
      ];
      if (sites.isEmpty) continue;
      final roms = [
        for (final g in await _library.gamesFor(system.systemPath))
          romFromEntry(g, consoleId: consoleId),
      ];
      for (final group in groupDiscs(roms)) {
        final rom = group.representative;
        if (_hasCover(rom)) continue;
        final key = romPathKey(rom.filePath);
        out.add(MissingArt(
          title: group.switchTitle
              ? switchTitleName([for (final d in group.discs) d.fileName])
              : lookupTitle(rom.fileName),
          consoleId: consoleId!,
          romPaths: [for (final d in group.discs) d.filePath],
          tried: sites.every((s) => _hasTried(s, key)),
          offered: _offered.contains(key),
        ));
      }
    }
    return out;
  }

  bool _hasTried(ArtworkSite site, String key) =>
      _tried[site.id]?.contains(key) ?? false;

  /// Whether a listing has a picture to show, as RomThumb decides it.
  bool _hasCover(RomResult rom) =>
      (rom.status == RomStatus.supported &&
          (rom.thumbArt ?? rom.boxArt) != null) ||
      _store.get(rom.filePath)?.thumbPath != null;

  /// Remembers that the user was asked about [games], so the next scan only
  /// asks about new ones.
  Future<void> markOffered(Iterable<MissingArt> games) async {
    await _load();
    _offered.addAll([for (final g in games) ..._keys(g)]);
    await _save();
  }

  static Iterable<String> _keys(MissingArt game) =>
      game.romPaths.map(romPathKey);

  /// Downloads covers and details for [games], showing progress in the scan
  /// bar, which can stop it. What arrived before a stop is kept. A site that
  /// stops answering leaves the rest to the next one.
  Future<DownloadResult> download(List<MissingArt> games) async {
    await _load();
    await screenScraper.load();
    final sites = _sites;
    final run = ScanRun()
      ..start(total: games.length, title: ArtworkStrings.downloading);
    var covers = 0, notFound = 0, done = 0;
    final stops = <String, LookupStop>{};
    var fresh = <String, List<ScrapedGame>>{};
    // A game and its update or second copy share a title, and one lookup.
    final answers = <(String, String, int), OnlineGame?>{};
    Future<void> keep() async {
      if (fresh.isNotEmpty) await _store.putAll(fresh);
      fresh = {};
      await _save();
    }

    /// Whether [site] had a cover for [game].
    Future<bool> from(ArtworkSite site, MissingArt game) async {
      final ask = (site.id, titleKey(game.title), game.consoleId);
      if (!answers.containsKey(ask)) {
        answers[ask] = await site.find(game.title, game.consoleId);
      }
      final found = answers[ask];
      String? picture;
      if (found?.cover case final cover?) {
        final bytes = await site.cover(cover.url);
        if (bytes != null) {
          final f = await _file(cover.file);
          await f.writeAsBytes(bytes, flush: true);
          picture = f.path;
        }
      }
      if (found != null) {
        (fresh[site.id] ??= []).addAll([
          for (final path in game.romPaths)
            found.details
                .copyWith(romPath: path, images: {'boxart': ?picture}),
        ]);
      }
      return picture != null;
    }

    try {
      for (final game in games) {
        if (run.cancelled || sites.every((s) => stops.containsKey(s.id))) break;
        run.relabel(game.title);
        final keys = _keys(game);
        var got = false, skipped = false;
        for (final site in sites) {
          if (!site.consoles.containsKey(game.consoleId)) continue;
          // Not again, unless every site has been and the user retries.
          if (!game.tried && keys.every((k) => _hasTried(site, k))) continue;
          if (stops.containsKey(site.id)) {
            skipped = true;
            continue;
          }
          try {
            got = await from(site, game);
          } on LookupStopped catch (e) {
            stops[site.id] = e.reason;
            skipped = true;
            continue;
          }
          final tried = _tried[site.id] ??= {};
          got ? tried.removeAll(keys) : tried.addAll(keys);
          if (got) break;
        }
        if (got) covers++;
        if (!got && !skipped) notFound++;
        run.tick();
        // The store writes its whole file, so not after every game.
        if (++done % 20 == 0) await keep();
      }
    } on FileSystemException catch (e) {
      LogService.error('ArtworkDownloads', 'cannot save a cover', err: e);
    } finally {
      await keep();
      run.stop();
    }
    return DownloadResult(
      covers: covers,
      notFound: notFound,
      left: games.length - covers - notFound,
      stops: stops,
    );
  }
}
