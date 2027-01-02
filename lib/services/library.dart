import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../models/game_entry.dart';
import '../models/home_index.dart' show SystemSummary, SearchIndexEntry;
import '../models/system_data.dart';
import 'atomic_write.dart';
import 'file_actions.dart';
import 'home_index_builder.dart';
import 'library_folders.dart';
import 'log_service.dart';
import 'n3ds_files.dart';
import 'rom_file_lister.dart';
import 'scan_settings.dart';
import 'scraper/rom_path_key.dart';
import 'storage_history.dart';

/// Single source of truth for scanned data: all systems in memory, home grid
/// and search derived from it, one `systems/<systemId>.json` per system.
/// Pass [baseDir] in tests.
class Library extends ChangeNotifier {
  Library({this._baseDir});

  /// App-wide shared store; tests build their own with a [baseDir].
  static final Library instance = Library();

  final Directory? _baseDir;

  /// What happened to the files listed here.
  late final history = StorageHistory(baseDir: _baseDir);
  final Map<String, SystemData> _byId = {};

  // Systems whose folder is currently gone (deleted, or a drive not mounted),
  // normalized. See [refreshMissingSystems]; the derived views all hide these.
  final Set<String> _missingSystemPaths = {};
  Future<void>? _initFuture;
  Directory? _systemsDirCache;

  /// Bumped by [clear], [replaceFile] and [filesReplaced]. Screens that keep their own copy of
  /// a system (and so can't just reload on every save) compare this to spot a
  /// wipe, or a game that was trimmed or converted.
  int get replacedCount => _replacedCount;
  int _replacedCount = 0;

