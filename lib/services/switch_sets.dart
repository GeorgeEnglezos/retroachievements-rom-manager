import 'dart:isolate';
import 'dart:math' show max;

import 'package:path/path.dart' as p;

import 'space_finder.dart';
import 'switch_files.dart';
import 'switch_grouping.dart';
import 'switch_keys.dart';

/// One file of a Switch game, and what it is in it.
class SwitchPiece {
  final SwitchFile file;
  final TitlePart part;
  final int? version;

  /// The title id, uppercased; null when neither the file nor its name has it.
  final String? id;

  /// The id of the game it belongs to. Known for a file with several titles
  /// too; null when they are of several games.
  final String? game;

  const SwitchPiece(this.file, this.part, this.version, this.id, this.game);
}

/// The files of [files] that could be one file per game: for each game the
/// base, its newest update and its DLC. Then why others can't be, and the
/// updates there are newer ones of. [files] may be a whole system's; a
/// game's updates and DLC can be in other folders than the game.
(List<SpaceItem>, Map<LeftOut, int>, List<SpaceItem>) switchSets(
    Map<String, int> files,
    {SwitchKeys? keys}) {
  final items = <SpaceItem>[], old = <SpaceItem>[];
  final leftOut = <LeftOut, int>{};
  for (final pieces in _byGame(files.keys, keys).values) {
    final (item, why) = _combinable(pieces);
    if (item != null) items.add(item);
    if (why != null) leftOut.update(why, (n) => n + 1, ifAbsent: () => 1);
    final game = pieces.map((x) => x.game).nonNulls.firstOrNull;
    if (_oldUpdates(pieces, game) case final found?) old.add(found);
  }
  return (items, leftOut, old);
}

/// What a game's page can say and do about its files.
typedef SwitchOverview = ({
  /// What [SpaceAction.combine] would work on, or null.
  SpaceItem? item,
  LeftOut? why,

  /// What [SpaceAction.oldUpdates] would delete, or null.
  SpaceItem? old,

  /// What is in the game's file, when RARM combined it, and the room those
  /// files take on their own.
  List<SwitchContent>? inside,
  int originalsSize,

  /// The files there are now: the game, the updates from old to new, the DLC.
  List<({String path, TitlePart part, int? version, int size})> pieces,
});

