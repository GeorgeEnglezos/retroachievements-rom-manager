import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../models/scraped_game.dart';
import 'frontend.dart';
import 'host_folders.dart';
import 'media_files.dart';
import 'rom_index.dart';

/// Pegasus: a `metadata.pegasus.txt` beside the ROMs, with pictures either
/// named in it or found in `media/<game>/<type>.png`.
class Pegasus extends Frontend {
  const Pegasus();

  /// Picture names, by how a file or an `assets.` key starts. In order: the
  /// first that fits decides.
  static const _pictures = {
    'boxfront': 'boxart',
    'box_front': 'boxart',
    'boxart2d': 'boxart',
    'screenshot': 'screenshot',
    'titlescreen': 'title',
    'logo': 'marquee',
    'wheel': 'marquee',
    'marquee': 'marquee',
    'background': 'fanart',
    'cartridge': 'media',
    'disc': 'media',
  };

  @override
  String get id => 'pegasus';

  @override
  String get name => 'Pegasus';

  @override
  List<String> usualFolders(HostFolders host, String romRoot) => [
        romRoot,
        if (host.local case final local?) p.join(local, 'pegasus-frontend'),
        if (host.home case final home?) ...[
          p.join(home, '.config', 'pegasus-frontend'),
          p.join(home, '.var', 'app', 'org.pegasus_frontend.Pegasus', 'config',
              'pegasus-frontend'),
          p.join(home, 'Library', 'Preferences', 'pegasus-frontend'),
        ],
        for (final drive in host.drives) p.join(drive, 'pegasus-frontend'),
      ];

  @override
  bool isAt(String folder) => _gameFolders(folder).any((f) => _lists(f).isNotEmpty);

  @override
  List<ScrapedGame> read(
      String folder, RomIndex roms, void Function(String) report) {
    final games = <String, ScrapedGame>{};
    for (final gameFolder in _gameFolders(folder)) {
      final media = <String, String>{
        for (final name in const ['.media', 'media'])
          for (final f in foldersIn(p.join(gameFolder, name)))
            mediaKey(p.basename(f)): f,
      };
      for (final list in _lists(gameFolder)) {
        try {
          for (final entry in parsePegasusGames(File(list).readAsStringSync())) {
            for (final file in entry.files) {
              final rom = roms.at(resolvePath(gameFolder, file));
              if (rom == null) continue;
              games[rom.path] = ScrapedGame(
                romPath: rom.path,
                title: entry.title,
                desc: entry.first('description') ?? entry.first('summary'),
                developer: entry.first('developer'),
                publisher: entry.first('publisher'),
                genre: entry.first('genre'),
                releaseDate: entry.first('release'),
                players: entry.first('players'),
                rating: ratingOutOf(100, entry.first('rating')),
                images: {
                  ..._mediaPictures(media, [...rom.names, entry.title]),
                  ..._namedPictures(entry, gameFolder),
                },
              );
            }
          }
        } catch (e) {
          report('$list: $e');
        }
      }
    }
    return games.values.toList();
  }

  /// The folders that may hold a list: [folder] itself, the ones right under it
  /// (one per system) and those Pegasus was told about.
  List<String> _gameFolders(String folder) {
    var listed = const <String>[];
    try {
      listed = const LineSplitter()
          .convert(File(p.join(folder, 'game_dirs.txt')).readAsStringSync())
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
    } on FileSystemException {
      // Not Pegasus's own settings folder.
    }
    return {folder, ...foldersIn(folder), ...listed}.toList();
  }

  static List<String> _lists(String folder) => [
        for (final f in filesUnder(folder))
          if (RegExp(r'(^|\.)metadata(\.pegasus)?\.txt$', caseSensitive: false)
              .hasMatch(p.basename(f)))
            f,
      ];

  static String? _type(String name) => _pictures.entries
      .where((e) => name.toLowerCase().startsWith(e.key))
      .firstOrNull
      ?.value;

  static Map<String, String> _mediaPictures(
      Map<String, String> media, List<String> names) {
    final folder = names.map((n) => media[mediaKey(n)]).nonNulls.firstOrNull;
    if (folder == null) return const {};
    final pictures = picturesIn(folder);
    final images = <String, String>{};
    for (final name in pictures.keys.toList()..sort()) {
      final type = _type(name);
      if (type != null) images.putIfAbsent(type, () => pictures[name]!);
    }
    return images;
  }

  static Map<String, String> _namedPictures(PegasusGame game, String folder) {
    final images = <String, String>{};
    for (final MapEntry(:key, :value) in game.fields.entries) {
      final match = RegExp(r'^assets?\.(.+)$').firstMatch(key);
      final type = match == null ? null : _type(match[1]!);
      if (type == null || value.first.contains('://')) continue;
      final path = resolvePath(folder, value.first);
      if (File(path).existsSync()) images.putIfAbsent(type, () => path);
    }
    return images;
  }
}

/// One `game:` entry of a Pegasus list: every other key, lowercased, with its
/// lines.
class PegasusGame {
  final String title;
  final Map<String, List<String>> fields = {};

  PegasusGame(this.title);

  List<String> get files => [...?fields['file'], ...?fields['files']];

  /// The text of [key] or its plural. Lines join into one, and a lone dot
  /// starts a new paragraph.
  String? first(String key) {
    final lines = fields[key] ?? fields['${key}s'];
    if (lines == null) return null;
    final text = lines
        .map((l) => l == '.' ? '\n\n' : l.replaceAll(r'\n', '\n'))
        .join(' ')
        .replaceAll(RegExp(r' *\n *'), '\n')
        .trim();
    return text.isEmpty ? null : text;
  }
}

/// The games in the text of a Pegasus list. Anything before the first `game:`
/// describes a collection and is skipped.
List<PegasusGame> parsePegasusGames(String text) {
  final games = <PegasusGame>[];
  List<String>? open; // the entry an indented line continues
  for (final line in const LineSplitter().convert(text)) {
    if (line.trim().isEmpty || line.startsWith('#')) continue;
    if (line.startsWith(RegExp(r'\s'))) {
      open?.add(line.trim());
      continue;
    }
    open = null;
    final colon = line.indexOf(':');
    if (colon < 1) continue;
    final key = line.substring(0, colon).trim().toLowerCase();
    final value = line.substring(colon + 1).trim();
    if (key == 'game') {
      games.add(PegasusGame(value));
    } else if (key == 'collection') {
      // Its keys must not land on the game above.
      games.add(PegasusGame(''));
    } else if (games.isNotEmpty) {
      open = games.last.fields[key] ??= [];
      if (value.isNotEmpty) open.add(value);
    }
  }
  return games.where((g) => g.title.isNotEmpty).toList();
}
