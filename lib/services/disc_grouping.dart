import 'package:path/path.dart' as p;

import '../models/rom_result.dart';
import 'n3ds_files.dart';
import 'switch_grouping.dart';
import 'title_parts.dart';

/// One listing entry: a single ROM, a multi-disc set (2+ discs of the same
/// game), or the files of one Switch or 3DS title. [discs] is sorted by disc number
/// (or by part, for a title); length is always >= 1.
class DiscGroup {
  final List<RomResult> discs;

  /// True when [discs] are the parts of one title (base + updates +
  /// DLC) rather than discs of one game. They are not interchangeable: only
  /// the base part boots.
  final bool isTitle;

  const DiscGroup(this.discs, {this.isTitle = false});

  bool get isMultiDisc => discs.length > 1;

  /// Prefer a matched disc so the row shows box art; else the first disc. A
  /// title always leads with its base part, the only bootable file, so
  /// the row's play/launch path targets something that runs.
  RomResult get representative => isTitle
      ? discs.first
      : discs.firstWhere(
          (r) => r.status == RomStatus.supported,
          orElse: () => discs.first,
        );

  int get totalSize => discs.fold(0, (sum, r) => sum + (r.fileSize ?? 0));
}

// (Disc 1) / (Disc 2 of 3) / [Disk 2] / (CD1) / (CD-2), Redump/No-Intro style.
// Requires digits right after disc/disk/cd so "Disco Volante" doesn't match.
final _discToken = RegExp(
  r'\s*[\(\[]\s*(?:dis[ck]|cd)\s*-?\s*(\d+)(?:\s*of\s*\d+)?\s*[\)\]]',
  caseSensitive: false,
);

/// The disc number in [fileName], or null if it carries no disc token.
int? discNumber(String fileName) {
  final m = _discToken.firstMatch(fileName);
  return m == null ? null : int.parse(m.group(1)!);
}

/// [fileName] with its disc token removed (extension kept). Used for the group
/// title and to match sibling discs.
String stripDiscToken(String fileName) => fileName
    .replaceFirst(_discToken, '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

// Group key per path: dir + normalized base (token stripped), dir + Switch
// title key, or the game a 3DS file names in its header, whichever folder it is
// in; two files group only when both match. A path that can join no
// group has no entry.
Map<String, ({String key, bool isTitle})> _groupKeys(
    Iterable<String> filePaths) {
  final byDir = <String, List<String>>{};
  for (final path in filePaths) {
    byDir.putIfAbsent(p.dirname(path).toLowerCase(), () => []).add(path);
  }
  final out = <String, ({String key, bool isTitle})>{};
  byDir.forEach((dir, paths) {
    final sw = switchGroupKeys(paths.map(p.basename));
    for (final path in paths) {
      final name = p.basename(path);
      final swKey = sw[name];
      final n3ds = n3dsFile(path);
      if (n3ds != null) {
        out[path] = (key: '3ds:${n3ds.groupKey}', isTitle: true);
      } else if (discNumber(name) != null) {
        out[path] = (
          key: '$dir|${stripDiscToken(name).toLowerCase()}',
          isTitle: false,
        );
      } else if (swKey != null) {
        out[path] = (key: '$dir|switch:$swKey', isTitle: true);
      }
    }
  });
  return out;
}

/// How many listing entries [filePaths] make: a multi-disc set or a Switch or
/// 3DS title (base + updates + DLC) counts once. Equals `groupDiscs(...).length`.
int gameCount(List<String> filePaths) {
  final keys = _groupKeys(filePaths);
  return filePaths.length -
      keys.length +
      {for (final k in keys.values) k.key}.length;
}

/// Collapses multi-disc sets and Switch and 3DS titles (base + updates + DLC) in
/// [roms] into single [DiscGroup]s, preserving the input order (a set appears at its
/// first member's position). Files with no disc token and no Switch title id,
/// and lone members with no siblings, stay as singleton groups.
List<DiscGroup> groupDiscs(List<RomResult> roms) {
  final keys = _groupKeys(roms.map((r) => r.filePath));
  final buckets = <String, List<RomResult>>{};
  for (final r in roms) {
    final k = keys[r.filePath];
    if (k != null) buckets.putIfAbsent(k.key, () => []).add(r);
  }
  final multi = {
    for (final e in buckets.entries)
      if (e.value.length > 1) e.key,
  };
  final emitted = <String>{};
  final out = <DiscGroup>[];
  for (final r in roms) {
    final k = keys[r.filePath];
    if (k != null && multi.contains(k.key)) {
      if (emitted.add(k.key)) {
        final members = [...buckets[k.key]!]
          ..sort(k.isTitle
              ? (a, b) => compareTitleParts(a.filePath, b.filePath)
              : (a, b) => (discNumber(a.fileName) ?? 0)
                  .compareTo(discNumber(b.fileName) ?? 0));
        out.add(DiscGroup(members, isTitle: k.isTitle));
      }
    } else {
      out.add(DiscGroup([r]));
    }
  }
  return out;
}