Future<SwitchOverview> switchOverview(List<String> paths, {SwitchKeys? keys}) =>
    Isolate.run(() {
      final pieces = [
        for (final path in paths) ?_piece(path, keys),
      ];
      final (item, why) = _combinable(pieces);
      final game = pieces.where((x) => x.part == TitlePart.base).firstOrNull;
      final inside = game == null ? null : combinedContents(game.file.path);
      final originals = inside == null ? null : originalFiles(game!.file.path);
      pieces.sort((a, b) => a.part != b.part
          ? a.part.index - b.part.index
          : (a.version ?? 0).compareTo(b.version ?? 0));
      return (
        item: item,
        why: why,
        old: _oldUpdates(
            pieces, game?.game ?? pieces.map((x) => x.game).nonNulls.firstOrNull),
        inside: inside,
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

/// What a game's file holds besides the game. [unknown] counts the titles that
/// are an update or DLC, without it being known which.
typedef SwitchHolds = ({bool update, String? version, int dlc, int unknown});

/// Null when the file at [path] can't be read, or holds several games.
Future<SwitchHolds?> switchHolds(String path, {String? keysPath}) =>
    Isolate.run(() {
      final file = readSwitchFile(path);
      if (file == null || file.titles == 0) return null;
      if (file.isCombined) {
        final parts = combinedContents(path);
        if (parts == null) return null;
        final update = parts.indexWhere((c) => c.part == TitlePart.update);
        return (
          update: update >= 0,
          version: update < 0
              ? null
              : switchVersionName(originalFiles(path).$1[update]) ??
                  _versionName(parts[update].version),
          dlc: parts.where((c) => c.part == TitlePart.dlc).length,
          unknown: 0,
        );
      }
      final keys = keysPath == null ? null : SwitchKeys.read(keysPath);
      final read =
          keys == null ? const <SwitchTitle>[] : readSwitchTitles(file, keys);
      final all = read.length == file.titles;
      final ids = all ? [for (final t in read) t.id] : file.ticketIds.toList();
      if (ids.map(_gameOf).toSet().length > 1) return null;
      int count(TitlePart part) => all
          ? read.where((t) => t.part == part).length
          : ids.where((id) => switchPart('[$id].nsp') == part).length;
      final updates = count(TitlePart.update), dlc = count(TitlePart.dlc);
      return (
        update: updates > 0,
        version: _versionName(
            read.where((t) => t.part == TitlePart.update).lastOrNull?.version),
        dlc: dlc,
        // One of them is the game. Tickets leave out the titles without one.
        unknown: all ? 0 : max(0, file.titles - 1 - updates - dlc),
      );
    });

String? _versionName(int? version) => version == null || version == 0
    ? null
    : switchVersionName('[v$version].nsp');

final _wildcardId = RegExp(r'\[[0-9a-fA-F]{12}[0-9a-fA-F]*[xX]+[0-9a-fA-F]*\]');

Map<String, String> _names(Iterable<String> paths) =>
    switchGroupKeys(paths.map(p.basename));

String? _gameOf(String id) => switchGroupKey('[$id].nsp');

/// Null for what can't be read, and for a file whose name only says which DLC
/// it is for with an x: it is no title of its own.
SwitchPiece? _piece(String path, SwitchKeys? keys) {
  final name = p.basename(path);
  if (_wildcardId.hasMatch(name)) return null;
  final file = readSwitchFile(path);
  if (file == null) return null;
  final read = keys == null ? const <SwitchTitle>[] : readSwitchTitles(file, keys);
  final main = read.length == file.titles ? read.firstOrNull : null;
  final id = main?.id ?? switchFileId(name, file.entries.map((e) => e.name));
  // All that the file says itself; its name only counts when that is nothing.
  final said = {for (final t in read) t.id, ...file.ticketIds};
  final games = (said.isEmpty ? {?id} : said).map(_gameOf).toSet();
  return SwitchPiece(
    file,
    // The ids say it the same way in a name as in a ticket.
    main?.part ?? switchPart(id == null ? name : '[$id].nsp'),
    main?.version ?? switchVersion(name),
    id,
    games.length == 1 ? games.single : null,
  );
}

/// Files with no id of their own are put with the game their name says. They
/// are never combined with it, but it can be said why.
Map<String, List<SwitchPiece>> _byGame(
    Iterable<String> paths, SwitchKeys? keys) {
  final folders = <String, List<String>>{};
  for (final path in paths) {
    folders.putIfAbsent(p.dirname(path), () => []).add(path);
  }
  final out = <String, List<SwitchPiece>>{};
  for (final MapEntry(key: folder, value: there) in folders.entries) {
    final names = _names(there);
    final pieces = [for (final path in there) ?_piece(path, keys)];
    String named(SwitchPiece x) => names[p.basename(x.file.path)] ?? '';
    String title(SwitchPiece x) =>
        'name:${switchDisplayTitle(p.basename(x.file.path)).toLowerCase()}';
    final games = {
      for (final x in pieces) title(x): ?x.game,
      for (final x in pieces)
        if (x.part == TitlePart.base) named(x): ?x.game,
    };
    for (final x in pieces) {
      final key = x.game ?? games[named(x)] ?? '$folder|${named(x)}';
      out.putIfAbsent(key, () => []).add(x);
    }
  }
  return out;
}

/// The updates of [game] there is a newer one of, as a file or in the game's
/// combined one. Null when there are none.
SpaceItem? _oldUpdates(List<SwitchPiece> pieces, String? game) {
  final versions = <int>[];
  final updates = <SwitchPiece>[];
  for (final x in pieces) {
    if (game == null || x.game != game) continue;
    if (x.part == TitlePart.base && x.file.isCombined) {
      versions.addAll([
        for (final c in combinedContents(x.file.path) ?? const <SwitchContent>[])
          if (c.part == TitlePart.update) ?c.version,
      ]);
    }
    final version = x.version;
    if (x.part != TitlePart.update || version == null) continue;
    versions.add(version);
    // One that holds DLC too is more than an old update.
    if (x.file.titles == 1) {
      updates.add(x);
    }
  }
  if (updates.isEmpty) return null;
  final newest = versions.reduce(max);
  final newer = updates
          .where((u) => u.version == newest)
          .map((u) => switchVersionName(p.basename(u.file.path)))
          .firstOrNull ??
      'v${newest ~/ 65536}';
  final old = [
    for (final u in updates)
      if (u.version! < newest)
        (
          path: u.file.path,
          version: u.version!,
          size: u.file.size,
          newer: newer
        ),
  ]..sort((a, b) => a.version.compareTo(b.version));
  return old.isEmpty ? null : SpaceItem.oldUpdates(old);
}

/// What of [pieces] can be one file, and why others of them can't. Only what
/// has the game's own id goes in.
(SpaceItem?, LeftOut?) _combinable(List<SwitchPiece> pieces) {
  final bases = pieces.where((x) => x.part == TitlePart.base);
  if (bases.isEmpty || pieces.length < 2) return (null, null);
  final unknown =
      pieces.any((x) => x.game == null) ? LeftOut.idUnknown : null;
  final game = bases.where((x) => x.game != null).firstOrNull;
  if (game == null) return (null, unknown);
  final rest =
      pieces.where((x) => x != game && x.game == game.game).toList();
  // Two copies: which one would it be?
  if (rest.any((x) => x.part == TitlePart.base)) return (null, LeftOut.twoGames);
  final inside = game.file.isCombined ? combinedContents(game.file.path) : null;
  if (inside != null) {
    // What is in it already stays where it is.
    final there = {for (final e in game.file.entries) e.name.toLowerCase()};
    final dlc = {
      for (final c in inside)
        if (c.part == TitlePart.dlc) ?c.id,
    };
    // ponytail: a newer version of a DLC that is inside stays out too; putting
    // it in its place needs what keepUpdate does, per title.
    rest.removeWhere((x) =>
        x.part == TitlePart.dlc && dlc.contains(x.id) ||
        x.file.titles > 0 &&
            x.file.entries
                .map((e) => e.name.toLowerCase())
                .where((n) => n.endsWith('.nca'))
                .every(there.contains));
  }
  if (rest.isEmpty) return (null, unknown);
  if (inside == null && game.file.titles > 1) {
    return (null, LeftOut.holdsMore);
  }
  if (rest.any((x) => x.file.isCartridge || x.file.isCombined)) {
    return (null, LeftOut.cartridgeUpdate);
  }

  // Of each title the newest. The others stay where they are.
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
    // One that holds DLC too can't be passed over for a newer update.
    if (same.any((x) => x.file.titles != 1)) return (null, LeftOut.whichIsNew);
    final copies = _contents(same.first);
    if (same.every((x) => _contents(x) == copies)) {
      kept.add(same.first);
      continue;
    }
    if (same.any((x) => x.version == null)) return (null, LeftOut.whichIsNew);
    same.sort((a, b) => b.version!.compareTo(a.version!));
    if (same[0].version == same[1].version) return (null, LeftOut.whichIsNew);
    kept.add(same.first);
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
    }
  }
  if (kept.isEmpty) return (null, unknown);

  kept.sort((a, b) => a.part != b.part
      ? a.part.index - b.part.index
      : compareSwitchParts(
          p.basename(a.file.path), p.basename(b.file.path)));
  final needs = [game, ...kept].fold(0, (s, x) => s + x.file.end);
  final parts = [
    (
      path: game.file.path,
      content: (part: TitlePart.base, version: game.version, id: game.id),
      keepUpdate: keepUpdate,
    ),
    for (final x in kept)
      (
        path: x.file.path,
        content: (part: x.part, version: x.version, id: x.id),
        keepUpdate: true,
      ),
  ];
  final bytes = [game, ...kept].fold(0, (s, x) => s + x.file.size);
  return (
    SpaceItem([for (final s in parts) s.path],
        bytes: bytes, saving: bytes - needs, parts: parts, inside: inside),
    unknown
  );
}

/// The names of its files, which are made from what is in them.
String _contents(SwitchPiece x) =>
    ([for (final e in x.file.entries) e.name]..sort()).join('|');
