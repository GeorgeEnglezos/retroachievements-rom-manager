import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'scraper/rom_path_key.dart';

/// A deleted file that is still in the recycle bin: where it waits, and the
/// small file beside it that says where it came from.
class BinnedFile {
  final String stored, info;
  final int size;
  final DateTime changed;
  const BinnedFile(this.stored, this.info, this.size, this.changed);
}

/// Which of [files] (path to size) are in the recycle bin, by [romPathKey].
/// Windows and Linux say where each file came from; macOS keeps that to itself,
/// and Android has no bin, so there it is always empty. [bins] is for tests.
Future<Map<String, BinnedFile>> findInRecycleBin(Map<String, int> files,
        {List<String>? bins}) =>
    files.isEmpty || !(Platform.isWindows || Platform.isLinux)
        ? Future.value(const {})
        : Isolate.run(() => _find(files, bins));

Map<String, BinnedFile> _find(Map<String, int> files, List<String>? bins) {
  final wanted = {for (final f in files.entries) romPathKey(f.key): f.value};
  final found = <String, BinnedFile>{};
  for (final bin in bins ?? _bins(files.keys)) {
    for (final info in _list(Platform.isWindows ? bin : p.join(bin, 'info'))) {
      try {
        if (info is! File) continue;
        final name = p.basename(info.path);
        final String? from;
        final String stored;
        if (Platform.isWindows) {
          if (!name.startsWith(r'$I')) continue;
          from = windowsOrigin(info.readAsBytesSync());
          stored = p.join(bin, '\$R${name.substring(2)}');
        } else {
          if (!name.endsWith('.trashinfo')) continue;
          from = linuxOrigin(info.readAsStringSync(), bin);
          stored = p.join(bin, 'files', p.basenameWithoutExtension(name));
        }
        if (from == null) continue;
        final key = romPathKey(from);
        final size = wanted[key];
        if (size == null || File(stored).lengthSync() != size) continue;
        final changed = info.lastModifiedSync();
        final other = found[key];
        if (other == null || other.changed.isBefore(changed)) {
          found[key] = BinnedFile(stored, info.path, size, changed);
        }
      } on FileSystemException {
        // Gone since, or not this user's.
      } on FormatException {
        // Not something a file manager wrote.
      }
    }
  }
  return found;
}

List<FileSystemEntity> _list(String dir) {
  try {
    return Directory(dir).listSync(followLinks: false);
  } on FileSystemException {
    return const [];
  }
}

/// The bins that files at [paths] would be in.
Set<String> _bins(Iterable<String> paths) {
  if (Platform.isWindows) {
    return {
      for (final root in {for (final path in paths) p.rootPrefix(path)})
        // One folder per user of the PC; only the own one can be read.
        for (final user in _list(p.join(root, r'$Recycle.Bin')))
          if (user is Directory) user.path,
    };
  }
  final env = Platform.environment;
  return {
    if (env['XDG_DATA_HOME'] case final data?) p.join(data, 'Trash'),
    if (env['HOME'] case final home?) p.join(home, '.local/share/Trash'),
    // Other drives have their own at the top.
    for (final folder in {for (final path in paths) ..._above(path)})
      for (final e in _list(folder))
        if (p.basename(e.path).startsWith('.Trash-')) e.path,
  };
}

Iterable<String> _above(String path) sync* {
  for (var d = p.dirname(path); ; d = p.dirname(d)) {
    yield d;
    if (d == p.dirname(d)) return;
  }
}

/// Where the file a Windows `$I` file is about came from.
String? windowsOrigin(Uint8List bytes) {
  if (bytes.length < 26) return null;
  final data = ByteData.sublistView(bytes);
  // Since Windows 10 the path's length is there; before, it always took 260.
  final at = data.getInt64(0, Endian.little) == 2 ? 28 : 24;
  final units = <int>[];
  for (var i = at; i + 1 < bytes.length; i += 2) {
    final unit = data.getUint16(i, Endian.little);
    if (unit == 0) break;
    units.add(unit);
  }
  return units.isEmpty ? null : String.fromCharCodes(units);
}

/// Where the file a `.trashinfo` file is about came from. In the bin of another
/// drive that is told from the drive's top folder.
String? linuxOrigin(String text, String bin) {
  for (final line in const LineSplitter().convert(text)) {
    if (!line.startsWith('Path=')) continue;
    final path = Uri.decodeComponent(line.substring(5));
    return p.isAbsolute(path) ? path : p.join(p.dirname(bin), path);
  }
  return null;
}

/// Puts [binned] back at [path]. Throws a [FileSystemException] when it can't,
/// also when there is a file already.
Future<void> restoreFromBin(BinnedFile binned, String path) async {
  if (await File(path).exists()) {
    throw FileSystemException('There is a file already', path);
  }
  await Directory(p.dirname(path)).create(recursive: true);
  await File(binned.stored).rename(path);
  try {
    await File(binned.info).delete();
  } on FileSystemException {
    // Only a leftover without its file, which the system clears itself.
  }
}
