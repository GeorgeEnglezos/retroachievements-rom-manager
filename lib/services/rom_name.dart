import 'package:path/path.dart' as p;

/// [path]'s extension, lowercased and without the dot (`'iso'`), or `''`.
String bareExtension(String path) =>
    p.extension(path).replaceFirst('.', '').toLowerCase();

/// Reduces a ROM filename to a bare game title.
/// Drops the extension, strips `(...)`/`[...]` tags (region, revision, disc),
/// and collapses `_`/`.`/whitespace separators.
String cleanRomName(String fileName) {
  var name = p.basenameWithoutExtension(fileName);
  name = name.replaceAll(RegExp(r'[\(\[][^\)\]]*[\)\]]'), ' '); // (USA) [!] (Disc 1)
  name = name.replaceAll(RegExp(r'[._]'), ' '); // separators
  return name.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// [title] for a phone's narrow row or cover: one that is just the file name
/// loses its extension and tags, which the row shows on its own line.
String phoneTitle(String title, String fileName) {
  if (title != fileName) return title;
  final clean = cleanRomName(fileName);
  return clean.isEmpty ? fileName : clean;
}
