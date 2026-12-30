import '../../models/scraped_game.dart';
import 'es_de.dart';
import 'host_folders.dart';
import 'launchbox.dart';
import 'pegasus.dart';
import 'retroarch.dart';
import 'rom_index.dart';
import 'scraper_lists.dart';

/// Another app, or a family of tools sharing one file layout, whose artwork and
/// game details RARM can read. Each one knows only its own folders and files;
/// finding, matching to the library and storing are shared (see
/// frontend_import.dart and [ScrapedStore]).
///
/// To support a new app, implement this and add it to [frontends].
///
/// Everything here runs on a background isolate, so implementations are const,
/// synchronous and must not log; problems go through `report`.
abstract class Frontend {
  const Frontend();

  /// Saved with every imported game. Never change one that has shipped.
  String get id;

  /// The name the user knows the app by.
  String get name;

  /// Where the app usually keeps its data on this computer, for a library at
  /// [romRoot]. Folders that don't exist are fine.
  List<String> usualFolders(HostFolders host, String romRoot);

  /// Whether [folder] is this app's data folder.
  bool isAt(String folder);

  /// What the app at [folder] knows about the ROMs in [roms]. A file that
  /// can't be read is passed to [report] and skipped.
  List<ScrapedGame> read(
      String folder, RomIndex roms, void Function(String problem) report);
}

/// Every supported app, the most trusted first: where two describe the same
/// game, the earlier one wins and the later one fills its gaps.
const List<Frontend> frontends = [
  ScraperLists(),
  EsDe(),
  LaunchBox(),
  Pegasus(),
  RetroArch(),
];
