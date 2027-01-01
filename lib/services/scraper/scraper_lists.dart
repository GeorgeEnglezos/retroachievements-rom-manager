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
  String get name => 'gamelist.xml files';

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
    final sources = findScrapeSources(Directory(folder));
    final withArrm = {
      for (final s in sources)
        if (_isArrmCopy(s)) s.parent.path,
    };
    for (final source in sources) {
      try {
        final isDat = p.extension(source.path).toLowerCase() == '.dat';
        final tool = withArrm.contains(source.parent.path) && !isDat
            ? 'ARRM'
            : _signature(source);
        games.addAll([
          for (final g in isDat
              ? parseDat(source)
              : parseGamelist(source, romFolder: _romFolder(source, roms)))
            if (roms.at(g.romPath) case final rom?) 
              g.copyWith(romPath: rom.path, tool: tool),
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

bool _isArrmCopy(File file) =>
    p.basename(file.path).toLowerCase() == _arrmCopy;

/// The tool a list says it was written by, or null. Skraper signs both of its
/// kinds; the author of another `.dat` is a person, not a tool.
String? _signature(File list) {
  final start = _startOf(list);
  return RegExp(r'<software>\s*([^<]{1,40}?)\s*</software>')
          .firstMatch(start)
          ?.group(1) ??
      RegExp(r'<author>\s*(Skraper)\s*</author>').firstMatch(start)?.group(1);
}

bool _isScrapeSource(File file) {
  final name = p.basename(file.path).toLowerCase();
  return name == 'gamelist.xml' ||
      _isArrmCopy(file) ||
      (p.extension(name) == '.dat' && _isDatafile(file));
}

// Plenty of games ship their own .dat files, some of them huge: a look at the
// start tells them apart from a Logiqx list.
bool _isDatafile(File file) => _startOf(file).contains('<datafile');

/// The first 2 KB of [file], empty when it can't be read.
String _startOf(File file) {
  RandomAccessFile? f;
  try {
    f = file.openSync();
    return utf8.decode(f.readSync(2048), allowMalformed: true);
  } on FileSystemException {
    return '';
  } finally {
    f?.closeSync();
  }
}
