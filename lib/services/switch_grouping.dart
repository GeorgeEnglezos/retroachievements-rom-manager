import 'package:path/path.dart' as p;
import '../strings.dart';

/// Nintendo Switch dumps ship a game as several files: the base game, each
/// update, and every DLC, all separate .nsp/.xci carrying their own 16-hex
/// title id. Only the base file boots; emulators load updates and DLC through
/// it. These helpers let a title's files collapse into one listing entry the
/// way a multi-disc set does (see [DiscGroup] in disc_grouping.dart).

/// A file's role in its Switch or 3DS title, in display order.
enum TitlePart { base, update, dlc }

const _switchExtensions = {'.nsp', '.xci', '.nca', '.nro', '.nso'};

/// Whether [fileName] is a Switch container. Grouping is gated on this so no
/// other console's filenames can be collapsed by accident.
bool isSwitchFile(String fileName) =>
    _switchExtensions.contains(p.extension(fileName).toLowerCase());

// The title id, e.g. [0100AAA0BBBC4000]. Some dumpers write `x` for the low
// digits of a pack covering several DLC ids: [010015200002300x].
final _titleIdPattern = RegExp(r'\[([0-9a-fA-F]{12}[0-9a-fA-FxX]{4})\]');
// The update revision as Nintendo counts it, 65536 per release: [v196608].
final _versionPattern = RegExp(r'\[v(\d+)\]');
// The human version some dumpers print beside it: [1.12.0].
final _semverPattern = RegExp(r'\[(\d+\.\d+(?:\.\d+)?)\]');
// Every bracketed block; none of them belong in a displayed title.
final _bracketPattern = RegExp(r'\[[^\]]*\]');

/// The 16-hex title id in [fileName], uppercased, or null if it carries none.
String? switchTitleId(String fileName) => !isSwitchFile(fileName)
    ? null
    : _titleIdPattern.firstMatch(fileName)?.group(1)!.toUpperCase();

// The id's low 16 bits, where base, update and DLC differ. A wildcard `x`
// digit reads as 0. Null without a title id.
int? _idLow(String fileName) {
  final id = switchTitleId(fileName);
  return id == null
      ? null
      : int.parse(id.substring(12).replaceAll('X', '0'), radix: 16);
}

/// What [fileName] is within its title, read from the title id: a base id has
/// its low 13 bits clear, its update is that id + `800`, and each DLC is the
/// id + `1000` plus an index (so bit 12 marks DLC). Files with no title id
/// fall back to the `[Update]` / `[UPD]` / `DLC` markers dumpers add, and
/// default to [TitlePart.base] (a plain `Game.nsp` is the game).
TitlePart switchPart(String fileName) {
  final low = _idLow(fileName);
  if (low != null) {
    if (low & 0x1000 != 0) return TitlePart.dlc;
    return low & 0x800 != 0 ? TitlePart.update : TitlePart.base;
  }
  final lower = fileName.toLowerCase();
  if (lower.contains('[update]') || lower.contains('[upd]')) {
    return TitlePart.update;
  }
  return lower.contains('dlc') ? TitlePart.dlc : TitlePart.base;
}

/// The update revision in [fileName], or null when it carries no `[v…]`.
int? switchVersion(String fileName) {
  final m = _versionPattern.firstMatch(fileName);
  return m == null ? null : int.parse(m.group(1)!);
}

/// Key collapsing a title's base, updates and DLC into one group: the base
/// title id, which is any part's id with its low 13 bits cleared. Null without
/// a title id; [switchGroupKeys] covers those by name.
String? switchGroupKey(String fileName) {
  final low = _idLow(fileName);
  if (low == null) return null;
  final base = (low & 0xE000).toRadixString(16).toUpperCase().padLeft(4, '0');
  return '${switchTitleId(fileName)!.substring(0, 12)}$base';
}

