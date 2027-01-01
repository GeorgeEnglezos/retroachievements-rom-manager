import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'cull_store.dart';
import 'disc_decompressor.dart';
import 'disc_formats.dart';
import 'disc_tools.dart';
import 'file_actions.dart';
import 'free_space.dart';
import 'hash_service.dart';
import 'ignored_candidates.dart';
import 'library.dart';
import 'log_service.dart';
import 'member_key.dart';
import 'cartridge_trim.dart';
import 'playlist_store.dart';
import 'scraper/scraped_store.dart';
import 'scraper/rom_path_key.dart';
import 'space_finder.dart';
import 'switch_files.dart';

/// How one game went. Everything but the first two left it as it was.
enum SpaceOutcome {
  done,

  /// Converted and checked, but the original is still there.
  originalKept,

  /// RARM can't tell which game it is, so it couldn't check the new file.
  cannotCheck,

  /// The new file isn't the same game for RetroAchievements, or doesn't hold
  /// the same data.
  mismatch,

  /// Data follows the game, or the file changed since it was listed.
  nothingToDo,

  /// Another file has the name the new one would get.
  nameTaken,
  noTool,

  /// The new file came out as big as the original.
  notSmaller,
  toolFailed,
  fileFailed,

  /// The drive can't take the new file.
  noRoom,
}

class SpaceResult {
  final SpaceItem item;
  final SpaceOutcome outcome;
  final int freed;

  /// What the converter said, for [SpaceOutcome.toolFailed].
  final String? detail;

  /// The files that came out of a combined one.
  final List<String> made;
  const SpaceResult(this.item, this.outcome,
      {this.freed = 0, this.detail, this.made = const []});

  bool get ok =>
      outcome == SpaceOutcome.done || outcome == SpaceOutcome.originalKept;
}

/// What a drive should have left after a new file.
const spareRoom = 64 * 1024 * 1024;

/// Works through the games of one action, one at a time. Lives outside the
/// window that started it, so closing that doesn't stop the work.
class SpaceWorker extends ChangeNotifier {
  SpaceWorker({
    Library? library,
    ScrapedStore? scraped,
    this._recycle = FileActions.moveToRecycleBin,
    this._hash = _computeHash,
    this._chdman = chdmanPath,
    this._dolphinTool = DiscDecompressor.resolveToolPath,
    this._freeSpace = freeSpace,
  })  : _library = library ?? Library.instance,
        _scraped = scraped ?? ScrapedStore.instance;

  static final SpaceWorker instance = SpaceWorker();

  final Library _library;
  final ScrapedStore _scraped;
  final Future<bool> Function(String) _recycle;
  final Future<String?> Function(String path, int consoleId, String? tool) _hash;
  final Future<String?> Function() _chdman;
  final Future<String?> Function() _dolphinTool;
  final Future<int?> Function(String folder) _freeSpace;

  /// What is being worked on, or was last; null before the first run and after
  /// [dismiss].
  SpaceAdvice? advice;
  List<SpaceItem> items = const [];
  final List<SpaceResult> results = [];

  /// How far the current game is, where the converter tells.
  double? progress;
  bool running = false;

  /// The new file is written and being compared with the original.
  bool checking = false;
  bool _stop = false;
  ToolRun? _tool;
  SwitchStop? _switchStop;
  Future<void>? _run;

  int get freed => results.fold(0, (s, r) => s + r.freed);

  static Future<String?> _computeHash(
          String path, int consoleId, String? tool) async =>
      (await HashService.computeHash(path, consoleId, dolphinToolPath: tool))
          .hash;

  /// Does [advice] for [chosen], which are some of its items.
  Future<void> start(SpaceAdvice advice, List<SpaceItem> chosen) async {
    if (running || chosen.isEmpty) return;
    return _run = _work(advice, chosen);
  }

