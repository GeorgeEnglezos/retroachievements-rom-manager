import 'package:path/path.dart' as p;

import '../console_map.dart';
import 'rom_path_key.dart';

/// One ROM of the library, split the way frontends name things: the system
/// folder it is in, its folders below that, and its file name.
class RomFile {
  final String path;

  /// The folder right under the library root, as spelled on disk.
  final String system;

  /// Folders between [system] and the file, `/`-separated; '' when none.
  final String subfolder;

  /// The file name without its last extension.
  final String stem;

  const RomFile(this.path, this.system, this.subfolder, this.stem);

  static final _disc = RegExp(r'\s*\((disc|disk|cd) [^)]*\)', caseSensitive: false);

  /// The names a frontend may have filed this game under: its own, then the
  /// one its discs share, since most frontends keep one entry per game.
  List<String> get names {
    final shared = stem.replaceAll(_disc, '');
    return [stem, if (shared != stem && shared.isNotEmpty) shared];
  }
}

/// The library's ROMs, findable by every handle a frontend can give: a full
/// path, a system folder or a console.
class RomIndex {
  final String root;
  final Map<String, RomFile> _byPath = {};
  final Map<String, List<RomFile>> _bySystem = {};
  final Map<String, int> _consoles;

  /// [consoles] holds the user's own folder -> console choices, by lowercase
  /// folder name; other folders are recognised by name.
  RomIndex(this.root, Iterable<String> romPaths,
      {this._consoles = const {}}) {
    for (final path in romPaths) {
      if (!p.isWithin(root, path)) continue;
      final parts = p.split(p.relative(path, from: root));
      if (parts.length < 2) continue; // loose in the root: no system
      final rom = RomFile(
        path,
        parts.first,
        parts.sublist(1, parts.length - 1).join('/'),
        p.basenameWithoutExtension(path),
      );
      _byPath[romPathKey(path)] = rom;
      (_bySystem[parts.first.toLowerCase()] ??= []).add(rom);
    }
  }

  Iterable<RomFile> get all => _byPath.values;

  RomFile? at(String path) => _byPath[romPathKey(path)];

  /// ROMs under the system folder [name], whatever its case.
  List<RomFile> inSystem(String name) =>
      _bySystem[name.toLowerCase()] ?? const [];

  /// The absolute path of the system folder [name], or null when the library
  /// has no ROMs in one.
  String? systemFolder(String name) {
    final roms = inSystem(name);
    return roms.isEmpty ? null : p.join(root, roms.first.system);
  }

  int? consoleOf(RomFile rom) =>
      _consoles[rom.system.toLowerCase()] ?? ConsoleMap.idForFolder(rom.system);
}
