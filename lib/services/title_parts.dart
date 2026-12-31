import 'package:path/path.dart' as p;

import '../strings.dart';
import 'n3ds_files.dart';
import 'rom_name.dart';
import 'switch_grouping.dart';

export 'switch_grouping.dart' show TitlePart;

/// A Switch or 3DS game comes as several files: the game, its updates and its
/// DLC. A Switch file says which it is in its name, a 3DS file in its header.
/// These answer for either; the paths of one call are always one game's.

/// Whether the file at [path] is a part of such a game.
bool isTitlePart(String path) =>
    isSwitchFile(p.basename(path)) || n3dsFile(path) != null;

TitlePart titlePart(String path) =>
    n3dsFile(path)?.part ?? switchPart(p.basename(path));

/// The one to start first, then the other copies of the game, the updates from
/// old to new, and the DLC.
int compareTitleParts(String a, String b) {
  final x = n3dsFile(a), y = n3dsFile(b);
  if (x == null || y == null) {
    return compareSwitchParts(p.basename(a), p.basename(b));
  }
  // One that starts as it is comes before one that has to be installed.
  int startable(N3dsFile f, String path) =>
      f.content.index * 2 + (isN3dsPackage(path) ? 1 : 0);
  for (final order in [
    x.part.index.compareTo(y.part.index),
    if (x.part == TitlePart.base) startable(x, a).compareTo(startable(y, b)),
    x.version.compareTo(y.version),
  ]) {
    if (order != 0) return order;
  }
  return a.toLowerCase().compareTo(b.toLowerCase());
}

/// The game's name, from its files' names.
String titleName(List<String> paths) => n3dsFile(paths.first) == null
    ? switchTitleName([for (final path in paths) p.basename(path)])
    : lookupTitle(p.basename(([...paths]..sort(compareTitleParts)).first));

// "Update v1.4", "2.1.0 Update".
final _version = RegExp(r'\bv?(\d+\.\d+(?:\.\d+)?)\b', caseSensitive: false);

/// What to call each of [paths], in the same order.
List<String> titlePartLabels(List<String> paths) {
  if (n3dsFile(paths.first) == null) {
    return switchPartLabels([for (final path in paths) p.basename(path)]);
  }
  int count(TitlePart part) => paths.where((f) => titlePart(f) == part).length;
  final games = count(TitlePart.base), dlcs = count(TitlePart.dlc);
  var dlc = 0;
  return [
    for (final path in paths)
      switch (titlePart(path)) {
        // Two copies of a game are most often two kinds of file.
        TitlePart.base => games > 1
            ? RomStatusStrings.partBaseKind(p.extension(path).toLowerCase())
            : RomStatusStrings.partBase,
        TitlePart.update => switch (_version.firstMatch(p.basename(path))) {
            final v? => RomStatusStrings.partUpdateVersion(v.group(1)!),
            null => RomStatusStrings.partUpdate,
          },
        TitlePart.dlc => dlcs > 1
            ? RomStatusStrings.partDlcNumbered(++dlc)
            : RomStatusStrings.partDlc,
      },
  ];
}
