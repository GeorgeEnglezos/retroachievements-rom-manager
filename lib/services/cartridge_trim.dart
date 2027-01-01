import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'n3ds_files.dart';
import 'switch_files.dart';

/// The space after the game in a 3DS or Switch cartridge image, from its own
/// header.
typedef CartridgeSpace = ({
  /// Where the game ends.
  int end,

  /// The size of the cartridge it came on.
  int full,

  /// The cartridge keeps its save in that space (media type 2, "CARD2"). It
  /// looks empty, but cutting it breaks the file on a flash cartridge.
  bool savesThere,
});

/// Null for anything but a whole cartridge image (.cci, .3ds, .xci).
CartridgeSpace? cartridgeSpace(String path) {
  if (p.extension(path).toLowerCase() == '.xci') return _xciSpace(path);
  if (!const {'.cci', '.3ds'}.contains(p.extension(path).toLowerCase())) {
    return null;
  }
  try {
    final f = File(path).openSync();
    try {
      final bytes = f.readSync(0x200);
      if (bytes.length < 0x200 ||
          String.fromCharCodes(bytes, 0x100, 0x104) != 'NCSD') {
        return null;
      }
      final h = ByteData.sublistView(bytes);
      // Sizes count in blocks, doubled as often as this byte says.
      final shift = h.getUint8(0x18E);
      if (shift > 7) return null;
      final unit = 0x200 << shift;
      var end = 0;
      for (var i = 0x120; i < 0x160; i += 8) {
        final size = h.getUint32(i + 4, Endian.little);
        final partEnd = h.getUint32(i, Endian.little) + size;
        if (size > 0 && partEnd > end) end = partEnd;
      }
      final full = h.getUint32(0x104, Endian.little) * unit;
      // The biggest cartridge is 4 GB; more is a broken header.
      if (end == 0 || end * unit > full || full > 1 << 32) return null;
      return (
        end: end * unit,
        full: full,
        savesThere: h.getUint8(0x18D) == 2,
      );
    } finally {
      f.closeSync();
    }
  } on FileSystemException {
    return null;
  }
}

/// A Switch cartridge says its size in one byte, in GB of which 7% is kept back.
const _xciSizes = {0xFA: 1, 0xF8: 2, 0xF0: 4, 0xE0: 8, 0xE1: 16, 0xE2: 32};

CartridgeSpace? _xciSpace(String path) {
  final file = readSwitchFile(path);
  // A combined file was never as big as its cartridge.
  if (file == null || file.isCombined) return null;
  final gigabytes = _xciSizes[file.cardSize];
  if (gigabytes == null) return null;
  final full = gigabytes * 0x3B800000;
  return file.end > full
      ? null
      : (end: file.end, full: full, savesThere: false);
}

/// How much trimming left out of the file at [path]; 0 when it is whole.
int trimmedSpace(String path) {
  final space = cartridgeSpace(path);
  if (space == null) return 0;
  final size = File(path).lengthSync();
  return size >= space.end && size < space.full ? space.full - size : 0;
}

const _chunk = 1 << 24;

bool _isFiller(Uint8List bytes) {
  for (final b in bytes) {
    if (b != 0xFF) return false;
  }
  return true;
}

/// A quick look at whether only filler follows the game: the start, middle and
/// end of it. [trimCartridge] reads all of it before it cuts.
bool looksLikeFiller(String path, int from, int size) {
  final f = File(path).openSync();
  try {
    for (final at in {from, (from + size) ~/ 2, size - 0x1000}) {
      f.setPositionSync(at < from ? from : at);
      if (!_isFiller(f.readSync(0x1000))) return false;
    }
    return true;
  } finally {
    f.closeSync();
  }
}

/// Cuts the empty space after the game. Returns the bytes freed; 0 when there
/// is data in it, or nothing to cut. Throws a [FileSystemException] when the
/// file can't be changed.
Future<int> trimCartridge(String path) => Isolate.run(() {
      final space = cartridgeSpace(path);
      if (space == null || space.savesThere) return 0;
      // Append opens an existing file for writing without emptying it.
      final f = File(path).openSync(mode: FileMode.append);
      try {
        final size = f.lengthSync();
        if (size <= space.end) return 0;
        f.setPositionSync(space.end);
        for (var bytes = f.readSync(_chunk);
            bytes.isNotEmpty;
            bytes = f.readSync(_chunk)) {
          if (!_isFiller(bytes)) return 0;
        }
        f.truncateSync(space.end);
        return size - space.end;
      } finally {
        f.closeSync();
      }
    });

/// Puts the space [trimCartridge] cut back, so the file is as big as its cartridge
/// again. Leaves the file as it was when the disk is full.
Future<void> untrimCartridge(String path) => Isolate.run(() {
      final missing = trimmedSpace(path);
      if (missing == 0) return;
      final f = File(path).openSync(mode: FileMode.append);
      try {
        final before = f.lengthSync();
        try {
          final filler = Uint8List(_chunk)..fillRange(0, _chunk, 0xFF);
          f.setPositionSync(before);
          for (var left = missing; left > 0; left -= _chunk) {
            f.writeFromSync(filler, 0, left < _chunk ? left : _chunk);
          }
          f.flushSync();
        } catch (_) {
          f.truncateSync(before);
          rethrow;
        }
      } finally {
        f.closeSync();
      }
    });

/// Sets the "not encrypted" mark of a game that is decrypted but still marked
/// as encrypted. False when that isn't what is wrong with it.
Future<bool> fixN3dsMark(String path) async {
  final size = await File(path).length();
  final header = await readN3dsHeader(path, size, 0);
  final at = header?.markAt;
  if (at == null || header!.content != N3dsContent.mislabelled) return false;
  // Append opens for reading and writing, wherever the position is set.
  final f = await File(path).open(mode: FileMode.append);
  try {
    await f.setPosition(at);
    final old = await f.readByte();
    await f.setPosition(at);
    await f.writeByte(old | 4);
    await f.flush();
  } finally {
    await f.close();
  }
  return true;
}
