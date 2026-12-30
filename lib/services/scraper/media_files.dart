import 'dart:io';

import 'package:path/path.dart' as p;

const imageExtensions = ['.png', '.jpg', '.jpeg', '.webp'];

/// The pictures in [folder], by [mediaKey] of their name. A name saved in
/// several formats keeps the first one of [imageExtensions]. Empty when the
/// folder is missing or can't be read.
Map<String, String> picturesIn(String folder, {bool recursive = false}) {
  final files = filesUnder(folder, recursive: recursive)
      .where((f) => _rank(f) >= 0)
      .toList()
    ..sort((a, b) => _rank(b).compareTo(_rank(a)));
  return {
    for (final f in files)
      mediaKey(p.withoutExtension(p.relative(f, from: folder))): f,
  };
}

int _rank(String path) =>
    imageExtensions.indexOf(p.extension(path).toLowerCase());

/// One spelling for a media name, so case and separators don't matter.
String mediaKey(String name) => name.replaceAll(r'\', '/').toLowerCase();

/// File paths in [folder]; empty when it is missing or can't be read.
List<String> filesUnder(String folder, {bool recursive = false}) {
  try {
    return [
      for (final e in Directory(folder)
          .listSync(recursive: recursive, followLinks: false))
        if (e is File) e.path,
    ];
  } on FileSystemException {
    return const [];
  }
}

/// Subfolder paths of [folder]; empty when it is missing or can't be read.
List<String> foldersIn(String folder) {
  try {
    return [
      for (final e in Directory(folder).listSync())
        if (e is Directory) e.path,
    ];
  } on FileSystemException {
    return const [];
  }
}

/// [raw] as another app wrote it, resolved against [base] into an absolute
/// native path; `~` is the home folder. Windows apps write `..\` whatever
/// system reads the file.
String resolvePath(String base, String raw) {
  var path = p.separator == r'\' ? raw : raw.replaceAll(r'\', '/');
  if (path.startsWith('~')) {
    final home = Platform
        .environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
    if (home != null) path = '$home${path.substring(1)}';
  }
  return p.normalize(p.join(base, path));
}

/// [raw], a rating out of [best] ("80%", "4.5"), on EmulationStation's 0 to 1
/// scale. Null when unrated.
String? ratingOutOf(int best, String? raw) {
  final value = double.tryParse(raw?.replaceAll('%', '').trim() ?? '');
  if (value == null || value <= 0) return null;
  return (value / best).toStringAsFixed(2);
}
