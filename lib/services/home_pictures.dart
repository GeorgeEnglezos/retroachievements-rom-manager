import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The user's own pictures on Home, copied into the app's folder so that the
/// original may be moved or deleted.
class HomePictures {
  /// The folder they are kept in; the app's own unless a test gives one.
  final Directory? _dir;
  const HomePictures([this._dir]);

  static const instance = HomePictures();

  Future<Directory> _folder() async =>
      _dir ??
      Directory(p.join(
          (await getApplicationSupportDirectory()).path, 'home_pictures'));

  /// Copies the picture at [path] in and gives the copy's path.
  Future<String> add(String path) async {
    final copy = await _newPath(p.extension(path));
    await File(path).copy(copy);
    return copy;
  }

  /// Keeps a picture that came inside a file and gives its path.
  Future<String> addBytes(List<int> bytes, String extension) async {
    final path = await _newPath(extension);
    await File(path).writeAsBytes(bytes);
    return path;
  }

  Future<String> _newPath(String extension) async {
    final dir = await (await _folder()).create(recursive: true);
    return p.join(
        dir.path, '${DateTime.now().microsecondsSinceEpoch}$extension');
  }

  /// Deletes every copy that is not among [keep].
  Future<void> sweep(Set<String> keep) async {
    final dir = await _folder();
    if (!await dir.exists()) return;
    final kept = {for (final path in keep) p.normalize(path)};
    await for (final file in dir.list()) {
      if (file is! File || kept.contains(p.normalize(file.path))) continue;
      try {
        await file.delete();
      } on FileSystemException {
        // Still open somewhere; the next sweep takes it.
      }
    }
  }
}
