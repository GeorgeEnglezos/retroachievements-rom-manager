import 'package:path/path.dart' as p;

/// [path]'s extension, lowercased and without the dot (`'iso'`), or `''`.
String bareExtension(String path) =>
    p.extension(path).replaceFirst('.', '').toLowerCase();

final _brackets = RegExp(r'[(\[{][^()\[\]{}]*[)\]}]');

/// Reduces a ROM filename to a bare game title.
/// Drops the extension, strips `(...)`/`[...]`/`{...}` tags (region, revision, disc),
/// and collapses `_`/`.`/whitespace separators.
String cleanRomName(String fileName) {
  var name = p.basenameWithoutExtension(fileName);
  // (USA) [!] {v1}, the innermost first: brackets can hold brackets.
  for (var before = ''; before != name;) {
    before = name;
    name = name.replaceAll(_brackets, ' ');
  }
  name = name.replaceAll(RegExp(r'[()\[\]{}]'), ' '); // one left unpaired
  name = name.replaceAll(RegExp(r'[._]'), ' '); // separators
  return name.replaceAll(RegExp(r'\s+'), ' ').trim();
}

final _titleId = RegExp(r'^[0-9a-f]{16}\s+', caseSensitive: false);
final _setMark = RegExp(r'^(~[^~]*~\s*)+'); // ~Hack~
// Titles do end in USA or World, but not in these.
final _region = RegExp(r'[\s-]+(EUR|JPN|PAL|NTSC)$');
// "Update", also misspelled.
final _addOn = RegExp(r'\b(up\w?da\w?te|dlc)\b', caseSensitive: false);

/// Whether [fileName] says it is an update or extra content for a game.
bool isAddOn(String fileName) =>
    _addOn.hasMatch(p.basenameWithoutExtension(fileName).replaceAll('_', ' '));

final _subset = RegExp(r'\s*\[Subset\b.*$');

/// Whether [fileName] is tagged as a hack, so its title is the original's.
bool isTaggedHack(String fileName) => _hack.hasMatch(fileName);
final _hack = RegExp(r'[\[(]hack\b', caseSensitive: false);

/// The titles in a RetroAchievements [title], which can hold several and marks
/// of its own: "~Hack~ Racer Gold | Racer Silver [Subset - Bonus]".
List<String> raTitles(String title) => [
      for (final t in title.split('|'))
        if (t.trim().replaceFirst(_setMark, '').replaceFirst(_subset, '')
            case final name when name.isNotEmpty)
          name,
    ];
// No game is called these, so they can go from the end of any name.
final _dumpWord = RegExp(
    r'(^|[\s-]+)(decrypted|encrypted|enc|retail|legit|uncensored|multi ?\d+'
    r'|dlc|up\w?da\w?te( v?\d+( \d+)*)?)[\s-]*$',
    caseSensitive: false);
// These end real titles too, so they only go once a dump word went.
final _dumpDetail = RegExp(
    r'[\s-]+(eur|europe|usa|world|multi|v\d+( \d+)*|\d+( \d+){2,})[\s-]*$',
    caseSensitive: false);

/// The title to look [fileName] up by: [cleanRomName] without the words
/// dumpers add outside brackets, so an update is looked up as its game.
String lookupTitle(String fileName) {
  final clean = cleanRomName(fileName);
  var name = clean
      .replaceFirst(_titleId, '')
      .replaceFirst(_setMark, '')
      .replaceFirst(_region, '');
  for (var dumped = false;;) {
    final shorter = name.replaceFirst(_dumpWord, '');
    if (shorter != name) {
      dumped = true;
      name = shorter;
      continue;
    }
    final bare = dumped ? name.replaceFirst(_dumpDetail, '') : name;
    if (bare == name) break;
    name = bare;
  }
  return name.isEmpty ? clean : name;
}

/// [title] for a phone's narrow row or cover: one that is just the file name
/// loses its extension and tags, which the row shows on its own line.
String phoneTitle(String title, String fileName) {
  if (title != fileName) return title;
  final clean = cleanRomName(fileName);
  return clean.isEmpty ? fileName : clean;
}