  // Serializes mutations so concurrent saves can't double-assign ids.
  Future<void> _writeLock = Future.value();

  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _writeLock.then((_) => action());
    _writeLock = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<Directory> _systemsDir() async {
    // Revalidated, not just cached: a data wipe (see BackupService.clearAll)
    // deletes this folder out from under us, and the next save has to
    // re-create it rather than write into a path that no longer exists.
    final cached = _systemsDirCache;
    if (cached != null && await cached.exists()) return cached;
    final base = _baseDir ?? await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'data', 'systems'));
    await dir.create(recursive: true);
    return _systemsDirCache = dir;
  }

  String _idForPath(String path) =>
      sha1.convert(utf8.encode(romPathKey(path))).toString();

  SystemData? _findByPath(String path) {
    final norm = romPathKey(path);
    for (final d in _byId.values) {
      if (romPathKey(d.systemPath) == norm) return d;
    }
    return null;
  }

  /// Loads every system file into memory once. Safe to call repeatedly and
  /// concurrently; the load body runs at most once.
  Future<void> init() => _initFuture ??= _doInit();

  Future<void> _doInit() async {
    final dir = await _systemsDir();
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        var data = SystemData.fromJson(
            jsonDecode(await f.readAsString()) as Map<String, dynamic>);
        // Migration: legacy files lack systemId, adopt the filename stem.
        if (data.systemId.isEmpty) {
          data = data.copyWith(systemId: p.basenameWithoutExtension(f.path));
          await writeAtomic(f, jsonEncode(data.toJson()));
        }
        _byId[data.systemId] = data;
      } catch (e) {
        LogService.error('Library/init', 'Failed to parse ${f.path}', err: e);
      }
    }
    // Migration: home.json is now a derived view; delete the stale duplicate.
    final home = File(p.join(dir.parent.path, 'home.json'));
    if (await home.exists()) await home.delete();
    // Not awaited: a first look at a big 3DS folder takes a moment. The lists
    // are drawn again when it is done.
    unawaited(readHeaders([
      for (final d in _byId.values)
        for (final g in d.games) g.filePath,
    ]).then((learned) {
      if (learned) notifyListeners();
    }));
  }

  /// Reads what the 3DS files among [paths] say about themselves, so an update
  /// is listed with its game. True when there was anything new.
  Future<bool> readHeaders(Iterable<String> paths) async =>
      paths.any(isN3dsFile) &&
      await readN3dsFiles(paths, (await _systemsDir()).parent);

  /// Full data for the folder at [path], or empty data if never scanned.
  Future<SystemData> load(String path) async {
    await init();
    return _findByPath(path) ??
        SystemData(
          systemId: '',
          systemPath: path,
          games: const [],
          dismissedDuplicatePairs: <String>{},
          consoleId: null,
        );
  }

  /// Writes one system file and updates memory; assigns a stable [systemId]
  /// on first save. Returns the stored data.
  Future<SystemData> save(SystemData data) async {
    await init();
    await readHeaders([for (final g in data.games) g.filePath]);
    return _locked(() async {
      var d = data;
      if (d.systemId.isEmpty) {
        d = d.copyWith(
            systemId: _findByPath(d.systemPath)?.systemId ??
                _idForPath(d.systemPath));
      }
      final before = _byId[d.systemId];
      d = await _dated(d, before);
      _byId[d.systemId] = d;
      final file =
          File(p.join((await _systemsDir()).path, '${d.systemId}.json'));
      await writeAtomic(file, jsonEncode(d.toJson()));
      await _recordChanges(before, d);
      notifyListeners();
      return d;
    });
  }

  /// [d] with the day each of its games was added, where it has none yet. A
  /// file that is new to a system that was scanned before was added now. One
  /// that was already listed (before the app kept this date), and every file
  /// of a system's first scan, gets its date on the disk instead, so that a
  /// whole library is not added today. A file that can't be read stays
  /// without one until a later scan.
  Future<SystemData> _dated(SystemData d, SystemData? before) async {
    if (d.games.every((g) => g.added != null)) return d;
    // An unplugged drive: nothing to read, and no use asking file by file.
    if (!await Directory(d.systemPath).exists()) return d;
    final known = {
      for (final g in before?.games ?? const <GameEntry>[])
        romPathKey(g.filePath): g,
    };
    final first = known.isEmpty;
    final now = DateTime.now();
    final games = <GameEntry>[];
    for (final g in d.games) {
      final was = known[romPathKey(g.filePath)];
      games.add(g.added != null
          ? g
          : g.copyWith(
              added: was?.added ??
                  (first || was != null ? await fileDate(g.filePath) : now)));
    }
    return d.copyWith(games: games);
  }

  /// Notes the files that came and went between two scans.
  Future<void> _recordChanges(SystemData? before, SystemData after) async {
    final system = after.systemPath;
    if (before == null) {
      if (after.games.isEmpty) return;
      return history.add([
        HistoryEntry(
            kind: HistoryKind.firstScan,
            systemPath: system,
            path: system,
            after: after.games.fold(0, (s, g) => s + (g.fileSize ?? 0)),
            count: after.games.length),
      ]);
    }
    final old = {for (final g in before.games) romPathKey(g.filePath): g};
    final now = {for (final g in after.games) romPathKey(g.filePath): g};
    // A file can also leave the list because the user hid it, and a list can be
    // older than a deletion, so the drive has the last word.
    final added = [
      for (final MapEntry(:key, value: g) in now.entries)
        if (!old.containsKey(key) && await File(g.filePath).exists()) g,
    ];
    final gone = [
      for (final MapEntry(:key, value: g) in old.entries)
        if (!now.containsKey(key) && !await File(g.filePath).exists()) g,
    ];
    if (gone.isNotEmpty && !await isReachable(system)) gone.clear();
    // Moved to another folder of the system.
    String file(GameEntry g) => '${g.fileName}|${g.fileSize}';
    final there = added.map(file).toSet(), left = gone.map(file).toSet();
    added.removeWhere((g) => left.contains(file(g)));
    gone.removeWhere((g) => there.contains(file(g)));
    for (final (kind, games) in [
      (HistoryKind.added, added),
      (HistoryKind.gone, gone),
    ]) {
      await history.add([
        for (final g in games)
          HistoryEntry(
              kind: kind,
              systemPath: system,
              path: g.filePath,
              md5: kind == HistoryKind.gone ? g.md5 : null,
              before: kind == HistoryKind.gone ? g.fileSize ?? 0 : 0,
              after: kind == HistoryKind.added ? g.fileSize ?? 0 : 0),
      ]);
    }
  }

  /// The scanned system folder the file at [path] is in, or null.
  Future<String?> systemOf(String path) async {
    await init();
    return _byId.values
        .where((d) => p.isWithin(d.systemPath, path))
        .firstOrNull
        ?.systemPath;
  }

  /// Lists [files] (path to size) again, which were put back in [systemPath].
  Future<void> addFiles(String systemPath, Map<String, int> files) async {
    await init();
    return _locked(() async {
      final d = _findByPath(systemPath);
      if (d == null) return;
      final known = {for (final g in d.games) romPathKey(g.filePath)};
      final nd = d.copyWith(games: [
        ...d.games,
        for (final f in files.entries)
          if (!known.contains(romPathKey(f.key)))
            GameEntry.unscanned(f.key,
                fileSize: f.value, added: DateTime.now()),
      ]);
      _byId[nd.systemId] = nd;
      await writeAtomic(
          File(p.join((await _systemsDir()).path, '${nd.systemId}.json')),
          jsonEncode(nd.toJson()));
      notifyListeners();
    });
  }

  /// [deleteRom] for every file of one listing row (a multi-disc set or a
  /// Switch title is several). True when at least one file is gone.
  Future<bool> deleteRoms(List<String> paths) async {
    var any = false;
    final run = '${DateTime.now().microsecondsSinceEpoch}';
    for (final path in paths) {
      if (await deleteRom(path, run: run)) any = true;
    }
    return any;
  }

  /// Recycles the ROM file at [path] and, once it's gone, drops its entry
  /// from the owning system file, so derived views (home, search, cleanup)
  /// don't resurrect a deleted game. True when the file no longer exists.
  /// [recycle] is injectable for tests only.
  Future<bool> deleteRom(String path,
      {String? run,
      Future<bool> Function(String) recycle =
          FileActions.moveToRecycleBin}) async {
    // Out of reach is not gone: the file would be back with its drive.
    if (!await isReachable(path)) return false;
    await init();
    final file = File(path);
    final size = await file.exists() ? await file.length() : null;
    final gone = await recycle(path);
    if (!gone) return false;
    if (size != null) {
      await history.add([
        HistoryEntry(
            kind: HistoryKind.deleted,
            systemPath: await systemOf(path) ?? p.dirname(path),
            path: path,
            from: {path: size},
            md5: _byId.values
                .expand((d) => d.games)
                .where((g) => romPathKey(g.filePath) == romPathKey(path))
                .firstOrNull
                ?.md5,
            before: size),
      ], run: run);
    }
    await removeGame(path);
    return true;
  }

  /// Removes the game entry for [path] from every system file holding it;
  /// overlapping system roots (parent + subfolder) can both list one file.
  Future<void> removeGame(String path) async {
    await init();
    final norm = romPathKey(path);
    return _locked(() async {
      var changed = false;
      for (final d in _byId.values.toList()) {
        final games = [
          for (final g in d.games)
            if (romPathKey(g.filePath) != norm) g
        ];
        if (games.length == d.games.length) continue;
        final nd = d.copyWith(games: games);
        _byId[nd.systemId] = nd;
        final file =
            File(p.join((await _systemsDir()).path, '${nd.systemId}.json'));
        await writeAtomic(file, jsonEncode(nd.toJson()));
        changed = true;
      }
      if (changed) notifyListeners();
    });
  }

  /// The ROM at [from] is now the file at [to] (the same path when only its
  /// contents changed), [size] bytes big. What is known about the game stays,
  /// unless [forget] says it has to be looked up again.
  Future<void> replaceFile(String from, String to, int size,
      {bool forget = false, Map<String, int> beside = const {}}) async {
    await init();
    await readHeaders([to]);
    final norm = romPathKey(from);
    return _locked(() async {
      for (final d in _byId.values.toList()) {
        if (!d.games.any((g) => romPathKey(g.filePath) == norm)) continue;
        final nd = d.copyWith(games: [
          for (final g in d.games)
            romPathKey(g.filePath) != norm
                ? g
                : forget
                    ? GameEntry.unscanned(to, fileSize: size, added: g.added)
                    : GameEntry.fromJson({
                        ...g.toJson(),
                        'filePath': to,
                        'fileName': p.basename(to),
                        'fileSize': size,
                      }),
          for (final MapEntry(key: path, value: size) in beside.entries)
            if (!d.games.any((g) => romPathKey(g.filePath) == romPathKey(path)))
              GameEntry.unscanned(path, fileSize: size, added: DateTime.now()),
        ]);
        _byId[nd.systemId] = nd;
        final file =
            File(p.join((await _systemsDir()).path, '${nd.systemId}.json'));
        await writeAtomic(file, jsonEncode(nd.toJson()));
      }
      _replacedCount++;
      notifyListeners();
    });
  }

  /// The files a replaced one was made of are gone too; [replaceFile] came
  /// while they were still there.
  void filesReplaced() {
    _replacedCount++;
    notifyListeners();
  }

  Future<void> remove(String path) async {
    await init();
    return _locked(() async {
      final d = _findByPath(path);
      if (d == null) return;
      _byId.remove(d.systemId);
      final file =
          File(p.join((await _systemsDir()).path, '${d.systemId}.json'));
      if (await file.exists()) await file.delete();
      notifyListeners();
    });
  }

  /// Deletes every system file and empties memory.
  Future<void> clear() async {
    await init();
    return _locked(() async {
      _byId.clear();
      _replacedCount++;
      final dir = await _systemsDir();
      await for (final f in dir.list()) {
        if (f is File && f.path.endsWith('.json')) await f.delete();
      }
      clearN3dsFiles();
      final headers = File(p.join(dir.parent.path, 'n3ds.json'));
      if (await headers.exists()) await headers.delete();
      await history.clear();
      notifyListeners();
    });
  }

  // Derived views recomputed on read; trivial at a few thousand
  // games. Cache per-notify if a profiler ever flags it.

  /// The live exclude/ignore filters, loaded once per derived-view read so a
  /// settings change takes effect app-wide without a rescan (mirrors the
  /// Storage tab, which filters at display time).
  Future<_ScanFilters> _scanFilters() async {
    final folders = await chosenLibraryFolders();
    return _ScanFilters(
      (await ScanSettings.excludedFiles()).map((e) => e.toLowerCase()).toSet(),
      (await ScanSettings.ignoredFolders()).map((e) => e.toLowerCase()).toSet(),
      folders,
    );
  }

  /// Whether the system at [systemPath] is hidden from every derived view:
  /// ignored, its folder is gone, or it's from a folder that left the library
  /// (not a direct child of a current one). Null folders means none was ever
  /// added, so nothing is scoped out.
  bool _hidden(String systemPath, _ScanFilters f) =>
      isSystemMissing(systemPath) ||
      ScanSettings.isFolderIgnored(systemPath, f.ignored) ||
      (f.folders != null &&
          libraryFolderOf(systemPath, f.folders!) == null);

  /// Home-grid summaries, computed from in-memory system data. The single
  /// source of truth for "which systems exist": ignored, missing, out-of-root,
  /// and empty (no games left after the exclude/ignore filter) systems all drop
  /// out, so every view built on this hides exactly what the home grid hides.
  Future<List<SystemSummary>> summaries() async {
    await init();
    final f = await _scanFilters();
    return [
      for (final d in _byId.values)
        if (!_hidden(d.systemPath, f))
          buildSummary(d,
              systemId: d.systemId,
              name: p.basename(d.systemPath),
              consoleId: d.consoleId,
              keep: f.keepFor(d.systemPath)),
    ].where((s) => s.totalGames > 0).toList();
  }

  /// Flat search rows, computed from in-memory system data. Excluded/ignored
  /// games (and whole ignored or missing systems) never surface in search.
  Future<List<SearchIndexEntry>> searchIndex() async {
    await init();
    final f = await _scanFilters();
    return [
      for (final d in _byId.values)
        if (!_hidden(d.systemPath, f))
          ...buildSearchRows(d,
              systemName: p.basename(d.systemPath),
              keep: f.keepFor(d.systemPath)),
    ];
  }

  /// One system's games with the live exclude/ignore filters applied, so a
  /// derived view that needs the raw entries (not a summary or a search row)
  /// hides exactly what [summaries] and [searchIndex] hide. Empty for an
  /// ignored or missing system, or a path that was never scanned.
  Future<List<GameEntry>> gamesFor(String systemPath) async {
    await init();
    final f = await _scanFilters();
    if (_hidden(systemPath, f)) return const [];
    final keep = f.keepFor(systemPath);
    return [
      for (final g in (await load(systemPath)).games)
        if (keep(g)) g
    ];
  }

  /// Re-checks which system folders still exist and hides the ones that don't
  /// from every derived view. Their data is deliberately kept. The systems of
  /// a library folder that can't be reached stay listed and count as offline
  /// instead (see [isOffline]), since an unplugged drive deletes nothing.
  /// Notifies only when the answer changed. Safe to call unawaited.
  Future<void> refreshMissingSystems() async {
    await init();
    final folders = await savedLibraryFolders();
    final offline = {
      for (final folder in folders)
        if (!await isFolderConnected(folder)) romPathKey(folder),
    };
    final gone = <String>{};
    // Snapshot: a save during the awaits would otherwise mutate _byId mid-loop.
    for (final d in _byId.values.toList()) {
      if (offline.contains(romPathKey(p.dirname(d.systemPath)))) continue;
      try {
        if (!await Directory(d.systemPath).exists()) gone.add(romPathKey(d.systemPath));
      } catch (e) {
        // A drive that errors on stat counts as present: hiding a system on a
        // transient IO error loses more than showing a stale one.
        LogService.error('Library/missingSystems', 'Cannot stat ${d.systemPath}',
            err: e);
      }
    }
    final same = setEquals(offline, offlineFoldersListenable.value);
    if (!same) offlineFoldersListenable.value = offline;
    if (same && setEquals(gone, _missingSystemPaths)) return;
    _missingSystemPaths
      ..clear()
      ..addAll(gone);
    notifyListeners();
  }

  /// Whether [systemPath]'s folder was gone at the last [refreshMissingSystems].
  /// False before the first one: nothing is assumed missing until checked.
  bool isSystemMissing(String systemPath) =>
      _missingSystemPaths.contains(romPathKey(systemPath));

  /// Whether the library folder [folder] can be read right now.
  Future<bool> isFolderConnected(String folder) async {
    await init();
    try {
      final dir = Directory(folder);
      // A network folder that is off can take minutes to say so.
      return await Future(() async {
        if (!await dir.exists()) return false;
        // The place a drive was mounted at can stay behind, empty.
        return !await dir.list().isEmpty || systemsIn(folder).isEmpty;
      }).timeout(const Duration(seconds: 5));
    } catch (_) {
      return false;
    }
  }

  /// Whether the library folder [path] is in can be read right now. True for a
  /// path outside every one of them.
  Future<bool> isReachable(String path) async {
    for (final folder in await savedLibraryFolders()) {
      if (p.isWithin(folder, path)) return isFolderConnected(folder);
    }
    return true;
  }

  /// The scanned system folders with games in the library folder [folder].
  List<String> systemsIn(String folder) => [
        for (final d in _byId.values)
          if (d.games.isNotEmpty && libraryFolderOf(d.systemPath, [folder]) != null)
            d.systemPath,
      ];

  /// The lowercase names of the folders in [folder]; none when it can't be read.
  Future<Set<String>> folderNames(String folder) async {
    try {
      return {
        await for (final e in Directory(folder).list())
          if (e is Directory) p.basename(e.path).toLowerCase(),
      };
    } on FileSystemException {
      return {};
    }
  }

  /// The ROM files of [systemPath]: what is on disk, or what is known of it
  /// while its library folder can't be reached. Anything that saves a file
  /// list has to get it here, or an unplugged drive empties the system.
  Future<List<RomFile>> filesIn(
      String systemPath, Set<String> extensions) async {
    final files = await listRomFiles([systemPath], extensions);
    // Asked after the walk, which ends early when the drive goes away.
    if (await isReachable(systemPath)) return files;
    final keep = (await _scanFilters()).keepFor(systemPath);
    return [
      for (final g in (await load(systemPath)).games)
        if (keep(g)) RomFile(g.filePath, g.fileSize ?? 0),
    ];
  }

  /// The library folder [from] is now at [to]: every system in it goes along
  /// with all that is known. [moved] gives the new place of a path.
  Future<void> moveFolder(String from, String Function(String) moved) async {
    await init();
    return _locked(() async {
      final dir = await _systemsDir();
      for (final old in _byId.values.toList()) {
        if (libraryFolderOf(old.systemPath, [from]) == null) continue;
        final path = moved(old.systemPath);
        final there = _findByPath(path);
        // A new id, so that a folder added at the old place gets its own file.
        final d = old.copyWith(
          systemId: there?.systemId ?? _idForPath(path),
          systemPath: path,
          games: [
            for (final g in old.games)
              GameEntry.fromJson({...g.toJson(), 'filePath': moved(g.filePath)}),
          ],
          dismissedDuplicatePairs: {
            for (final pair in old.dismissedDuplicatePairs)
              (pair.split('|').map(moved).toList()..sort()).join('|'),
          },
        );
        await writeAtomic(
            File(p.join(dir.path, '${d.systemId}.json')), jsonEncode(d.toJson()));
        _byId[d.systemId] = d;
        if (d.systemId == old.systemId) continue;
        _byId.remove(old.systemId);
        final file = File(p.join(dir.path, '${old.systemId}.json'));
        if (await file.exists()) await file.delete();
      }
      await history.moveAll(moved);
      _replacedCount++;
      notifyListeners();
    });
  }

  /// Every scanned system whose folder is not on disk right now, bar those of
  /// a library folder that can't be reached. Snapshotted
  /// off [_byId] first, so a concurrent save can't mutate it mid-loop.
  Future<List<SystemData>> _goneSystems() async {
    final gone = <SystemData>[];
    for (final d in _byId.values.toList()) {
      try {
        if (await Directory(d.systemPath).exists()) continue;
        if (!await isReachable(d.systemPath)) continue;
      } catch (_) {
        // An IO error (offline drive) counts as present, so a transient
        // failure never hides or deletes data.
        continue;
      }
      gone.add(d);
    }
    return gone;
  }

  /// Folder paths of the systems [pruneMissingSystems] would delete, so the
  /// caller can name them in a confirmation.
  Future<List<String>> missingSystemNames() async {
    await init();
    return [for (final d in await _goneSystems()) d.systemPath]..sort();
  }

  /// Permanently deletes every system whose folder no longer exists. A manual
  /// cleanup for deleted or renamed system folders; the automatic path only
  /// hides them ([refreshMissingSystems]).
  /// Returns how many systems were removed.
  Future<int> pruneMissingSystems() async {
    await init();
    return _locked(() async {
      final dir = await _systemsDir();
      final gone = await _goneSystems();
      for (final d in gone) {
        _byId.remove(d.systemId);
        _missingSystemPaths.remove(romPathKey(d.systemPath));
        final file = File(p.join(dir.path, '${d.systemId}.json'));
        if (await file.exists()) await file.delete();
      }
      if (gone.isNotEmpty) notifyListeners();
      return gone.length;
    });
  }

  /// Every scanned ROM's absolute file path across all systems. Used to match
  /// imported gamelist entries to real files.
  Future<Set<String>> allRomPaths() async {
    await init();
    return {
      for (final d in _byId.values)
        for (final g in d.games) g.filePath,
    };
  }

}

/// The live exclude/ignore sets (lowercased) plus a per-system predicate that
/// drops any game the user has excluded or that sits under an ignored subfolder.
class _ScanFilters {
  final Set<String> excluded;
  final Set<String> ignored;
  final List<String>? folders;
  const _ScanFilters(this.excluded, this.ignored, this.folders);

  bool Function(GameEntry g) keepFor(String systemPath) => (g) =>
      !ScanSettings.isFileExcluded(g.filePath, excluded) &&
      !ScanSettings.isUnderIgnoredFolder(g.filePath, systemPath, ignored);
}

/// The best date the disk has for when the file at [path] arrived: on Windows
/// when it was created in its folder, elsewhere when its contents last
/// changed (those systems keep no creation time that can be read here).
/// Never in the future. Null for a file that can't be read.
Future<DateTime?> fileDate(String path) async {
  try {
    final stat = await File(path).stat();
    if (stat.type == FileSystemEntityType.notFound) return null;
    final date = Platform.isWindows ? stat.changed : stat.modified;
    final now = DateTime.now();
    return date.isAfter(now) ? now : date;
  } on FileSystemException {
    return null;
  }
}
