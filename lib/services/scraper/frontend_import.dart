import 'dart:isolate';

import '../../models/scraped_game.dart';
import '../log_service.dart';
import '../scan_settings.dart';
import 'frontend.dart';
import 'host_folders.dart';
import 'rom_index.dart';
import 'scraped_store.dart';

/// What one app offers for the library: its games, already read and matched,
/// so importing is only a matter of storing them.
class FrontendImport {
  final String frontendId;
  final String name;
  final List<String> folders;
  final List<ScrapedGame> games;

  /// The library's system folders that [games] are in.
  final Set<String> systems;

  const FrontendImport({
    required this.frontendId,
    required this.name,
    required this.folders,
    required this.games,
    required this.systems,
  });
}

/// The apps with artwork or details for the ROMs in [romPaths], in
/// [frontends] order. Searches the usual places, or only [folder] when given.
Future<List<FrontendImport>> findFrontendImports(
    List<String> romRoots, Set<String> romPaths, {String? folder}) async {
  final host = folder == null ? await HostFolders.read() : const HostFolders();
  final consoles = {
    for (final e in (await ScanSettings.folderConsoleOverrides()).entries)
      e.key.toLowerCase(): e.value,
  };
  final (imports, problems) = await Isolate.run(() {
    final problems = <String>[];
    final imports = [
      for (final root in romRoots)
        ...readFrontends(
          RomIndex(root, romPaths, consoles: consoles),
          (f) => folder == null ? f.usualFolders(host, root) : [folder],
          problems.add,
        ),
    ];
    return (_perApp(imports), problems);
  });
  for (final problem in problems) {
    LogService.error('FrontendImport', problem);
  }
  return imports;
}

/// One entry per app, where several library folders each gave one.
List<FrontendImport> _perApp(List<FrontendImport> imports) => [
      for (final f in frontends)
        if (imports.where((i) => i.frontendId == f.id).toList()
            case final same && [_, ...])
          FrontendImport(
            frontendId: f.id,
            name: _nameOf(f, [for (final i in same) ...i.games]),
            folders: {for (final i in same) ...i.folders}.toList(),
            games: [for (final i in same) ...i.games],
            systems: {for (final i in same) ...i.systems},
          ),
    ];

/// What to call [games] from [f]: the tools that wrote them, where they say.
String _nameOf(Frontend f, Iterable<ScrapedGame> games) {
  final tools = {for (final g in games) g.tool};
  final named = tools.nonNulls.toList()..sort();
  if (named.isEmpty) return f.name;
  return '${named.join(', ')}${tools.contains(null) ? ' and others' : ''}';
}

/// The synchronous part of [findFrontendImports]. Apps with nothing for the
/// library are left out.
List<FrontendImport> readFrontends(
  RomIndex roms,
  List<String> Function(Frontend) foldersFor,
  void Function(String problem) report,
) {
  final out = <FrontendImport>[];
  for (final frontend in frontends) {
    final folders = <String>[];
    final games = <String, ScrapedGame>{};
    for (final folder in foldersFor(frontend).toSet()) {
      if (!frontend.isAt(folder)) continue;
      final List<ScrapedGame> read;
      try {
        read = frontend.read(folder, roms, report);
      } catch (e) {
        report('${frontend.name} in $folder: $e');
        continue;
      }
      if (read.isEmpty) continue;
      folders.add(folder);
      for (final g in read) {
        games.update(g.romPath, (first) => first.filledFrom(g),
            ifAbsent: () => g);
      }
    }
    if (games.isEmpty) continue;
    out.add(FrontendImport(
      frontendId: frontend.id,
      name: _nameOf(frontend, games.values),
      folders: folders,
      games: games.values.toList(),
      systems: {for (final path in games.keys) ?roms.at(path)?.system},
    ));
  }
  return out;
}

/// How many games [imports] cover between them.
int gamesIn(Iterable<FrontendImport> imports) => {
      for (final i in imports)
        for (final g in i.games) g.romPath,
    }.length;

/// Stores what [imports] hold.
Future<void> storeImports(Iterable<FrontendImport> imports) =>
    ScrapedStore.instance
        .putAll({for (final i in imports) i.frontendId: i.games});
