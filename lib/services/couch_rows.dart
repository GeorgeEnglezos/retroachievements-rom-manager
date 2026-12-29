import '../models/rom_result.dart';
import '../strings.dart';
import 'disc_grouping.dart';

/// One labelled shelf of games for a big-picture content tab.
typedef CouchRow = ({String title, List<RomResult> games});

/// Play Next's shelves: one row per console, plus a merged "All consoles" row.
/// Every row is ordered hottest-first (most casual players). Games with no
/// console name collect under "Other". A multi-disc set is one entry, as in the
/// Library.
({List<CouchRow> consoles, CouchRow overall}) playNextRows(
    List<RomResult> roms) {
  final games = [for (final g in groupDiscs(roms)) g.representative];
  final byName = <String, List<RomResult>>{};
  for (final g in games) {
    final name = (g.consoleName == null || g.consoleName!.isEmpty)
        ? PlayNextRowStrings.other
        : g.consoleName!;
    (byName[name] ??= []).add(g);
  }
  for (final list in byName.values) {
    list.sort(_hottest);
  }
  final names = byName.keys.toList()
    // Folders without a known console go last, after the named ones.
    ..sort((a, b) {
      final other = PlayNextRowStrings.other;
      if ((a == other) != (b == other)) return a == other ? 1 : -1;
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
  final overall = [...games]..sort(_hottest);
  return (
    consoles: [for (final n in names) (title: n, games: byName[n]!)],
    overall: (title: PlayNextRowStrings.allConsoles, games: overall),
  );
}

// Most casual players first.
int _hottest(RomResult a, RomResult b) =>
    (b.numPlayersCasual ?? 0).compareTo(a.numPlayersCasual ?? 0);
