import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'atomic_write.dart';
import 'log_service.dart';

/// What happened to a file of the library.
enum HistoryKind {
  /// The first look at a system. One entry for all of it, never a list.
  firstScan,
  added,

  /// Deleted in RARM.
  deleted,

  /// Not in its folder any more, and RARM didn't do it.
  gone,
  trimmed,
  fixed,
  toRvz,
  toChd,
  combined,
  split;

  bool get removes => this == deleted || this == gone;

  /// A change to a file that stays.
  bool get edits => !removes && this != added && this != firstScan;
}

/// One change to one game.
class HistoryEntry {
  /// Empty for a change RARM found but has no record of.
  final String id;

  /// Shared by what was done in one go.
  final String run;
  final DateTime? at;
  final HistoryKind kind;
  final String systemPath;

  /// The file now, or where it was.
  final String path;

  /// The files there were before, with their sizes, the game first.
  final Map<String, int> from;
  final int before, after;

  /// How many files a [HistoryKind.firstScan] found.
  final int count;
  final DateTime? undone;

  /// Of a file that is gone, when RARM knew it.
  final String? md5;

  const HistoryEntry({
    this.id = '',
    this.run = '',
    this.at,
    required this.kind,
    required this.systemPath,
    required this.path,
    this.from = const {},
    this.before = 0,
    this.after = 0,
    this.count = 1,
    this.undone,
    this.md5,
  });

  HistoryEntry copyWith(
          {String? id,
          String? run,
          DateTime? at,
          DateTime? undone,
          String Function(String)? moved}) =>
      HistoryEntry(
        id: id ?? this.id,
        run: run ?? this.run,
        at: at ?? this.at,
        kind: kind,
        systemPath: moved?.call(systemPath) ?? systemPath,
        path: moved?.call(path) ?? path,
        from: moved == null
            ? from
            : {for (final f in from.entries) moved(f.key): f.value},
        before: before,
        after: after,
        count: count,
        undone: undone ?? this.undone,
        md5: md5,
      );

  /// Null for a kind a newer version wrote.
  static HistoryEntry? fromJson(Map<String, dynamic> j) {
    final kind = HistoryKind.values.asNameMap()[j['kind']];
    if (kind == null) return null;
    return HistoryEntry(
      id: j['id'] as String,
      run: j['run'] as String,
      at: DateTime.parse(j['at'] as String),
      kind: kind,
      systemPath: j['system'] as String,
      path: j['path'] as String,
      from: {
        for (final f in (j['from'] as Map<String, dynamic>? ?? const {}).entries)
          f.key: (f.value as num).toInt(),
      },
      before: (j['before'] as num?)?.toInt() ?? 0,
      after: (j['after'] as num?)?.toInt() ?? 0,
      count: (j['count'] as num?)?.toInt() ?? 1,
      undone: DateTime.tryParse(j['undone'] as String? ?? ''),
      md5: j['md5'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'run': run,
        'at': at?.toIso8601String(),
        'kind': kind.name,
        'system': systemPath,
        'path': path,
        if (from.isNotEmpty) 'from': from,
        'before': before,
        'after': after,
        if (count != 1) 'count': count,
        if (undone != null) 'undone': undone!.toIso8601String(),
        'md5': ?md5,
      };
}

/// Every change to the files of the library, in `data/history.jsonl`. A line
/// per change, only ever added to, so that recording one doesn't write all of
/// them again. Pass [baseDir] in tests.
class StorageHistory extends ChangeNotifier {
  StorageHistory({this._baseDir});

  final Directory? _baseDir;
  final Map<String, HistoryEntry> _byId = {};
  Future<void>? _loaded;
  Future<void> _last = Future.value();
  int _ids = 0;

  /// Oldest first.
  Iterable<HistoryEntry> get entries => _byId.values;

  Future<File> _file() async {
    final base = _baseDir ?? await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'data'));
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'history.jsonl'));
  }

  Future<void> load() => _loaded ??= _load();

  Future<void> _load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      for (final line in const LineSplitter().convert(await file.readAsString())) {
        if (line.isEmpty) continue;
        try {
          final e =
              HistoryEntry.fromJson(jsonDecode(line) as Map<String, dynamic>);
          // A later line for the same change replaces it: it was undone.
          if (e != null) _byId[e.id] = e;
        } catch (_) {
          // Cut off when RARM was closed in the middle of it.
        }
      }
    } catch (e) {
      LogService.error('StorageHistory', 'Cannot read it', err: e);
    }
  }

  /// One at a time. A history that can't be written never stops the work it is
  /// about.
  Future<void> _write(Future<void> Function() action) => _last = _last.then((_) async {
        await load();
        try {
          await action();
        } catch (e) {
          LogService.error('StorageHistory', 'Cannot write it', err: e);
        }
        notifyListeners();
      });

  Future<void> _append(List<HistoryEntry> entries) async {
    for (final e in entries) {
      _byId[e.id] = e;
    }
    await (await _file()).writeAsString(
        entries.map((e) => '\n${jsonEncode(e.toJson())}').join(),
        mode: FileMode.append,
        flush: true);
  }

  /// Records what was done in one go, now.
  Future<void> add(List<HistoryEntry> entries, {String? run}) async {
    if (entries.isEmpty) return;
    final now = DateTime.now();
    String next() => '${now.microsecondsSinceEpoch}-${_ids++}';
    final shared = run ?? next();
    await _write(() => _append([
          for (final e in entries) e.copyWith(id: next(), run: shared, at: now),
        ]));
  }

  Future<void> markUndone(HistoryEntry entry) => _write(
      () => _append([(_byId[entry.id] ?? entry).copyWith(undone: DateTime.now())]));

  /// A library folder is somewhere else now.
  Future<void> moveAll(String Function(String) moved) => _write(() async {
        if (_byId.isEmpty) return;
        _byId.updateAll((_, e) => e.copyWith(moved: moved));
        await writeAtomic(await _file(),
            _byId.values.map((e) => jsonEncode(e.toJson())).join('\n'));
      });

  Future<void> clear() => _write(() async {
        _byId.clear();
        final file = await _file();
        if (await file.exists()) await file.delete();
      });
}
