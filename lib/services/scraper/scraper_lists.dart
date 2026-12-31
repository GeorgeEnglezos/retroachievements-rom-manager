import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../models/scraped_game.dart';
import 'dat_parser.dart';
import 'frontend.dart';
import 'gamelist_parser.dart';
import 'host_folders.dart';
import 'rom_index.dart';

/// What scraping tools leave behind: a `gamelist.xml` (Skraper, Skyscraper,
/// ARRM, and the scrapers in Batocera, Recalbox, RetroBat and RetroPie) or a
/// Logiqx `.dat` (Skraper), one per system and usually beside the ROMs.
class ScraperLists extends Frontend {
  const ScraperLists();

  @override
  String get id => 'gamelist';

  @override
  String get name => 'Skraper, Skyscraper, ARRM or Batocera';

  @override
  List<String> usualFolders(HostFolders host, String romRoot) => [
        romRoot,
        if (host.home case final home?)
          p.join(home, '.emulationstation', 'gamelists'),
        '/opt/retropie/configs/all/emulationstation/gamelists',
      ];

  @override
  bool isAt(String folder) => Directory(folder).existsSync();

  @override
  List<ScrapedGame> read(
      String folder, RomIndex roms, void Function(String) report) {
    final games = <ScrapedGame>[];
    for (final source in findScrapeSources(Directory(folder))) {
      try {
        final isDat = p.extension(source.path).toLowerCase() == '.dat';
        games.addAll([
          for (final g in isDat
              ? parseDat(source)
              : parseGamelist(source, romFolder: _romFolder(source, roms)))
            if (roms.at(g.romPath) case final rom?) g.copyWith(romPath: rom.path),
        ]);
      } catch (e) {
        report('${source.path}: $e');
      }
    }
    return games;
  }
}

/// The ROM folder a list kept away from the ROMs is about, by the name of the
/// folder it is in. Null when the list is beside its ROMs.
String? _romFolder(File list, RomIndex roms) =>
    p.isWithin(roms.root, list.path)
        ? null
        : roms.systemFolder(p.basename(list.parent.path));

/// Every `gamelist.xml` and Logiqx `.dat` under [root], the newest first, as
/// the first to describe a game wins and old copies tend to stay around.
/// Folders that can't be read are skipped.
List<File> findScrapeSources(Directory root) {
  final out = <File>[];
  final stack = [root.path];
  while (stack.isNotEmpty) {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(stack.removeLast()).listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }
    for (final e in entries) {
      if (e is Directory) {
        stack.add(e.path);
      } else if (e is File && _isScrapeSource(e)) {
        out.add(e);
      }
    }
  }
  final changed = {for (final f in out) f: f.lastModifiedSync()};
  return out..sort((a, b) => changed[b]!.compareTo(changed[a]!));
}

/// ARRM's own copy of the list beside it, with the tags frontends drop from
/// theirs when a game is played.
const _arrmCopy = 'gamelist_arrm.xml';

bool _isScrapeSource(File file) {
  final name = p.basename(file.path).toLowerCase();
  return name == 'gamelist.xml' ||
      name == _arrmCopy ||
      (p.extension(name) == '.dat' && _isDatafile(file));
}

// Plenty of games ship their own .dat files, some of them huge: a look at the
// start tells them apart from a Logiqx list.
bool _isDatafile(File file) {
  RandomAccessFile? f;
  try {
    f = file.openSync();
    return latin1.decode(f.readSync(2048)).contains('<datafile');
  } on FileSystemException {
    return false;
  } finally {
    f?.closeSync();
  }
}
