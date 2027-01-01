import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'disc_formats.dart';
import 'history_undo.dart';
import 'n3ds_files.dart';
import 'cartridge_trim.dart';
import 'rom_name.dart';
import 'scraper/rom_path_key.dart';
import 'storage_history.dart';
import 'storage_scanner.dart';
import 'switch_files.dart';
import 'switch_keys.dart';
import 'switch_sets.dart';

/// What the Storage page can do to a system's games to free up space.
enum SpaceAction {
  /// Cut the empty space at the end of 3DS cartridge images.
  trim,

  /// Correct 3DS games wrongly marked as encrypted. Frees nothing.
  fixMark,
  toRvz,
  toChd,

  /// Put a Switch game, its update and its DLC in one file.
  combine,

  /// Delete updates a game has a newer one of.
  oldUpdates,

  /// Make the files that went into one again. Never listed, only offered for a
  /// single game.
  split,

  /// Take back what one of the others did, or a deletion. Started from the
  /// history, and listed nowhere else.
  undo;

  bool get converts => this == toRvz || this == toChd;
}

/// An update there is a newer one of, which is called [newer].
typedef OldUpdate = ({String path, int version, int size, String newer});

/// One game an action can work on.
class SpaceItem {
  /// The file that is the game, then the ones that belong to it: a .cue sheet
  /// and its tracks.
  final List<String> files;
  final int bytes;

  /// Exact for [SpaceAction.trim], an estimate for the conversions.
  final int saving;

  /// For [SpaceAction.combine]: what goes in the new file, the game first.
  final List<SwitchSource> parts;

  /// What the game's file holds already, when it is a combined one.
  final List<SwitchContent>? inside;

  /// For [SpaceAction.split]: name the files after the game, with their title
  /// ids and versions, instead of as they were.
  final bool tidyNames;

  /// For [SpaceAction.oldUpdates]: the same as [files], from old to new.
  final List<OldUpdate> old;

  /// For [SpaceAction.undo]: what to take back, and how.
  final HistoryEntry? entry;
  final UndoWay? way;

  const SpaceItem(this.files,
      {required this.bytes,
      required this.saving,
      this.parts = const [],
      this.inside,
      this.tidyNames = false,
      this.entry,
      this.way})
      : old = const [];

  /// [old] can be some of those of a listed game: only they are deleted.
  SpaceItem.oldUpdates(this.old)
      : files = [for (final o in old) o.path],
        bytes = old.fold(0, (s, o) => s + o.size),
        saving = old.fold(0, (s, o) => s + o.size),
        parts = const [],
        inside = null,
        tidyNames = false,
        entry = null,
        way = null;

  /// The room the new file takes.
  int get needs => bytes - saving;

  String get path => files.first;
}

/// Why a game isn't offered.
enum LeftOut {
  keepsSave,
  encrypted,
  inPlaylist,
  incomplete,
  converted,

  // For one file per game.
  twoGames,
  holdsMore,
  cartridgeUpdate,
  whichIsNew,
  idUnknown,
}

/// One line of the Storage panel: an action and the games it is for.
class SpaceAdvice {
  final String systemPath;
  final int consoleId;
  final SpaceAction action;
  final List<SpaceItem> items;
  final Map<LeftOut, int> leftOut;

  const SpaceAdvice({
    required this.systemPath,
    required this.consoleId,
    required this.action,
    required this.items,
    this.leftOut = const {},
  });

  int get saving => items.fold(0, (s, i) => s + i.saving);
}

const _n3dsConsoleId = 62;
const _switchConsoleId = -1;

/// Dreamcast sets can have a .gdi and a .cue for the same tracks; the .gdi
/// describes the disc better, so it comes first.
const _sheetTypes = ['gdi', 'cue'];
const _musicTypes = {'mp3', 'ogg', 'flac', 'wav'};

/// Where a converter writes, beside the game. Never listed as a game.
const convertingFolder = '.rarm-converting';

