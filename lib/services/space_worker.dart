import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'cull_store.dart';
import 'disc_decompressor.dart';
import 'disc_formats.dart';
import 'disc_tools.dart';
import 'file_actions.dart';
import 'free_space.dart';
import 'hash_service.dart';
import 'history_undo.dart';
import 'home_layout.dart';
import 'ignored_candidates.dart';
import 'library.dart';
import 'log_service.dart';
import 'member_key.dart';
import 'cartridge_trim.dart';
import 'playlist_store.dart';
import 'recycle_bin.dart';
import 'rom_name.dart';
import 'scan_settings.dart';
import 'scraper/scraped_store.dart';
import 'scraper/rom_path_key.dart';
import 'space_finder.dart';
import 'storage_history.dart';
import 'switch_files.dart';
import 'launch_history.dart';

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

  /// It was in the recycle bin when it was listed, and isn't any more.
  notInBin,

  /// Its files changed or went away while it waited for its turn.
  changed,
}

class SpaceResult {
  final SpaceItem item;
  final SpaceOutcome outcome;
  int freed;

  /// Set by [SpaceWorker] for the ones in its results: one run mixes actions.
  late final SpaceAction action;

  /// What the converter said, for [SpaceOutcome.toolFailed].
  final String? detail;

  /// The files that came out of a combined one.
  final List<String> made;
  SpaceResult(this.item, this.outcome,
      {this.freed = 0, this.detail, this.made = const []});

  bool get ok =>
      outcome == SpaceOutcome.done || outcome == SpaceOutcome.originalKept;
}

/// The games chosen in one go for one action.
class SpaceJob {
  final SpaceAdvice advice;
  SpaceJob(this.advice);

  /// What its changes share in the history. Made when the first one is done.
  late final run = '${DateTime.now().microsecondsSinceEpoch}';
}

/// One game of a [SpaceJob], waiting or being worked on.
class SpaceTask {
  final SpaceJob job;
  final SpaceItem item;
  SpaceTask(this.job, this.item);

  SpaceAction get action => job.advice.action;
  late final _key = _keyOf(action, item);

  /// Its files as they were when it was added, by [romPathKey].
  late Future<Map<String, _Stamp?>> _files = _stampAll(item.files);

  /// What an earlier game of the queue cut from them, already counted there.
  int _cut = 0;
}

typedef _Stamp = (int size, DateTime modified);

String _keyOf(SpaceAction action, SpaceItem item) =>
    '${action.name}|${item.way?.name}|${romPathKey(item.path)}';

/// Null for a file that isn't there.
Future<_Stamp?> _stamp(String path) async {
  final s = await FileStat.stat(path);
  return s.type == FileSystemEntityType.notFound ? null : (s.size, s.modified);
}

Future<Map<String, _Stamp?>> _stampAll(List<String> files) async =>
    {for (final f in files) romPathKey(f): await _stamp(f)};

/// What a drive should have left after a new file.
const spareRoom = 64 * 1024 * 1024;