  Future<void> _work(SpaceAdvice advice, List<SpaceItem> chosen) async {
    this.advice = advice;
    items = chosen;
    results.clear();
    running = true;
    _stop = false;
    notifyListeners();
    for (final item in chosen) {
      if (_stop) break;
      progress = null;
      checking = false;
      notifyListeners();
      SpaceResult? result;
      try {
        result = switch (advice.action) {
          SpaceAction.trim => await _trim(item),
          SpaceAction.fixMark => await _fix(item),
          SpaceAction.toRvz ||
          SpaceAction.toChd =>
            await _convert(item, advice.action, advice.consoleId),
          SpaceAction.combine => await _combine(item),
          SpaceAction.split => await _split(item),
        };
      } catch (e) {
        LogService.error('SpaceWorker', 'Failed for ${item.path}', err: e);
        result = SpaceResult(item, SpaceOutcome.fileFailed);
      }
      // Null: stopped halfway, the original untouched.
      if (result != null) results.add(result);
      if (result?.ok ?? false) _library.filesReplaced();
    }
    running = false;
    progress = null;
    notifyListeners();
  }

  /// Stops after putting the current game back as it was.
  void stop() {
    _stop = true;
    _tool?.stop();
    _switchStop?.stop();
    notifyListeners();
  }

  bool get stopping => running && _stop;

  /// For when RARM closes: the converter would go on without it and leave its
  /// half-made file behind.
  Future<void> stopForExit() async {
    if (!running) return;
    stop();
    await _run?.timeout(const Duration(seconds: 5), onTimeout: () {});
  }

  /// Forgets the finished run.
  void dismiss() {
    if (running) return;
    advice = null;
    items = const [];
    results.clear();
    notifyListeners();
  }

  Future<SpaceResult> _trim(SpaceItem item) async {
    await File(item.path).length(); // Throws when it is gone.
    final freed = await trimCartridge(item.path);
    if (freed == 0) return SpaceResult(item, SpaceOutcome.nothingToDo);
    await _library.replaceFile(
        item.path, item.path, await File(item.path).length());
    return SpaceResult(item, SpaceOutcome.done, freed: freed);
  }

  Future<SpaceResult> _fix(SpaceItem item) async {
    if (!await fixN3dsMark(item.path)) {
      return SpaceResult(item, SpaceOutcome.nothingToDo);
    }
    // It couldn't be identified before, so whatever is stored is no answer.
    await _library.replaceFile(
        item.path, item.path, await File(item.path).length(),
        forget: true);
    return SpaceResult(item, SpaceOutcome.done);
  }

  void _tell(double? done, bool checking) {
    progress = done;
    this.checking = checking;
    notifyListeners();
  }

  /// A new folder beside the file at [path]: the same drive, so what is made in
  /// it only has to be renamed.
  Future<Directory> _workBeside(String path) async {
    final work = Directory(p.join(p.dirname(path), convertingFolder));
    if (await work.exists()) await work.delete(recursive: true);
    return work.create();
  }

  Future<void> _clear(Directory work) async {
    try {
      await work.delete(recursive: true);
    } on FileSystemException catch (e) {
      LogService.error('SpaceWorker', 'Cannot remove ${work.path}', err: e);
    }
  }

  Future<bool> _hasRoom(String path, int needs) async {
    final free = await _freeSpace(p.dirname(path));
    return free == null || free >= needs + spareRoom;
  }

  /// Puts the finished [made] where [old] is, which goes to the bin. It waits
  /// next to it under a name of its own, so there is a whole file at every
  /// moment. Returns where it ended up; null when [old] can't go.
  Future<String?> _swap(String made, String old, String target) async {
    final waiting = '${p.withoutExtension(target)} (new)${p.extension(target)}';
    if (await File(waiting).exists()) return null;
    await File(made).rename(waiting);
    if (!await _recycle(old)) {
      await File(waiting).rename(made);
      return null;
    }
    try {
      await File(waiting).rename(target);
      return target;
    } on FileSystemException catch (e) {
      LogService.error('SpaceWorker', 'Cannot rename $waiting', err: e);
      return waiting;
    }
  }

