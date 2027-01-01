import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'space_finder.dart';
import 'switch_files.dart';
import 'switch_grouping.dart';

/// One file of a Switch game, and what it is in it.
class SwitchPiece {
  final SwitchFile file;
  final TitlePart part;
  final int? version;

  /// The title id, uppercased; null when neither the file nor its name has it.
  final String? id;

  const SwitchPiece(this.file, this.part, this.version, this.id);
}

/// The files of [files] that could be one file per game: for each game the
/// base, its newest update and its DLC. [files] may be a whole system's; a
/// game's updates and DLC can be in other folders than the game.
(List<SpaceItem>, Map<LeftOut, int>) switchSets(Map<String, int> files) {
  final items = <SpaceItem>[];
  final leftOut = <LeftOut, int>{};
  for (final pieces in _byGame(files.keys).values) {
    final (item, why) = _combinable(pieces, files);
    if (item != null) items.add(item);
    if (why != null) leftOut.update(why, (n) => n + 1, ifAbsent: () => 1);
  }
  return (items, leftOut);
}

/// What a game's page can say and do about its files.
typedef SwitchOverview = ({
  /// What [SpaceAction.combine] would work on, or null.
  SpaceItem? item,
  LeftOut? why,

  /// What is in the game's file, when RARM combined it, the name its update
  /// had, and the room those files take on their own.
  List<SwitchContent>? inside,
  String? insideUpdate,
  int originalsSize,

  /// The files there are now: the game, the updates from old to new, the DLC.
  List<({String path, TitlePart part, int? version, int size})> pieces,
});

Future<SwitchOverview> switchOverview(List<String> paths) => Isolate.run(() {
      final pieces = [
        for (final path in paths) ?_piece(path),
      ];
      final (item, why) = _combinable(
          pieces, {for (final x in pieces) x.file.path: x.file.size});
      final game = pieces.where((x) => x.part == TitlePart.base).firstOrNull;
      final inside = game == null ? null : combinedContents(game.file.path);
      final originals = inside == null ? null : originalFiles(game!.file.path);
      pieces.sort((a, b) => a.part != b.part
          ? a.part.index - b.part.index
          : (a.version ?? 0).compareTo(b.version ?? 0));
      return (
        item: item,
        why: why,
        inside: inside,
        insideUpdate: switch (
            inside?.indexWhere((c) => c.part == TitlePart.update) ?? -1) {
          -1 => null,
          final i => originals!.$1[i],
        },
        originalsSize: originals?.$2 ?? 0,
        pieces: [
          for (final x in pieces)
            (
              path: x.file.path,
              part: x.part,
              version: x.version,
              size: x.file.size,
            ),
        ],
      );
    });

final _wildcardId = RegExp(r'\[[0-9a-fA-F]{12}[0-9a-fA-F]*[xX]+[0-9a-fA-F]*\]');

String? _idIn(SwitchFile file) {
  // A file with several titles has the ids of several.
  if (file.titles == 1 && file.ticketIds.length == 1) {
    return file.ticketIds.single;
  }
  return switchTitleId(p.basename(file.path));
}

Map<String, String> _names(Iterable<String> paths) =>
    switchGroupKeys(paths.map(p.basename));

/// Null for what can't be read, and for a file whose name only says which DLC
/// it is for with an x: it is no title of its own.
SwitchPiece? _piece(String path) {
  final name = p.basename(path);
  if (_wildcardId.hasMatch(name)) return null;
  final file = readSwitchFile(path);
  if (file == null) return null;
  final id = _idIn(file);
  return SwitchPiece(
    file,
    // The ids say it the same way in a name as in a ticket.
    id == null ? switchPart(name) : switchPart('[$id].nsp'),
    switchVersion(name),
    id,
  );
}

