import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../../models/scraped_game.dart';
import 'frontend.dart';
import 'gamelist_parser.dart';
import 'host_folders.dart';
import 'media_files.dart';
import 'rom_index.dart';

/// LaunchBox: games per platform in `Data/Platforms/<platform>.xml`, pictures
/// in `Images/<platform>/<type>/`, some in a folder per region, named after the
/// game's title with a number ("Racer-01.png").
///
/// LaunchBox doesn't document its picture names. These rules come from
/// Pegasus's LaunchBox importer and LaunchBox's forum.
class LaunchBox extends Frontend {
  const LaunchBox();

  /// Folder -> our type, the preferred folder first where two share one.
  static const _pictures = {
    'Box - Front': 'boxart',
    'Box - Front - Reconstructed': 'boxart',
    'Fanart - Box - Front': 'boxart',
    'Screenshot - Gameplay': 'screenshot',
    'Screenshot - Game Title': 'title',
    'Clear Logo': 'marquee',
    'Fanart - Background': 'fanart',
    'Cart - Front': 'media',
    'Disc': 'media',
    'Box - 3D': 'box3d',
  };

  @override
  String get id => 'launchbox';

  @override
  String get name => 'LaunchBox';

  @override
  List<String> usualFolders(HostFolders host, String romRoot) => [
        for (final base in [?host.home, ...host.drives])
          p.join(base, 'LaunchBox'),
      ];

  @override
  bool isAt(String folder) =>
      Directory(p.join(folder, 'Data', 'Platforms')).existsSync();

  @override
  List<ScrapedGame> read(
      String folder, RomIndex roms, void Function(String) report) {
    final imageFolders = _imageFolders(folder, report);
    final games = <String, ScrapedGame>{};
    for (final file in filesUnder(p.join(folder, 'Data', 'Platforms'))) {
      if (p.extension(file).toLowerCase() != '.xml') continue;
      final platform = p.basenameWithoutExtension(file);
      try {
        final root = XmlDocument.parse(File(file).readAsStringSync()).rootElement;
        final extraFiles = <String, List<String>>{};
        for (final e in root.findElements('AdditionalApplication')) {
          final path = xmlText(e, 'ApplicationPath');
          final game = xmlText(e, 'GameID');
          if (path != null && game != null) (extraFiles[game] ??= []).add(path);
        }

        final pictures = <String, _Pictures>{};
        for (final e in root.findElements('Game')) {
          final id = xmlText(e, 'ID');
          final files = [?xmlText(e, 'ApplicationPath'), ...?extraFiles[id]];
          final found = {
            for (final f in files) ?roms.at(resolvePath(folder, f)),
          };
          if (found.isEmpty) continue;
          final title = xmlText(e, 'Title') ?? found.first.stem;
          final date = xmlText(e, 'ReleaseDate');
          for (final rom in found) {
            games[rom.path] = ScrapedGame(
              romPath: rom.path,
              title: title,
              desc: xmlText(e, 'Notes'),
              developer: xmlText(e, 'Developer'),
              publisher: xmlText(e, 'Publisher'),
              genre: xmlText(e, 'Genre'),
              releaseDate: date == null || date.length < 10
                  ? date
                  : date.substring(0, 10), // drop the time
              players: xmlText(e, 'MaxPlayers'),
              rating: ratingOutOf(5, xmlText(e, 'CommunityStarRating')),
              images: _imagesFor(
                (type) => pictures[type] ??= _Pictures(
                  imageFolders['$platform|$type'.toLowerCase()] ??
                      p.join(folder, 'Images', platform, type),
                ),
                [title, ...rom.names],
                id,
              ),
            );
          }
        }
      } catch (e) {
        report('$file: $e');
      }
    }
    return games.values.toList();
  }

  static Map<String, String> _imagesFor(
      _Pictures Function(String type) folder, List<String> names, String? id) {
    final images = <String, String>{};
    for (final MapEntry(key: type, value: ours) in _pictures.entries) {
      if (images.containsKey(ours)) continue;
      final path = folder(type).of(names, id);
      if (path != null) images[ours] = path;
    }
    return images;
  }

  /// The picture folders the user moved, by lowercase "platform|type".
  static Map<String, String> _imageFolders(
      String folder, void Function(String) report) {
    final file = File(p.join(folder, 'Data', 'Platforms.xml'));
    if (!file.existsSync()) return const {};
    try {
      return {
        for (final e in XmlDocument.parse(file.readAsStringSync())
            .findAllElements('PlatformFolder'))
          if ((
                xmlText(e, 'Platform'),
                xmlText(e, 'MediaType'),
                xmlText(e, 'FolderPath')
              )
              case (final platform?, final type?, final path?))
            '$platform|$type'.toLowerCase(): resolvePath(folder, path),
      };
    } catch (e) {
      report('${file.path}: $e');
      return const {};
    }
  }
}

/// The pictures of one type, by the game name in their file name.
class _Pictures {
  static final _gameId = RegExp(
      r'[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}',
      caseSensitive: false);

  final Map<String, String> _byName = {};

  _Pictures(String folder) {
    final files = [
      for (final f in filesUnder(folder, recursive: true))
        if (imageExtensions.contains(p.extension(f).toLowerCase())) f,
    ]
      // Outside a region folder first, then the lowest number.
      ..sort((a, b) {
        final depth = p.split(a).length.compareTo(p.split(b).length);
        return depth != 0 ? depth : a.compareTo(b);
      });
    for (final f in files) {
      final name = p.basenameWithoutExtension(f);
      final id = _gameId.firstMatch(name)?[0];
      if (id != null) _byName.putIfAbsent(_key(id), () => f);
      _byName.putIfAbsent(_key(name), () => f);
      _byName.putIfAbsent(
          _key(name.replaceFirst(RegExp(r'-\d{2,}$'), '')), () => f);
    }
  }

  /// The picture of the game with this [id] or one of these [names]. LaunchBox
  /// adds the id to the name when two games share a title, so it goes first.
  String? of(List<String> names, String? id) =>
      [?id, ...names].map((n) => _byName[_key(n)]).nonNulls.firstOrNull;

  // Characters a file name can't hold become "_". Runs count as one, since
  // sources disagree on whether LaunchBox writes one or several.
  static String _key(String name) => name
      .replaceAll(RegExp(r'''[<>:"/\\|?*'_]+'''), '_')
      .toLowerCase();
}