/// Group key for every Switch file among one folder's [fileNames]. A file
/// with a title id uses [switchGroupKey]. One without is keyed by its cleaned
/// name, and an id-less update or DLC joins the base that carries that name,
/// or the single base whose name starts with it (`Game [Update]` beside
/// `Game + Expansion Pass`). Two bases that could both own it leave it alone.
// ponytail: name matching is a heuristic; reading the id from the file's own
// header is the upgrade if dumps without ids in the name become common.
Map<String, String> switchGroupKeys(Iterable<String> fileNames) {
  final names = fileNames.where(isSwitchFile).toList();
  String title(String n) => switchDisplayTitle(n).toLowerCase();
  final bases = {
    for (final n in names)
      if (switchPart(n) == TitlePart.base)
        title(n): switchGroupKey(n) ?? 'name:${title(n)}',
  };
  String byName(String n) {
    final t = title(n);
    if (switchPart(n) != TitlePart.base) {
      final exact = bases[t];
      if (exact != null) return exact;
      final longer = [
        for (final e in bases.entries)
          if (e.key.startsWith('$t ')) e.value,
      ];
      if (longer.length == 1) return longer.single;
    }
    return 'name:$t';
  }

  return {for (final n in names) n: switchGroupKey(n) ?? byName(n)};
}

/// Orders one title's files for display: base first (the bootable one), then
/// updates oldest to newest, then DLC.
int compareSwitchParts(String a, String b) {
  final byPart = switchPart(a).index.compareTo(switchPart(b).index);
  if (byPart != 0) return byPart;
  final byVersion = (switchVersion(a) ?? 0).compareTo(switchVersion(b) ?? 0);
  if (byVersion != 0) return byVersion;
  return a.toLowerCase().compareTo(b.toLowerCase());
}

/// [fileName] without its extension or any bracketed block, which is where the
/// title id, version and dumper tags all live.
String switchDisplayTitle(String fileName) =>
    p.basenameWithoutExtension(fileName)
        .replaceAll(_bracketPattern, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// The game's name for one title's [fileNames]: the base file's cleaned name,
/// else the update's. A folder holding only DLC has neither, so the name most
/// of its files share wins: dumpers prefix a DLC with its game, and one whose
/// own name sits in brackets cleans down to just the game.
String switchTitleName(List<String> fileNames) {
  final sorted = [...fileNames]..sort(compareSwitchParts);
  var best = switchDisplayTitle(sorted.first);
  if (switchPart(sorted.first) == TitlePart.dlc) {
    final counts = <String, int>{};
    for (final n in sorted) {
      final t = switchDisplayTitle(n);
      counts[t] = (counts[t] ?? 0) + 1;
      if (counts[t]! > counts[best]!) best = t;
    }
  }
  return best.isEmpty ? sorted.first : best;
}

/// Display labels for one title's [fileNames], index-aligned to the input.
/// DLC is numbered only when a title has more than one, so the common case
/// reads "DLC" rather than "DLC 1".
List<String> switchPartLabels(List<String> fileNames) {
  final numberDlc =
      fileNames.where((f) => switchPart(f) == TitlePart.dlc).length > 1;
  var dlc = 0;
  return [
    for (final name in fileNames)
      switch (switchPart(name)) {
        TitlePart.base => RomStatusStrings.partBase,
        TitlePart.update => _updateLabel(name),
        TitlePart.dlc => numberDlc
            ? RomStatusStrings.partDlcNumbered(++dlc)
            : RomStatusStrings.partDlc,
      },
  ];
}

String _updateLabel(String fileName) => switch (switchVersionName(fileName)) {
      final v? => RomStatusStrings.partUpdateVersion(v),
      null => RomStatusStrings.partUpdate,
    };

/// The version of the update [fileName], as the game shows it when the name
/// has that, else the number of the release. Null when the name has neither.
String? switchVersionName(String fileName) {
  final semver = _semverPattern.firstMatch(fileName)?.group(1);
  if (semver != null) return semver;
  final v = switchVersion(fileName) ?? 0;
  return v == 0 ? null : 'v${v ~/ 65536}';
}