  /// The combined file takes the game's name, so shortcuts, artwork and
  /// playlists still find it.
  Future<SpaceResult?> _combine(SpaceItem item) async {
    final game = item.path;
    if (!await _hasRoom(game, item.needs)) {
      return SpaceResult(item, SpaceOutcome.noRoom);
    }
    final work = await _workBeside(game);
    final stop = _switchStop = SwitchStop();
    try {
      final made = p.join(work.path, p.basename(game));
      final outcome = await combineSwitch(item.parts, made,
          stop: stop, onProgress: _tell);
      if (_stop || outcome == SwitchOutcome.stopped) return null;
      if (outcome == SwitchOutcome.mismatch) {
        return SpaceResult(item, SpaceOutcome.mismatch);
      }
      final size = await File(made).length();
      final now = await _swap(made, game, game);
      if (now == null) return SpaceResult(item, SpaceOutcome.fileFailed);
      await _moveGame(game, now, size);
      var kept = false;
      for (final file in item.files.skip(1)) {
        if (await _recycle(file)) {
          await _library.removeGame(file);
        } else {
          kept = true;
        }
      }
      return SpaceResult(
          item, kept ? SpaceOutcome.originalKept : SpaceOutcome.done,
          freed: kept || item.bytes < size ? 0 : item.bytes - size);
    } finally {
      _switchStop = null;
      stop.free();
      await _clear(work);
    }
  }

  Future<SpaceResult?> _split(SpaceItem item) async {
    final source = item.path, folder = p.dirname(source);
    if (!await _hasRoom(source, item.needs)) {
      return SpaceResult(item, SpaceOutcome.noRoom);
    }
    final work = await _workBeside(source);
    final stop = _switchStop = SwitchStop();
    try {
      final (outcome, names) = await splitSwitch(source, work.path,
          stop: stop, onProgress: _tell);
      if (_stop || outcome == SwitchOutcome.stopped) return null;
      if (outcome == SwitchOutcome.mismatch) {
        return SpaceResult(item, SpaceOutcome.mismatch);
      }
      final targets = [for (final n in names) p.join(folder, n)];
      for (final t in targets) {
        if (romPathKey(t) != romPathKey(source) && await File(t).exists()) {
          return SpaceResult(item, SpaceOutcome.nameTaken);
        }
      }
      final beside = <String, int>{};
      for (final (i, t) in targets.indexed.skip(1)) {
        final made = File(p.join(work.path, names[i]));
        await made.rename(t);
        beside[t] = await File(t).length();
      }
      final game = File(p.join(work.path, names.first));
      final size = await game.length();
      final now = await _swap(game.path, source, targets.first);
      if (now == null) {
        for (final t in beside.keys) {
          await File(t).delete();
        }
        return SpaceResult(item, SpaceOutcome.fileFailed);
      }
      await _moveGame(source, now, size, beside: beside);
      return SpaceResult(item, SpaceOutcome.done, made: [now, ...beside.keys]);
    } finally {
      _switchStop = null;
      stop.free();
      await _clear(work);
    }
  }