/// Works through a queue of games, one at a time whatever the action: two big
/// jobs on one drive would slow each other down and need room for both. Lives
/// outside the window that started it, so closing that doesn't stop the work.
class SpaceWorker extends ChangeNotifier {
  SpaceWorker({
    Library? library,
    ScrapedStore? scraped,
    this._recycle = FileActions.moveToRecycleBin,
    this._hash = _computeHash,
    this._chdman = chdmanPath,
    this._dolphinTool = DiscDecompressor.resolveToolPath,
    this._freeSpace = freeSpace,
    this._inBin = findInRecycleBin,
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
  final Future<Map<String, BinnedFile>> Function(Map<String, int>) _inBin;

  /// What is being worked on, or was last; null before the first run and after
  /// [dismiss].
  SpaceAdvice? advice;

  /// How the games of this run went, of all its jobs.
  final List<SpaceResult> results = [];

  SpaceTask? current;
  final _waiting = <SpaceTask>[];
  late final List<SpaceTask> waiting = UnmodifiableListView(_waiting);

  /// Which game of the run this is, out of how many in all its jobs.
  int position = 0;
  int get total => position + _waiting.length;

  /// The games a stop left as they were.
  int left = 0;

  /// The last thing done to a file in this run, by [romPathKey]. The lists the
  /// jobs come from are only read again after it.
  final _done = <String, String>{};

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

  /// Whether [item] is in the queue for [action] already, or this run has just
  /// done that to it.
  bool has(SpaceAction action, SpaceItem item) {
    if (!running) return false;
    final key = _keyOf(action, item);
    return current?._key == key ||
        _done[romPathKey(item.path)] == key ||
        _waiting.any((t) => t._key == key);
  }

  /// Does [advice] for [chosen], which are some of its items, after whatever is
  /// in the queue. Leaves out what [has] knows. Completes with the whole run.
  Future<void> start(SpaceAdvice advice, List<SpaceItem> chosen) async {
    if (chosen.isEmpty) return;
    final job = SpaceJob(advice);
    final tasks = [
      for (final item in chosen)
        if (!has(advice.action, item)) SpaceTask(job, item),
    ];
    for (final t in tasks) {
      t._files; // Looked at now, not at its turn.
    }
    _waiting.addAll(tasks);
    if (!running) return _run = _work();
    notifyListeners();
    return _run;
  }

  /// Takes games that haven't started out of the queue.
  void remove(Iterable<SpaceTask> tasks) {
    final gone = tasks.toSet();
    _waiting.removeWhere(gone.contains);
    notifyListeners();
  }

  Future<void> _work() async {
    running = true;
    results.clear();
    _done.clear();
    position = left = 0;
    while (_waiting.isNotEmpty) {
      final task = current = _waiting.removeAt(0);
      advice = task.job.advice;
      position++;
      _stop = false;
      progress = null;
      checking = false;
      notifyListeners();
      final result = await work(task);
      // Null: stopped halfway, the original untouched.
      if (result == null) {
        left++;
        continue;
      }
      results.add(result
        ..action = task.action
        ..freed = math.max(0, result.freed - task._cut));
      if (result.ok) {
        _done[romPathKey(task.item.path)] = task._key;
        _keepWaiting(task, result);
      }
    }
    current = null;
    running = false;
    progress = null;
    notifyListeners();
  }

  /// Trimming and fixing leave the same game in the same file, so what waits
  /// for that file can still be done.
  void _keepWaiting(SpaceTask done, SpaceResult result) {
    if (done.action != SpaceAction.trim && done.action != SpaceAction.fixMark) {
      return;
    }
    final path = done.item.path, key = romPathKey(path);
    for (final t in _waiting) {
      if (!t.item.files.any((f) => romPathKey(f) == key)) continue;
      t._cut += result.freed;
      t._files =
          t._files.then((files) async => {...files, key: await _stamp(path)});
    }
  }

  Future<bool> _changed(SpaceTask task) async {
    final item = task.item;
    final now = await _stampAll(item.files);
    return !mapEquals(await task._files, now) ||
        // A deleted file is put back where there is none.
        now.containsValue(null) && item.entry?.kind != HistoryKind.deleted;
  }

  /// Does one game. Null when it was stopped halfway.
  @protected
  Future<SpaceResult?> work(SpaceTask task) async {
    final item = task.item, advice = task.job.advice;
    final Map<String, int> before;
    SpaceResult? result;
    try {
      if (await _changed(task)) return SpaceResult(item, SpaceOutcome.changed);
      if (_stop) return null;
      before = _sizes(item.files);
      result = switch (advice.action) {
        SpaceAction.trim => await _trim(item),
        SpaceAction.fixMark => await _fix(item),
        SpaceAction.toRvz ||
        SpaceAction.toChd =>
          await _convert(item, advice.action, advice.consoleId),
        SpaceAction.combine => await _combine(item),
        SpaceAction.oldUpdates => await _deleteOld(item, task.job.run),
        SpaceAction.split => await _split(item),
        SpaceAction.undo => await _undo(item, advice.consoleId),
      };
    } catch (e) {
      LogService.error('SpaceWorker', 'Failed for ${item.path}', err: e);
      return SpaceResult(item, SpaceOutcome.fileFailed);
    }
    if (result?.ok ?? false) {
      try {
        await _record(advice, result!, before, task.job.run);
      } catch (e) {
        // The game is done, and the rest of the queue still has to be.
        LogService.error('SpaceWorker', 'No history for ${item.path}', err: e);
      }
      _library.filesReplaced();
    }
    return result;
  }

  static Map<String, int> _sizes(List<String> files) {
    final sizes = <String, int>{};
    for (final f in files) {
      try {
        sizes[f] = File(f).lengthSync();
      } on FileSystemException {
        // Gone: the job will say so.
      }
    }
    return sizes;
  }

  Future<void> _record(SpaceAdvice advice, SpaceResult result,
      Map<String, int> before, String run) async {
    // The library did, file by file.
    if (advice.action == SpaceAction.oldUpdates) return;
    final item = result.item;
    final entry = item.entry;
    if (entry != null) {
      // Found without a record of it, so there is nothing to update.
      if (entry.id.isNotEmpty) await _library.history.markUndone(entry);
      return;
    }
    final (kind, path) = switch (advice.action) {
      SpaceAction.trim => (HistoryKind.trimmed, item.path),
      SpaceAction.fixMark => (HistoryKind.fixed, item.path),
      SpaceAction.toChd => (HistoryKind.toChd, _converted(item.path, 'chd')),
      SpaceAction.toRvz => (HistoryKind.toRvz, _converted(item.path, 'rvz')),
      SpaceAction.combine => (HistoryKind.combined, item.path),
      SpaceAction.oldUpdates ||
      SpaceAction.split ||
      SpaceAction.undo =>
        (HistoryKind.split, result.made.firstOrNull ?? item.path),
    };
    final after = result.made.isEmpty ? [path] : result.made;
    await _library.history.add([
      HistoryEntry(
        kind: kind,
        systemPath: await _library.systemOf(path) ?? advice.systemPath,
        path: path,
        from: before,
        before: before.values.fold(0, (s, n) => s + n),
        after: _sizes(after).values.fold(0, (s, n) => s + n),
      ),
    ], run: run);
  }

  static String _converted(String path, String ext) =>
      '${p.withoutExtension(path)}.$ext';

  /// Ends the run after putting the current game back as it was.
  void stop() => _end(_waiting.toList());

  /// The same for the current job only; the others go on.
  void stopJob() =>
      _end(_waiting.where((t) => t.job == current?.job).toList());

  void _end(List<SpaceTask> dropped) {
    left += dropped.length;
    _stop = true;
    _tool?.stop();
    _switchStop?.stop();
    remove(dropped);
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

  Future<SpaceResult?> _deleteOld(SpaceItem item, String run) async {
    var freed = 0, kept = false;
    for (final MapEntry(key: file, value: size) in _sizes(item.files).entries) {
      if (_stop) break;
      if (await _library.deleteRom(file, run: run, recycle: _recycle)) {
        freed += size;
      } else {
        kept = true;
      }
    }
    if (freed == 0) {
      return _stop && !kept ? null : SpaceResult(item, SpaceOutcome.fileFailed);
    }
    return SpaceResult(
        item, kept ? SpaceOutcome.originalKept : SpaceOutcome.done,
        freed: freed);
  }

  /// The combined file takes the game's name, so shortcuts, artwork and
  /// playlists still find it. An update that gives way to a newer one comes out
  /// of it as a file again.
  Future<SpaceResult?> _combine(SpaceItem item) async {
    final game = item.path;
    if (!await _hasRoom(game, item.needs)) {
      return SpaceResult(item, SpaceOutcome.noRoom);
    }
    final work = await _workBeside(game);
    final stop = _switchStop = SwitchStop();
    try {
      final was = _sizes(item.files).values.fold(0, (s, n) => s + n);
      final older = <String, int>{};
      if (item.parts.any((s) => !s.keepUpdate)) {
        final apart = await Directory(p.join(work.path, 'older')).create();
        final (outcome, names) = await splitSwitch(game, apart.path,
            updateOnly: true, stop: stop, onProgress: _tell);
        if (_stop || outcome == SwitchOutcome.stopped) return null;
        if (outcome == SwitchOutcome.mismatch) {
          return SpaceResult(item, SpaceOutcome.mismatch);
        }
        for (final name in names) {
          final there = File(p.join(p.dirname(game), name));
          final size = await File(p.join(apart.path, name)).length();
          if (!await there.exists()) {
            older[there.path] = size;
          } else if (await there.length() != size) {
            return SpaceResult(item, SpaceOutcome.nameTaken);
          }
        }
      }
      final made = p.join(work.path, p.basename(game));
      final outcome = await combineSwitch(item.parts, made,
          stop: stop, onProgress: _tell);
      if (_stop || outcome == SwitchOutcome.stopped) return null;
      if (outcome == SwitchOutcome.mismatch) {
        return SpaceResult(item, SpaceOutcome.mismatch);
      }
      final size = await File(made).length();
      for (final file in older.keys) {
        await File(p.join(work.path, 'older', p.basename(file))).rename(file);
      }
      final now = await _swap(made, game, game);
      if (now == null) {
        for (final file in older.keys) {
          await File(file).delete();
        }
        return SpaceResult(item, SpaceOutcome.fileFailed);
      }
      await _moveGame(game, now, size, beside: older);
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
          freed: kept
              ? 0
              : math.max(0, was - size - older.values.fold(0, (s, n) => s + n)));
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
          tidyFor: item.tidyNames ? folder : null,
          stop: stop, onProgress: _tell);
      if (_stop || outcome == SwitchOutcome.stopped) return null;
      if (outcome == SwitchOutcome.mismatch) {
        return SpaceResult(item, SpaceOutcome.mismatch);
      }
      final targets = [for (final n in names) p.join(folder, n)];
      for (final (i, t) in targets.indexed) {
        // Only the game can take the place of the combined file.
        if ((i > 0 || romPathKey(t) != romPathKey(source)) &&
            await File(t).exists()) {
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
    final target = _converted(source, ext);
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
      Future<ToolRun> run(List<String> args) => _runTool(program, args);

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
          sums.add(_md5.stringMatch(tool.answer) ?? '');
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

  Future<ToolRun> _runTool(String program, List<String> args) async {
    final tool = _tool = await ToolRun.start(program, args,
        onProgress: (done) => _tell(done, checking));
    if (_stop) tool.stop();
    final code = await tool.exitCode;
    _tool = null;
    if (code == 0 || tool.stopped) return tool;
    LogService.error(
        'SpaceWorker', 'exit=$code for ${args.join(' ')}: ${tool.output}');
    throw _ToolFailed(tool.output);
  }

  Future<SpaceResult?> _undo(SpaceItem item, int consoleId) async {
    switch (item.way!) {
      case UndoWay.spaceBack:
        final missing = trimmedSpace(item.path);
        if (missing == 0) return SpaceResult(item, SpaceOutcome.nothingToDo);
        if (!await _hasRoom(item.path, missing)) {
          return SpaceResult(item, SpaceOutcome.noRoom);
        }
        await untrimCartridge(item.path);
        await _library.replaceFile(
            item.path, item.path, await File(item.path).length());
        return SpaceResult(item, SpaceOutcome.done);
      case UndoWay.split:
        return _split(item);
      case UndoWay.fromBin:
        return _fromBin(item);
      case UndoWay.convertBack:
        return _convertBack(item, consoleId);
    }
  }

  Future<SpaceResult> _fromBin(SpaceItem item) async {
    final entry = item.entry!;
    final binned = await _inBin(entry.from);
    final put = <String, BinnedFile>{};
    for (final path in entry.from.keys) {
      final file = binned[romPathKey(path)];
      if (file == null) return SpaceResult(item, SpaceOutcome.notInBin);
      if (await File(path).exists()) {
        return SpaceResult(item, SpaceOutcome.nameTaken);
      }
      put[path] = file;
    }
    final done = <String>[];
    try {
      for (final MapEntry(key: path, value: file) in put.entries) {
        await restoreFromBin(file, path);
        done.add(path);
      }
    } on FileSystemException {
      // All of them or none: a sheet is no use without its tracks.
      for (final path in done) {
        await _recycle(path);
      }
      rethrow;
    }
    if (entry.kind == HistoryKind.deleted) {
      await _library.addFiles(entry.systemPath, entry.from);
      return SpaceResult(item, SpaceOutcome.done);
    }
    return _replaceWith(item, entry.from);
  }

  /// The original [files] are there again, so the smaller one goes.
  Future<SpaceResult> _replaceWith(
      SpaceItem item, Map<String, int> files) async {
    final small = item.entry!.path;
    final types = await ScanSettings.enabledExtensions();
    final main = files.keys.first;
    await _moveGame(small, main, files[main]!, beside: {
      for (final f in files.entries.skip(1))
        if (types.contains(bareExtension(f.key))) f.key: f.value,
    });
    final gone = await _recycle(small);
    return SpaceResult(
        item, gone ? SpaceOutcome.done : SpaceOutcome.originalKept);
  }

  Future<SpaceResult?> _convertBack(SpaceItem item, int consoleId) async {
    final entry = item.entry!;
    final small = entry.path, first = entry.from.keys.first;
    final chd = entry.kind == HistoryKind.toChd;
    final dolphin = await _dolphinTool();
    final program = chd ? await _chdman() : dolphin;
    if (program == null) return SpaceResult(item, SpaceOutcome.noTool);
    if (!await _hasRoom(small, entry.before)) {
      return SpaceResult(item, SpaceOutcome.noRoom);
    }
    final before = await _hash(small, consoleId, dolphin);
    if (before == null) return SpaceResult(item, SpaceOutcome.cannotCheck);
    if (_stop) return null;

    final folder = p.dirname(small);
    final work = await _workBeside(small);
    try {
      final args = chd
          ? chdmanBackArgs(small, first, work.path, consoleId)
          : [
              'convert', '-u', DiscDecompressor.panicFreeUserDir(), //
              '-i', small, '-o', p.join(work.path, p.basename(first)),
              '-f', 'iso',
            ];
      final made = args[args.indexOf('-o') + 1];
      await _runTool(program, args);
      if (_stop) return null;
      _tell(null, true);
      if (await _hash(made, consoleId, dolphin) != before) {
        return SpaceResult(item, SpaceOutcome.mismatch);
      }
      if (_stop) return null;

      // The sheet first, as it is the game.
      final names = [
        p.basename(made),
        await for (final f in work.list())
          if (f is File && !p.equals(f.path, made)) p.basename(f.path),
      ];
      for (final n in names) {
        if (await File(p.join(folder, n)).exists()) {
          return SpaceResult(item, SpaceOutcome.nameTaken);
        }
      }
      final sizes = <String, int>{};
      for (final n in names) {
        final f = await File(p.join(work.path, n)).rename(p.join(folder, n));
        sizes[f.path] = await f.length();
      }
      return await _replaceWith(item, sizes);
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
    await HomeLayoutStore.instance.renameAll((key) => key == a ? b : key);
    await LaunchHistory.instance.renameAll((key) => key == a ? b : key);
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

/// chdman's arguments to make [original] again from the CHD [source], in
/// [folder]. A disc of tracks that wasn't described by a .gdi comes back as a
/// .cue and one .bin: a CHD doesn't say how many files there were.
List<String> chdmanBackArgs(
    String source, String original, String folder, int consoleId) {
  final ext = p.extension(original).toLowerCase();
  final name = p.join(folder, p.basenameWithoutExtension(original));
  if (ext == '.iso' && DiscFormats.dvdConsoles.contains(consoleId)) {
    return ['extractdvd', '-i', source, '-o', '$name$ext'];
  }
  return ext == '.gdi'
      ? ['extractcd', '-i', source, '-o', '$name.gdi']
      : ['extractcd', '-i', source, '-o', '$name.cue', '-ob', '$name.bin'];
}

/// DolphinTool's arguments for an RVZ, with the values its help suggests.
List<String> rvzArgs(String source, String target) => [
      'convert', '-u', DiscDecompressor.panicFreeUserDir(), //
      '-i', source, '-o', target,
      '-f', 'rvz', '-b', '131072', '-c', 'zstd', '-l', '5',
    ];
