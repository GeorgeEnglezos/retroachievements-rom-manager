import 'dart:io';
import 'disc_formats.dart';
import 'scan_settings.dart';
import 'storage_treemap.dart';

/// The scan filters applied while measuring storage, so the Storage tab hides
/// exactly what the rest of the app hides: ignored folders, excluded files, and
/// files whose extension isn't enabled. Passed into the `compute` isolate, so it
/// carries only plain sendable data.
class StorageFilter {
  final Set<String> ignoredLower;
  final Set<String> excludedLower;
  final Set<String> enabledExtensions;
  const StorageFilter(
      this.ignoredLower, this.excludedLower, this.enabledExtensions);

  /// A file worth counting, found while walking [root]: enabled extension, not
  /// excluded, and not inside an ignored subfolder.
  bool allowsFile(String path, String root) =>
      ScanSettings.hasEnabledExtension(path, enabledExtensions) &&
      !ScanSettings.isFileExcluded(path, excludedLower) &&
      !ScanSettings.isUnderIgnoredFolder(path, root, ignoredLower);

  /// An immediate subfolder to skip entirely (by name).
  bool isDirIgnored(String path) =>
      ScanSettings.isFolderIgnored(path, ignoredLower);
}

/// One [TreemapItem] per immediate child of [args].$1 (subfolders weighted
/// recursively), with [args].$2 applied so ignored folders, excluded files, and
/// non-ROM files never appear. Zero-byte children (a folder left with nothing
/// after filtering) are dropped. Top-level so it can run in `compute`.
Future<List<TreemapItem>> childSizes((String, StorageFilter) args) async {
  final (dirPath, filter) = args;
  final dir = Directory(dirPath);
  if (!await dir.exists()) return const [];

  final items = <TreemapItem>[];
  try {
    await for (final entity in dir.list(followLinks: false)) {
      final name = entity.uri.pathSegments
          .where((s) => s.isNotEmpty)
          .lastOrNull ??
          entity.path;
      if (entity is File) {
        if (!filter.allowsFile(entity.path, dirPath)) continue;
        items.add(TreemapItem(name, await _fileLength(entity),
            path: entity.path, isFile: true));
      } else if (entity is Directory) {
        if (filter.isDirIgnored(entity.path)) continue;
        final size = await _dirSize(entity, filter);
        if (size == 0) continue;
        items.add(TreemapItem(name, size, path: entity.path));
      }
    }
  } on FileSystemException {
    // Permission or transient IO error: return whatever we gathered so far.
  }
  return items;
}

/// Filtered on-disk size (recursive) for each path in [args].$1. Top-level so it
/// can run in `compute`; used for the storage root so system totals match the
/// drill-down (ignored/excluded/non-ROM files excluded from both).
Future<Map<String, int>> systemSizes((List<String>, StorageFilter) args) async {
  final (paths, filter) = args;
  final out = <String, int>{};
  for (final path in paths) {
    out[path] = await _dirSize(Directory(path), filter);
  }
  return out;
}

/// Uncompressed disc images per system path in [args].$1 (path to RA console
/// id), for the compression advisor. In a folder holding a .cue/.gdi sheet, the
/// sheet stands for its track files, so `games` counts each such set once.
/// Systems with no [DiscTarget] or no raw images are left out. Top-level so it
/// can run in `compute`.
Future<Map<String, ({int games, int bytes})>> uncompressedDiscs(
    (Map<String, int?>, StorageFilter) args) async {
  final (systems, filter) = args;
  final out = <String, ({int games, int bytes})>{};
  for (final MapEntry(key: path, value: consoleId) in systems.entries) {
    final target = DiscFormats.compressTargetFor(consoleId);
    if (target == null) continue;
    var games = 0, bytes = 0;
    // Tracks only count as games in folders with no sheet to stand for them.
    final sheetDirs = <String>{};
    final tracksPerDir = <String, int>{};
    try {
      await for (final entity
          in Directory(path).list(recursive: true, followLinks: false)) {
        if (entity is! File ||
            !filter.allowsFile(entity.path, path) ||
            !DiscFormats.isUncompressedDisc(entity.path, target)) {
          continue;
        }
        bytes += await _fileLength(entity);
        if (DiscFormats.isTrackFile(entity.path)) {
          tracksPerDir.update(entity.parent.path, (n) => n + 1,
              ifAbsent: () => 1);
        } else {
          games++;
          if (DiscFormats.isCueSheet(entity.path)) {
            sheetDirs.add(entity.parent.path);
          }
        }
      }
    } on FileSystemException {
      // Unreadable or missing folder: keep whatever was counted.
    }
    // ponytail: a sheet hides every track in its folder, so a loose .bin next
    // to another game's .cue goes uncounted; parse the sheets if that matters.
    for (final MapEntry(key: dir, value: n) in tracksPerDir.entries) {
      if (!sheetDirs.contains(dir)) games += n;
    }
    if (games > 0) out[path] = (games: games, bytes: bytes);
  }
  return out;
}

/// Recursive total of every allowed file under [dir]. Files inside ignored
/// subfolders, excluded files, and non-ROM extensions are skipped; unreadable
/// entries too.
Future<int> _dirSize(Directory dir, StorageFilter filter) async {
  var total = 0;
  try {
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      if (!filter.allowsFile(entity.path, dir.path)) continue;
      total += await _fileLength(entity);
    }
  } on FileSystemException {
    // Skip subtrees we cannot read.
  }
  return total;
}

Future<int> _fileLength(File file) async {
  try {
    return await file.length();
  } on FileSystemException {
    return 0;
  }
}

/// One row of the compression advisor: a system's raw disc images, what
/// format they would convert to and the rough saving.
typedef CompressionAdvice = ({
  String path,
  int games,
  int bytes,
  DiscTarget target,
  int saving,
});

/// Turns [uncompressedDiscs]' output into advisor rows, largest saving first.
/// Systems whose console ([consoleIds]) has no [DiscTarget] are left out.
List<CompressionAdvice> compressionAdvice(
  Map<String, ({int games, int bytes})> discs,
  Map<String, int?> consoleIds,
) =>
    [
      for (final MapEntry(key: path, value: d) in discs.entries)
        if (DiscFormats.compressTargetFor(consoleIds[path]) case final t?)
          (
            path: path,
            games: d.games,
            bytes: d.bytes,
            target: t,
            saving: t.estimatedSaving(d.bytes),
          ),
    ]..sort((a, b) => b.saving.compareTo(a.saving));