/// Everything that can free space in the systems of [args].$1 (path to RA
/// console id), the files RARM hides left out. The 3DS comes first, as it needs
/// no other program, then RVZ, then CHD, each largest saving first; one file per
/// game and old updates are last. Top-level so it can run in `compute`. With
/// [keys], Switch files say themselves what they are. `cleanUp` removes what a conversion left behind
/// when RARM was cut off; never pass it while one may be running.
Future<List<SpaceAdvice>> findSpace(
    (Map<String, int?>, StorageFilter, {bool cleanUp}) args,
    {SwitchKeys? keys}) async {
  final (systems, filter, :cleanUp) = args;
  final out = <SpaceAdvice>[];
  for (final MapEntry(key: path, value: id) in systems.entries) {
    if (id == null) continue;
    // Many converted Wii games can only be recognised with Dolphin at hand.
    final target =
        id == DiscFormats.wiiConsoleId ? null : DiscFormats.compressTargetFor(id);
    final cartridges = id == _n3dsConsoleId || id == _switchConsoleId;
    if (!cartridges && target == null) continue;
    final files = <String, int>{};
    final listed = <String>{};
    final sheets = <String>[], music = <String>[];
    final leftovers = <Directory>[];
    try {
      await for (final e
          in Directory(path).list(recursive: true, followLinks: false)) {
        if (e.path.contains(convertingFolder)) {
          if (cleanUp && e is Directory) leftovers.add(e);
          continue;
        }
        if (e is! File) continue;
        try {
          if (bareExtension(e.path) == 'm3u') {
            listed.addAll(_lines(e.path)
                .where((l) => !l.startsWith('#'))
                .map((l) => _beside(e.path, l)));
          } else if (filter.allowsFile(e.path, path)) {
            files[e.path] = await e.length();
          }
          // Read even when hidden: the tracks they name are no games.
          if (_sheetTypes.contains(bareExtension(e.path))) sheets.add(e.path);
          if (_musicTypes.contains(bareExtension(e.path))) {
            music.add(romPathKey(e.path));
          }
        } on FileSystemException {
          // Unreadable, or gone since: not offered.
        }
      }
    } on FileSystemException {
      // Unreadable or missing folder: keep whatever was found.
    }
    for (final d in leftovers) {
      try {
        await d.delete(recursive: true);
      } on FileSystemException {
        // Still in use; the next start tries again.
      }
    }
    if (id == _n3dsConsoleId) {
      out.addAll(await _n3ds(path, files));
    } else if (id == _switchConsoleId) {
      out.addAll(_switch(path, files, keys));
    } else {
      // Converted games would vanish from the library.
      if (!filter.allowsFile(p.join(path, 'a.${target!.name}'), path)) continue;
      out.add(_discs(path, id, target, files, listed, sheets, music));
    }
  }
  // Also why nothing could be done to a game.
  return out.where((a) => a.items.isNotEmpty || a.leftOut.isNotEmpty).toList()
    ..sort((a, b) => a.action != b.action
        ? a.action.index - b.action.index
        : b.saving.compareTo(a.saving));
}