Map<String, List<SwitchPiece>> _byGame(Iterable<String> paths) {
  final folders = <String, List<String>>{};
  for (final path in paths) {
    folders.putIfAbsent(p.dirname(path), () => []).add(path);
  }
  final out = <String, List<SwitchPiece>>{};
  for (final MapEntry(key: folder, value: there) in folders.entries) {
    final keys = _names(there);
    final pieces = [for (final path in there) ?_piece(path)];
    String named(SwitchPiece x) => keys[p.basename(x.file.path)] ?? '';
    String? known(SwitchPiece x) {
      final id = x.id ?? x.file.ticketIds.firstOrNull;
      return id == null ? null : switchGroupKey('[$id].nsp');
    }

    // A file with no id of its own goes by its name to a game that may have
    // one.
    final games = {
      for (final x in pieces)
        if (x.part == TitlePart.base) named(x): ?known(x),
    };
    for (final x in pieces) {
      final key = known(x) ??
          games[named(x)] ??
          (named(x).startsWith('name:') ? '$folder|${named(x)}' : named(x));
      out.putIfAbsent(key, () => []).add(x);
    }
  }
  return out;
}

(SpaceItem?, LeftOut?) _combinable(
    List<SwitchPiece> pieces, Map<String, int> files) {
  final games = pieces.where((x) => x.part == TitlePart.base).toList();
  if (games.isEmpty || pieces.length < 2) return (null, null);
  // Two copies: which one would it be?
  if (games.length > 1) return (null, LeftOut.twoGames);
  final game = games.single;
  final rest = pieces.where((x) => x != game).toList();
  final inside = game.file.isCombined ? combinedContents(game.file.path) : null;
  if (inside == null && game.file.titles > 1) {
    return (null, LeftOut.holdsMore);
  }
  if (rest.any((x) => x.file.isCartridge || x.file.isCombined)) {
    return (null, LeftOut.cartridgeUpdate);
  }

  // Of each title the newest.
  final old = <SwitchPiece>[];
  final kept = <SwitchPiece>[];
  final byTitle = <String, List<SwitchPiece>>{};
  for (final x in rest) {
    byTitle
        .putIfAbsent(
            x.part == TitlePart.update
                ? 'update'
                : x.file.titles == 1 && x.id != null
                    ? x.id!
                    : x.file.path,
            () => [])
        .add(x);
  }
  for (final same in byTitle.values) {
    if (same.length == 1) {
      kept.add(same.single);
      continue;
    }
    // One that holds DLC too can't be dropped for a newer update.
    if (same.any((x) => x.file.titles != 1)) return (null, LeftOut.whichIsNew);
    final copies = _contents(same.first);
    if (same.every((x) => _contents(x) == copies)) {
      kept.add(same.first);
      old.addAll(same.skip(1));
      continue;
    }
    if (same.any((x) => x.version == null)) return (null, LeftOut.whichIsNew);
    same.sort((a, b) => b.version!.compareTo(a.version!));
    if (same[0].version == same[1].version) return (null, LeftOut.whichIsNew);
    kept.add(same.first);
    old.addAll(same.skip(1));
  }

  // A combined file with an update in it gets a new one in its place.
  var keepUpdate = true;
  final now = inside?.where((c) => c.part == TitlePart.update).firstOrNull;
  final next = kept.where((x) => x.part == TitlePart.update).firstOrNull;
  if (now != null && next != null) {
    if (now.version == null || next.version == null) {
      return (null, LeftOut.whichIsNew);
    }
    if (next.version! > now.version!) {
      keepUpdate = false;
    } else {
      kept.remove(next);
      old.add(next);
    }
  }
  if (kept.isEmpty) return (null, null);

  kept.sort((a, b) =>
      compareSwitchParts(p.basename(a.file.path), p.basename(b.file.path)));
  final needs = [game, ...kept].fold(0, (s, x) => s + x.file.end);
  final parts = [
    (
      path: game.file.path,
      content: (part: TitlePart.base, version: game.version),
      keepUpdate: keepUpdate,
    ),
    for (final x in kept)
      (
        path: x.file.path,
        content: (part: x.part, version: x.version),
        keepUpdate: true,
      ),
  ];
  final all = [for (final s in parts) s.path, for (final x in old) x.file.path];
  final bytes = all.fold(0, (s, f) => s + files[f]!);
  return (
    SpaceItem(all,
        bytes: bytes,
        saving: bytes > needs ? bytes - needs : 0,
        parts: parts,
        oldBytes: old.fold(0, (s, x) => s + x.file.size),
        inside: inside),
    null
  );
}

/// The names of its files, which are made from what is in them.
String _contents(SwitchPiece x) =>
    ([for (final e in x.file.entries) e.name]..sort()).join('|');
