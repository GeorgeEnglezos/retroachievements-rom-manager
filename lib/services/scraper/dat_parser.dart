import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';
import '../../models/scraped_game.dart';
import 'gamelist_parser.dart';
import 'media_files.dart';

/// Skraper's "DAT + media folder" recipe: a Logiqx/clrmamepro `.dat` of text
/// metadata plus a sibling `media/<type>/<rom basename>.png` tree, matched to
/// ROMs by filename. The counterpart to [parseGamelist] for this recipe.

/// media subfolder name -> our image type. Unknown folders keep their own name.
// Covers the Skraper folder names seen in the wild; add more as they turn up.
const Map<String, String> _mediaFolderTypes = {
  'images': 'boxart',
  'box': 'boxart',
  'box2dfront': 'boxart',
  'boxart': 'boxart',
  'covers': 'boxart',
  'support': 'support',
  'screenshot': 'screenshot',
  'screenshots': 'screenshot',
  'ss': 'screenshot',
  'snap': 'screenshot',
  'wheel': 'marquee',
  'wheels': 'marquee',
  'marquee': 'marquee',
  'logo': 'marquee',
  'titles': 'title',
  'titleshot': 'title',
  'fanart': 'fanart',
  'video': 'video',
  'videos': 'video',
};

/// Parses a Logiqx DAT into [ScrapedGame]s. Text comes from each `<game>`; the
/// ROM path resolves against the DAT's own folder (ROMs sit beside it, so the
/// resolved path matches a scanned ROM directly); images are discovered by
/// convention in a sibling `media/<type>/` folder named after the ROM basename.
/// Returns `[]` if the file isn't a Logiqx datafile (so a stray `.dat` is safe).
List<ScrapedGame> parseDat(File datFile) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(datFile.readAsStringSync());
  } catch (_) {
    return const [];
  }
  final root = doc.rootElement;
  if (root.name.local != 'datafile') return const [];

  final base = datFile.parent.path;
  final media = [
    for (final folder in foldersIn(p.join(base, 'media')))
      (type: p.basename(folder).toLowerCase(), pictures: picturesIn(folder)),
  ];

  final games = <ScrapedGame>[];
  for (final g in root.findElements('game')) {
    final romName = g.getElement('rom')?.getAttribute('name');
    if (romName == null || romName.isEmpty) continue;
    final romPath = p.normalize(p.join(base, romName));
    final stem = p.basenameWithoutExtension(romName);

    final images = <String, String>{};
    for (final (:type, :pictures) in media) {
      final picture = pictures[mediaKey(stem)];
      if (picture == null) continue;
      final kind = _mediaFolderTypes[type] ?? type;
      // Skraper fills "images" with a collage or a screenshot as readily as
      // with a cover, so a real box folder wins.
      if (type == 'images') {
        images.putIfAbsent(kind, () => picture);
      } else {
        images[kind] = picture;
      }
    }

    games.add(ScrapedGame(
      romPath: romPath,
      title: g.getAttribute('name') ?? stem,
      desc: xmlText(g, 'description'),
      developer: xmlText(g, 'developer'),
      publisher: xmlText(g, 'manufacturer') ?? xmlText(g, 'publisher'),
      genre: xmlText(g, 'genre'),
      releaseDate: xmlText(g, 'year'),
      players: xmlText(g, 'players'),
      rating: xmlText(g, 'rating'),
      images: images,
    ));
  }
  return games;
}
