import 'package:path/path.dart' as p;

import 'cull_store.dart';
import 'home_layout.dart';
import 'ignored_candidates.dart';
import 'library.dart';
import 'library_folders.dart';
import 'member_key.dart';
import 'playlist_store.dart';
import 'scan_settings.dart';
import 'scraper/scraped_store.dart';
import 'launch_history.dart';

/// How many of the systems known in [from] are also in [to]; null when none are
/// known, so there is nothing to compare.
Future<int?> systemsAlsoIn(String from, String to, {Library? library}) async {
  final lib = library ?? Library.instance;
  await lib.init();
  final systems = lib.systemsIn(from);
  if (systems.isEmpty) return null;
  final there = await lib.folderNames(to);
  return systems
      .where((s) => there.contains(p.basename(s).toLowerCase()))
      .length;
}

/// The library folder [from] is now at [to] (a drive got another letter, or
/// the folder was moved). Everything kept by file path goes along.
Future<void> moveLibraryFolder(String from, String to,
    {Library? library, ScrapedStore? scraped}) async {
  String moved(String path) =>
      p.isWithin(from, path) ? p.join(to, p.relative(path, from: from)) : path;
  // An unmatched game's key is its path.
  final prefix = memberKeyFor(gameId: null, filePath: '');
  String renamed(String key) => key.startsWith(prefix)
      ? prefix + moved(key.substring(prefix.length))
      : key;

  final lib = library ?? Library.instance;
  await lib.moveFolder(from, moved);
  await PlaylistStore().renameMembers(renamed);
  await CullStore().renameAll(renamed);
  await IgnoredCandidates.instance.renameAll(renamed);
  await HomeLayoutStore.instance.renameAll(renamed);
  await LaunchHistory.instance.renameAll(renamed);
  await ScanSettings.setExcludedFiles(
      (await ScanSettings.excludedFiles()).map(moved).toList());
  await (scraped ?? ScrapedStore.instance).moveAll(moved);
  await saveLibraryFolders([
    for (final f in await savedLibraryFolders()) f == from ? to : f,
  ]);
  await lib.refreshMissingSystems();
}
