import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';
import '../../models/scraped_game.dart';
import 'media_files.dart';

/// EmulationStation `<tag>` -> our image type, the preferred tag first where
/// two share one. Heuristic: ES `<thumbnail>` is conventionally box art,
/// `<image>` the in-game screenshot; ARRM and Batocera can put anything there,
/// so the tags that say what they hold go first.
const Map<String, String> _imageTags = {
  'boxart': 'boxart',
  'thumbnail': 'boxart',
  'screenshot': 'screenshot',
  'image': 'screenshot',
  'marquee': 'marquee',
  'titleshot': 'title',
  'fanart': 'fanart',
  'video': 'video',
  'wheel': 'marquee',
  'mix': 'miximage',
  'cartridge': 'media',
};

/// Parses one gamelist.xml into [ScrapedGame]s. Relative `<path>`/`<image>`/etc.
/// resolve against [romFolder] (the gamelist's own folder when not given) into
/// absolute native paths. An image is also looked for beside the gamelist, and
/// dropped when its file is in neither place.
/// Throws on malformed XML.
List<ScrapedGame> parseGamelist(File xmlFile, {String? romFolder}) {
  final base = romFolder ?? xmlFile.parent.path;
  // A fragment, since ES-DE can write <alternativeEmulator> beside <gameList>.
  final doc = XmlDocumentFragment.parse(xmlFile.readAsStringSync());
  final games = <ScrapedGame>[];
  for (final g in doc.findAllElements('game')) {
    final rel = xmlText(g, 'path');
    if (rel == null) continue;
    final romPath = resolvePath(base, rel);

    final images = <String, String>{};
    for (final e in _imageTags.entries) {
      final v = xmlText(g, e.key);
      if (v == null || images.containsKey(e.value)) continue;
      final path = {base, xmlFile.parent.path}
          .map((folder) => resolvePath(folder, v))
          .where((path) => File(path).existsSync())
          .firstOrNull;
      if (path != null) images[e.value] = path;
    }

    games.add(ScrapedGame(
      romPath: romPath,
      title: xmlText(g, 'name') ?? p.basenameWithoutExtension(romPath),
      desc: xmlText(g, 'desc'),
      developer: xmlText(g, 'developer'),
      publisher: xmlText(g, 'publisher'),
      genre: xmlText(g, 'genre'),
      releaseDate: _normDate(xmlText(g, 'releasedate')),
      players: xmlText(g, 'players'),
      rating: xmlText(g, 'rating'),
      images: images,
    ));
  }
  return games;
}

/// A trimmed `<tag>` child of [g], or null when missing or blank. Shared with
/// [parseDat], which reads the same Logiqx-shaped elements.
String? xmlText(XmlElement g, String tag) {
  final t = g.getElement(tag)?.innerText.trim();
  return (t == null || t.isEmpty) ? null : t;
}

// ES releasedate is %Y%m%dT%H%M%S. -> 'YYYY-MM-DD', or 'YYYY' when M/D are 00.
String? _normDate(String? raw) {
  if (raw == null || raw.length < 4) return null;
  final year = raw.substring(0, 4);
  if (int.tryParse(year) == null) return raw;
  if (raw.length >= 8) {
    final m = raw.substring(4, 6), d = raw.substring(6, 8);
    if (m != '00' && d != '00') return '$year-$m-$d';
  }
  return year;
}