  Future<SpaceResult?> _convert(
      SpaceItem item, SpaceAction action, int consoleId) async {
    final source = item.path;
    final ext = action == SpaceAction.toChd ? 'chd' : 'rvz';
    final target = '${p.withoutExtension(source)}.$ext';
    if (await File(target).exists()) {
      return SpaceResult(item, SpaceOutcome.nameTaken);
    }
    final dolphin = await _dolphinTool();
    final program = action == SpaceAction.toChd ? await _chdman() : dolphin;
    if (program == null) return SpaceResult(item, SpaceOutcome.noTool);

    final before = await _hash(source, consoleId, dolphin);
    if (before == null) return SpaceResult(item, SpaceOutcome.cannotCheck);
    if (_stop) return null;

    final work = await _workBeside(source);
    // Its real name from the start, which the hash goes by.
    final made = p.join(work.path, p.basename(target));
    try {
      Future<ToolRun?> run(List<String> args) async {
        final tool = _tool = await ToolRun.start(program, args,
            onProgress: (done) {
          progress = done;
          notifyListeners();
        });
        if (_stop) tool.stop();
        final code = await tool.exitCode;
        _tool = null;
        if (code == 0 || tool.stopped) return tool;
        LogService.error('SpaceWorker',
            'exit=$code for $source: ${tool.output}');
        throw _ToolFailed(tool.output);
      }

      await run(action == SpaceAction.toChd
          ? chdmanArgs(source, made, consoleId)
          : rvzArgs(source, made));
      if (_stop) return null;
      progress = null;
      checking = true;
      notifyListeners();

      if (action == SpaceAction.toChd) {
        // Reads all of it back and compares it with the checksum inside.
        await run(['verify', '-i', made]);
        if (_stop) return null;
      } else {
        // The checksum of the whole disc, before and after.
        final sums = <String>[];
        for (final file in [source, made]) {
          final tool = await run([
            'verify', '-u', DiscDecompressor.panicFreeUserDir(), //
            '-i', file, '-a', 'md5',
          ]);
          if (_stop) return null;
          sums.add(_md5.stringMatch(tool!.answer) ?? '');
        }
        if (sums[0].isEmpty || sums[0] != sums[1]) {
          return SpaceResult(item, SpaceOutcome.mismatch);
        }
      }
      if (await _hash(made, consoleId, dolphin) != before) {
        return SpaceResult(item, SpaceOutcome.mismatch);
      }
      if (_stop) return null;

      final size = await File(made).length();
      if (size >= item.bytes) return SpaceResult(item, SpaceOutcome.notSmaller);
      if (await File(target).exists()) {
        return SpaceResult(item, SpaceOutcome.nameTaken);
      }
      await File(made).rename(target);
      try {
        await _moveGame(source, target, size);
      } catch (e) {
        LogService.error('SpaceWorker', 'Cannot move the data of $source',
            err: e);
        return SpaceResult(item, SpaceOutcome.originalKept);
      }
      var kept = false;
      for (final file in item.files) {
        if (await _recycle(file)) {
          // Tracks can be listed as games of their own.
          await _library.removeGame(file);
        } else {
          kept = true;
        }
      }
      return SpaceResult(
          item, kept ? SpaceOutcome.originalKept : SpaceOutcome.done,
          freed: kept ? 0 : item.bytes - size);
    } on _ToolFailed catch (e) {
      return SpaceResult(item, SpaceOutcome.toolFailed, detail: e.output);
    } on ProcessException catch (e) {
      return SpaceResult(item, SpaceOutcome.toolFailed, detail: e.message);
    } finally {
      _tool = null;
      await _clear(work);
    }
  }

  /// Everything kept by file path goes along to the new file.
  Future<void> _moveGame(String from, String to, int size,
      {Map<String, int> beside = const {}}) async {
    await _library.replaceFile(from, to, size, beside: beside);
    if (from == to) return;
    await _scraped.move(from, to);
    final (a, b) = (
      memberKeyFor(gameId: null, filePath: from),
      memberKeyFor(gameId: null, filePath: to),
    );
    await PlaylistStore().renameMember(a, b);
    await CullStore().rename(a, b);
    final ignored = IgnoredCandidates.instance;
    if ((await ignored.load()).contains(a)) {
      await ignored.ignore(b);
      await ignored.unignore(a);
    }
  }
}

final _md5 = RegExp(r'\b[0-9a-fA-F]{32}\b');

class _ToolFailed implements Exception {
  final String output;
  _ToolFailed(this.output);
}

/// chdman's arguments to turn [source] into the CHD [target].
List<String> chdmanArgs(String source, String target, int consoleId) {
  final dvd = p.extension(source).toLowerCase() == '.iso' &&
      DiscFormats.dvdConsoles.contains(consoleId);
  return [
    dvd ? 'createdvd' : 'createcd',
    // PSP emulators read small pieces; bigger blocks make them stutter.
    if (dvd && consoleId == DiscFormats.pspConsoleId) ...['-hs', '2048'],
    '-i', source, '-o', target,
  ];
}

/// DolphinTool's arguments for an RVZ, with the values its help suggests.
List<String> rvzArgs(String source, String target) => [
      'convert', '-u', DiscDecompressor.panicFreeUserDir(), //
      '-i', source, '-o', target,
      '-f', 'rvz', '-b', '131072', '-c', 'zstd', '-l', '5',
    ];
