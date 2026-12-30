import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../../models/scraped_game.dart';
import 'frontend.dart';
import 'gamelist_parser.dart';
import 'host_folders.dart';
import 'media_files.dart';
import 'rom_index.dart';

/// ES-DE. Details are in `gamelists/<system>/gamelist.xml`; pictures are in
/// `downloaded_media/<system>/<type>/`, named and foldered like the ROMs and
/// never mentioned in the lists.
// ponytail: a system is matched by its folder name, so one that a custom
// es_systems.xml moved to another name is missed; read that file if it comes up.
class EsDe extends Frontend {
  const EsDe();

  static const _pictures = {
    'covers': 'boxart',
    'screenshots': 'screenshot',
    'titlescreens': 'title',
    'marquees': 'marquee',
    'fanart': 'fanart',
    'miximages': 'miximage',
    'physicalmedia': 'media',
    '3dboxes': 'box3d',
  };

  @override
  String get id => 'es-de';

  @override
  String get name => 'ES-DE';

  @override
  List<String> usualFolders(HostFolders host, String romRoot) => [
        for (final base in [?host.home, ...host.drives]) ...[
          p.join(base, 'ES-DE'),
          p.join(base, 'ES-DE', 'ES-DE'), // the portable version
        ],
      ];

  @override
  bool isAt(String folder) =>
      File(p.join(folder, 'settings', 'es_settings.xml')).existsSync();

  @override
  List<ScrapedGame> read(
      String folder, RomIndex roms, void Function(String) report) {
    final details = <String, ScrapedGame>{};
    for (final list in foldersIn(p.join(folder, 'gamelists'))) {
      final file = File(p.join(list, 'gamelist.xml'));
      final systemFolder = roms.systemFolder(p.basename(list));
      if (systemFolder == null || !file.existsSync()) continue;
      try {
        for (final g in parseGamelist(file, romFolder: systemFolder)) {
          final rom = roms.at(g.romPath);
          if (rom != null) details[rom.path] = g.copyWith(romPath: rom.path);
        }
      } catch (e) {
        report('${file.path}: $e');
      }
    }

    final images = <String, Map<String, String>>{};
    for (final system in foldersIn(_mediaFolder(folder, report))) {
      final systemRoms = roms.inSystem(p.basename(system));
      if (systemRoms.isEmpty) continue;
      for (final MapEntry(key: type, value: ours) in _pictures.entries) {
        final pictures = picturesIn(p.join(system, type), recursive: true);
        if (pictures.isEmpty) continue;
        for (final rom in systemRoms) {
          final path =
              _mediaNames(rom).map((n) => pictures[mediaKey(n)]).nonNulls.firstOrNull;
          if (path != null) (images[rom.path] ??= {})[ours] = path;
        }
      }
    }

    return [
      for (final path in {...details.keys, ...images.keys})
        (details[path] ?? ScrapedGame.untitled(path))
            .copyWith(images: images[path]),
    ];
  }

  /// The media names [rom] can have: its own, or that of a folder ES-DE shows
  /// as one game ("Game.m3u/Game.m3u"), whose name keeps its extension.
  Iterable<String> _mediaNames(RomFile rom) sync* {
    final inSubfolder = rom.subfolder.isEmpty ? '' : '${rom.subfolder}/';
    for (final name in rom.names) {
      yield '$inSubfolder$name';
    }
    for (var f = rom.subfolder; f.isNotEmpty; f = p.posix.dirname(f)) {
      if (f == '.') break;
      yield f;
    }
  }

  String _mediaFolder(String folder, void Function(String) report) {
    final settings = File(p.join(folder, 'settings', 'es_settings.xml'));
    try {
      // Settings sit side by side without one root element.
      final set = XmlDocumentFragment.parse(settings.readAsStringSync())
          .findAllElements('string')
          .where((e) => e.getAttribute('name') == 'MediaDirectory')
          .firstOrNull
          ?.getAttribute('value');
      if (set != null && set.trim().isNotEmpty) {
        // %ESPATH% is the program's folder: the portable version keeps its data
        // folder right inside it.
        return resolvePath(
            folder, set.trim().replaceAll('%ESPATH%', p.dirname(folder)));
      }
    } catch (e) {
      report('${settings.path}: $e');
    }
    return p.join(folder, 'downloaded_media');
  }
}
