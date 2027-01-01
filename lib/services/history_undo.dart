import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'cartridge_trim.dart';
import 'recycle_bin.dart';
import 'scraper/rom_path_key.dart';
import 'storage_history.dart';
import 'switch_files.dart';

/// How a change can be taken back.
enum UndoWay {
  /// Fill the file up to the size of its cartridge.
  spaceBack,

  /// Make separate files of a combined one.
  split,

  /// The original is still in the recycle bin.
  fromBin,

  /// The converter makes the original again from the smaller file.
  convertBack,
}

/// What can be taken back of [entries] right now, by entry. Goes by the files as
/// they are, not by what was recorded: they can have changed since.
Future<Map<HistoryEntry, UndoWay>> findUndo(List<HistoryEntry> entries,
    {Future<Map<String, BinnedFile>> Function(Map<String, int>) inBin =
        findInRecycleBin}) async {
  final binned = await inBin({
    for (final e in entries)
      if (e.undone == null &&
          const {HistoryKind.deleted, HistoryKind.toChd, HistoryKind.toRvz}
              .contains(e.kind))
        ...e.from,
  });
  final ways = await Isolate.run(() => _ways(entries, binned));
  return {
    for (final (i, way) in ways.indexed)
      entries[i]: ?way,
  };
}

List<UndoWay?> _ways(
    List<HistoryEntry> entries, Map<String, BinnedFile> binned) {
  final ways = List<UndoWay?>.filled(entries.length, null);
  // Only the latest of what was done to a file twice.
  final seen = <String>{};
  for (var i = entries.length - 1; i >= 0; i--) {
    final e = entries[i];
    if (e.undone != null) continue;
    try {
      ways[i] = _way(e, binned, () => seen.add('${e.kind} ${romPathKey(e.path)}'));
    } on Exception {
      // Unreadable: nothing to offer.
    }
  }
  return ways;
}

UndoWay? _way(
    HistoryEntry e, Map<String, BinnedFile> binned, bool Function() latest) {
  bool isFile(String path) => File(path).existsSync();
  bool allInBin() =>
      e.from.isNotEmpty &&
      e.from.keys.every((f) => binned.containsKey(romPathKey(f)) && !isFile(f));
  switch (e.kind) {
    case HistoryKind.trimmed:
      return isFile(e.path) && latest() && trimmedSpace(e.path) > 0
          ? UndoWay.spaceBack
          : null;
    case HistoryKind.combined:
      return isFile(e.path) &&
              latest() &&
              (readSwitchFile(e.path)?.isCombined ?? false)
          ? UndoWay.split
          : null;
    case HistoryKind.deleted:
      return latest() && allInBin() ? UndoWay.fromBin : null;
    case HistoryKind.toChd || HistoryKind.toRvz:
      if (!isFile(e.path) || !latest()) return null;
      if (allInBin()) return UndoWay.fromBin;
      return e.from.keys.any(isFile) ? null : UndoWay.convertBack;
    case HistoryKind.firstScan ||
          HistoryKind.added ||
          HistoryKind.gone ||
          HistoryKind.fixed ||
          HistoryKind.split:
      return null;
  }
}

/// The games among [files] (path to system) that are trimmed without a record
/// of it: before there was a history, or by another program.
Future<List<HistoryEntry>> findTrimmed(Map<String, String> files) {
  final cartridges = {
    for (final MapEntry(key: path, value: system) in files.entries)
      if (const {'.xci', '.cci', '.3ds'}
          .contains(p.extension(path).toLowerCase()))
        path: system,
  };
  if (cartridges.isEmpty) return Future.value(const []);
  return Isolate.run(() {
    final out = <HistoryEntry>[];
    for (final MapEntry(key: path, value: system) in cartridges.entries) {
      try {
        final missing = trimmedSpace(path);
        if (missing == 0) continue;
        final size = File(path).lengthSync();
        out.add(HistoryEntry(
            kind: HistoryKind.trimmed,
            systemPath: system,
            path: path,
            before: size + missing,
            after: size));
      } on Exception {
        // Unreadable: nothing to say about it.
      }
    }
    return out;
  });
}