Future<List<SpaceAdvice>> _n3ds(String system, Map<String, int> files) async {
  final trim = <SpaceItem>[], fix = <SpaceItem>[];
  final leftOut = <LeftOut, int>{};
  void skip(LeftOut why) => leftOut.update(why, (n) => n + 1, ifAbsent: () => 1);
  for (final MapEntry(key: path, value: size) in files.entries) {
    if (!isN3dsFile(path)) continue;
    try {
      final header = await readN3dsHeader(path, size, 0);
      if (header == null) continue;
      if (header.content == N3dsContent.mislabelled && header.markAt != null) {
        fix.add(SpaceItem([path], bytes: size, saving: 0));
      }
      final space = cartridgeSpace(path);
      if (space == null || size <= space.end) continue;
      if (space.savesThere) {
        skip(LeftOut.keepsSave);
      } else if (header.content == N3dsContent.encrypted) {
        skip(LeftOut.encrypted);
      } else if (looksLikeFiller(path, space.end, size)) {
        trim.add(SpaceItem([path], bytes: size, saving: size - space.end));
      }
    } on Exception {
      // Cut short or unreadable: nothing to offer.
    }
  }
  return [
    SpaceAdvice(
        systemPath: system,
        consoleId: _n3dsConsoleId,
        action: SpaceAction.trim,
        items: _largestFirst(trim),
        leftOut: leftOut),
    SpaceAdvice(
        systemPath: system,
        consoleId: _n3dsConsoleId,
        action: SpaceAction.fixMark,
        items: _largestFirst(fix)),
  ];
}

/// [findSpace] with the keys in the file at the second of [args], which is read
/// where it is used.
Future<List<SpaceAdvice>> findSpaceWithKeys(
        ((Map<String, int?>, StorageFilter, {bool cleanUp}), String?) args) =>
    findSpace(args.$1,
        keys: args.$2 == null ? null : SwitchKeys.read(args.$2!));

List<SpaceAdvice> _switch(
    String system, Map<String, int> files, SwitchKeys? keys) {
  final trim = <SpaceItem>[];
  for (final MapEntry(key: path, value: size) in files.entries) {
    try {
      final space = cartridgeSpace(path);
      if (space == null || size <= space.end) continue;
      if (looksLikeFiller(path, space.end, size)) {
        trim.add(SpaceItem([path], bytes: size, saving: size - space.end));
      }
    } on FileSystemException {
      // Unreadable: nothing to offer.
    }
  }
  final (sets, leftOut, old) = switchSets(files, keys: keys);
  return [
    SpaceAdvice(
        systemPath: system,
        consoleId: _switchConsoleId,
        action: SpaceAction.trim,
        items: _largestFirst(trim)),
    SpaceAdvice(
        systemPath: system,
        consoleId: _switchConsoleId,
        action: SpaceAction.combine,
        items: sets
          ..sort((a, b) => a.needs != b.needs
              ? b.needs.compareTo(a.needs)
              : a.path.compareTo(b.path)),
        leftOut: leftOut),
    SpaceAdvice(
        systemPath: system,
        consoleId: _switchConsoleId,
        action: SpaceAction.oldUpdates,
        items: _largestFirst(old)),
  ];
}

