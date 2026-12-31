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
import 'rom_path_key.dart';
import 'scraped_store.dart';
import 'thegamesdb.dart';

/// A game in the library with no cover: one entry of the listing, so a
/// multi-disc set or a Switch title with its updates is looked up once.
class MissingArt {
  /// What to look it up as.
  final String title;
  final int consoleId;
  final List<String> romPaths;

  /// TheGamesDB was asked before and had no cover for it.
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

/// How a download ended. [stop] is null when it got through every game or the
/// user stopped it.
class DownloadResult {
  final int covers;
  final int notFound;

  /// Games not reached, or whose cover would not download.
  final int left;
  final LookupStop? stop;

  const DownloadResult({
    required this.covers,
    required this.notFound,
    required this.left,
    this.stop,
  });
}

/// Finds the games with no cover and downloads what TheGamesDB has for them.
/// Pictures, and which games were asked for, live in `data/thegamesdb`.
class ArtworkDownloads {
  ArtworkDownloads({
    this._baseDir,
    Library? library,
    ScrapedStore? store,
    TheGamesDb? source,
  })  : _library = library ?? Library.instance,
        _store = store ?? ScrapedStore.instance,
        source = source ?? TheGamesDb();

  static final ArtworkDownloads instance = ArtworkDownloads();

  /// The folder everything here is kept in, under the app's support folder.
  static final folder = p.join('data', 'thegamesdb');

  final Directory? _baseDir;
  final Library _library;
  final ScrapedStore _store;
  final TheGamesDb source;

  /// ROM keys TheGamesDB had no cover for, and those the user was offered.
  final _tried = <String>{};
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
      _tried.addAll((json['tried'] as List).cast<String>());
      _offered.addAll((json['offered'] as List).cast<String>());
    } catch (e) {
      LogService.error('ArtworkDownloads', 'load failed', err: e);
    }
  }

  Future<void> _save() async {
    try {
      await writeAtomic(
        await _file('games.json'),
        jsonEncode({'tried': [..._tried], 'offered': [..._offered]}),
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
  /// TheGamesDB covers.
  Future<List<MissingArt>> missing() async {
    await _load();
    await _store.load();
    final out = <MissingArt>[];
    for (final system in await _library.summaries()) {
      final consoleId = system.consoleId;
      if (!TheGamesDb.platforms.containsKey(consoleId)) continue;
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
              : cleanRomName(rom.fileName),
          consoleId: consoleId!,
          romPaths: [for (final d in group.discs) d.filePath],
          tried: _tried.contains(key),
          offered: _offered.contains(key),
        ));
      }
    }
    return out;
  }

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
  /// bar, which can stop it. What arrived before a stop is kept.
  Future<DownloadResult> download(List<MissingArt> games) async {
    await _load();
    final run = ScanRun()
      ..start(total: games.length, title: ArtworkStrings.downloading);
    var covers = 0, notFound = 0, done = 0;
    LookupStop? stop;
    var fresh = <ScrapedGame>[];
    Future<void> keep() async {
      if (fresh.isNotEmpty) await _store.putAll({TheGamesDb.id: fresh});
      fresh = [];
      await _save();
    }

    try {
      for (final game in games) {
        if (run.cancelled) break;
        run.relabel(game.title);
        try {
          final found = await source.find(game.title, game.consoleId);
          String? picture;
          if (found?.cover case final url?) {
            final bytes = await source.cover(url);
            if (bytes != null) {
              final f = await _file('${found!.id}${p.url.extension(url.path)}');
              await f.writeAsBytes(bytes, flush: true);
              picture = f.path;
            }
          }
          if (found != null) {
            fresh.addAll([
              for (final path in game.romPaths)
                found.details.copyWith(
                    romPath: path, images: {'boxart': ?picture}),
            ]);
          }
          if (picture == null) {
            notFound++;
            _tried.addAll(_keys(game));
          } else {
            covers++;
            _tried.removeAll(_keys(game));
          }
          done++;
        } on LookupStopped catch (e) {
          stop = e.reason;
          break;
        } on FileSystemException catch (e) {
          LogService.error('ArtworkDownloads', 'cannot save a cover', err: e);
          break;
        }
        run.tick();
        // The store writes its whole file, so not after every game.
        if (done % 20 == 0) await keep();
      }
    } finally {
      await keep();
      run.stop();
    }
    return DownloadResult(
      covers: covers,
      notFound: notFound,
      left: games.length - done,
      stop: stop,
    );
  }
}