SpaceAdvice _discs(String system, int consoleId, DiscTarget target,
    Map<String, int> files, Set<String> listed, List<String> sheets,
    List<String> music) {
  final items = <SpaceItem>[];
  final leftOut = <LeftOut, int>{};
  void skip(LeftOut why) => leftOut.update(why, (n) => n + 1, ifAbsent: () => 1);
  final onDisk = {for (final f in files.keys) romPathKey(f): f};
  final targets = <String>{};

  void offer(List<String> set) {
    final made = '${p.withoutExtension(set.first)}.${target.name}';
    if (File(made).existsSync()) return skip(LeftOut.converted);
    // Two files that would become the same one: only the first.
    if (!targets.add(romPathKey(made))) return;
    // The playlist names this file, so the set would no longer start.
    if (set.any((f) => listed.contains(romPathKey(f)))) {
      return skip(LeftOut.inPlaylist);
    }
    final bytes = set.fold(0, (s, f) => s + (files[f] ?? _size(f)));
    if (bytes == 0) return;
    items.add(SpaceItem(set,
        bytes: bytes, saving: target.estimatedSaving(bytes)));
  }

  if (target == DiscTarget.chd) {
    // A sheet stands for the tracks it names.
    final sets = <List<String>>[];
    final ownerOf = <String, List<String>>{};
    final unread = <String>{};
    for (final sheet in [
      for (final ext in _sheetTypes)
        ...sheets.where((f) => bareExtension(f) == ext),
    ]) {
      final List<String> names;
      try {
        names = sheetTracks(sheet, _lines(sheet));
      } on FileSystemException {
        unread.add(p.dirname(sheet));
        continue;
      }
      final tracks = [
        for (final n in names) onDisk[_beside(sheet, n)] ?? p.join(p.dirname(sheet), n),
      ];
      final owner = tracks.isEmpty ? null : ownerOf[romPathKey(tracks.first)];
      if (owner != null) {
        owner.add(sheet);
        continue;
      }
      // A DVD isn't made of tracks: the one .iso its sheet names is the game.
      final set = DiscFormats.dvdConsoles.contains(consoleId) &&
              tracks.length == 1 &&
              bareExtension(tracks.single) == 'iso'
          ? [tracks.single, sheet]
          : [sheet, ...tracks.toSet()];
      // A track two sheets share can't go with either.
      final taken = tracks.any((t) => ownerOf.containsKey(romPathKey(t)));
      for (final t in tracks) {
        ownerOf.putIfAbsent(romPathKey(t), () => set);
      }
      if (!files.containsKey(sheet)) continue;
      if (tracks.isEmpty ||
          taken ||
          !tracks.every(
              (t) => p.isWithin(system, t) && File(t).existsSync())) {
        skip(LeftOut.incomplete);
      } else {
        sets.add(set);
      }
    }
    sets.forEach(offer);
    for (final f in files.keys) {
      if (bareExtension(f) != 'iso' || ownerOf.containsKey(romPathKey(f))) {
        continue;
      }
      // Its music is in files of its own, and no sheet says how they go
      // together: converted alone, the game would be silent.
      final stem = romPathKey(p.withoutExtension(f));
      if (unread.contains(p.dirname(f)) ||
          music.any((m) => m.startsWith(stem))) {
        skip(LeftOut.incomplete);
      } else {
        offer([f]);
      }
    }
  } else {
    for (final f in files.keys) {
      // NKit is skipped: RA can't hash it before or after conversion.
      if (const {'iso', 'gcm'}.contains(bareExtension(f)) &&
          !DiscFormats.isNkit(f)) {
        offer([f]);
      }
    }
  }
  return SpaceAdvice(
      systemPath: system,
      consoleId: consoleId,
      action: target == DiscTarget.chd ? SpaceAction.toChd : SpaceAction.toRvz,
      items: _largestFirst(items),
      leftOut: leftOut);
}

List<SpaceItem> _largestFirst(List<SpaceItem> items) => items
  ..sort((a, b) => a.saving != b.saving
      ? b.saving.compareTo(a.saving)
      : a.path.compareTo(b.path));

int _size(String path) {
  try {
    return File(path).lengthSync();
  } on FileSystemException {
    return 0;
  }
}

/// The key of the file [name] that [sheet] names, as it stands next to it.
String _beside(String sheet, String name) =>
    romPathKey(p.join(p.dirname(sheet), name.replaceAll('\\', p.separator)));

List<String> _lines(String path) {
  final bytes = File(path).readAsBytesSync();
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    text = latin1.decode(bytes);
  }
  return const LineSplitter()
      .convert(text)
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
}

final _cueFile = RegExp(r'^FILE\s+(?:"([^"]+)"|(\S+))', caseSensitive: false);
final _gdiTrack =
    RegExp(r'^\d+\s+\d+\s+\d+\s+\d+\s+(?:"([^"]+)"|(\S+))\s+\d+$');

/// The track files the lines of a .cue or .gdi [sheet] name.
List<String> sheetTracks(String sheet, List<String> lines) {
  final pattern = bareExtension(sheet) == 'gdi' ? _gdiTrack : _cueFile;
  return [
    for (final line in lines)
      if (pattern.firstMatch(line) case final m?) (m[1] ?? m[2])!,
  ];
}
