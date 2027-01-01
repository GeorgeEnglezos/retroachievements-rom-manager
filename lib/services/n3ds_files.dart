import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'atomic_write.dart';
import 'log_service.dart';
import 'scraper/rom_path_key.dart';
import 'switch_grouping.dart' show TitlePart;

/// Whether an emulator can read what is inside a 3DS file.
enum N3dsContent {
  readable,

  /// Decrypted, but the header still says encrypted, so emulators refuse it.
  mislabelled,
  encrypted,
}

/// What a 3DS file's own header says about it. Dumps are named every which
/// way, so the title id in the file is the only sure sign that an update
/// belongs to a game.
class N3dsFile {
  /// 16 hex digits. The first 8 say what the file is, the rest which game.
  final String titleId;

  /// The version of an installable file; 0 for a cartridge image.
  final int version;
  final N3dsContent content;

  /// Size and time of the file these were read from.
  final int size;
  final int modified;

  /// Where the byte with the "not encrypted" mark is. Only known right after
  /// reading, and never for a package, whose contents carry checksums.
  final int? markAt;

  const N3dsFile({
    required this.titleId,
    this.version = 0,
    this.content = N3dsContent.readable,
    this.size = 0,
    this.modified = 0,
    this.markAt,
  });

  TitlePart get part => switch (titleId.substring(0, 8)) {
        '0004000E' => TitlePart.update,
        '0004008C' => TitlePart.dlc,
        _ => TitlePart.base,
      };

  /// The same for a game, its updates and its DLC. Anything else (a demo, a
  /// system title) stays on its own.
  String get groupKey =>
      part == TitlePart.base && !titleId.startsWith('00040000')
          ? titleId
          : titleId.substring(8);

  Map<String, dynamic> toJson() => {
        'titleId': titleId,
        'version': version,
        'content': content.name,
        'size': size,
        'modified': modified,
      };

  factory N3dsFile.fromJson(Map<String, dynamic> j) => N3dsFile(
        titleId: j['titleId'] as String,
        version: j['version'] as int,
        content: N3dsContent.values.byName(j['content'] as String),
        size: j['size'] as int,
        modified: j['modified'] as int,
      );
}

// Homebrew (.3dsx) carries no title id.
const _extensions = {'.3ds', '.cci', '.cxi', '.cia'};

bool isN3dsFile(String path) =>
    _extensions.contains(p.extension(path).toLowerCase());

/// An installable package. Emulators don't start one, they install it first.
bool isN3dsPackage(String path) => p.extension(path).toLowerCase() == '.cia';

final Map<String, N3dsFile> _known = {};
Future<void> _queue = Future.value();
String? _loadedFrom;

/// What is known about the 3DS file at [path]; null until [readN3dsFiles] has
/// read it, or when it is no 3DS file.
N3dsFile? n3dsFile(String path) =>
    isN3dsFile(path) ? _known[romPathKey(path)] : null;

@visibleForTesting
void seedN3dsFile(String path, N3dsFile file) =>
    _known[romPathKey(path)] = file;

/// Forgets everything read so far.
void clearN3dsFiles() {
  _known.clear();
  _loadedFrom = null;
}

/// Reads the headers of the 3DS files among [paths] that are new or changed,
/// and keeps the result in [dataDir]. True when anything was learned.
Future<bool> readN3dsFiles(Iterable<String> paths, Directory dataDir) {
  final files = paths.where(isN3dsFile).toList();
  if (files.isEmpty) return Future.value(false);
  final done = _queue.then((_) => _read(files, dataDir));
  _queue = done.then((_) {}, onError: (_) {});
  return done;
}

Future<bool> _read(List<String> paths, Directory dataDir) async {
  final cache = File(p.join(dataDir.path, 'n3ds.json'));
  var learned = false;
  if (_loadedFrom != cache.path) {
    _loadedFrom = cache.path;
    try {
      if (await cache.exists()) {
        final saved =
            jsonDecode(await cache.readAsString()) as Map<String, dynamic>;
        for (final e in saved.entries) {
          _known[e.key] = N3dsFile.fromJson(e.value as Map<String, dynamic>);
        }
        learned = saved.isNotEmpty;
      }
    } catch (e) {
      LogService.error('N3dsFiles', 'load failed', err: e);
    }
  }
  var read = false;
  for (final path in paths) {
    try {
      final stat = await File(path).stat();
      if (stat.type != FileSystemEntityType.file) continue;
      final modified = stat.modified.millisecondsSinceEpoch;
      final old = _known[romPathKey(path)];
      // Decrypting keeps the size, and some tools keep the date too, so a file
      // that couldn't be read is always looked at again.
      if (old?.content == N3dsContent.readable &&
          old?.size == stat.size &&
          old?.modified == modified) {
        continue;
      }
      final file = await readN3dsHeader(path, stat.size, modified);
      if (file == null) continue;
      if (jsonEncode(file) == jsonEncode(old)) continue;
      _known[romPathKey(path)] = file;
      read = true;
    } catch (e) {
      LogService.error('N3dsFiles', 'Cannot read a 3DS header', err: e);
    }
  }
  if (read) {
    try {
      await dataDir.create(recursive: true);
      await writeAtomic(cache, jsonEncode(_known));
    } catch (e) {
      LogService.error('N3dsFiles', 'save failed', err: e);
    }
  }
  return learned || read;
}

String _hex(int high, int low) =>
    (high.toRadixString(16).padLeft(8, '0') +
            low.toRadixString(16).padLeft(8, '0'))
        .toUpperCase();

/// How long the signature in front of a TMD is, by its [kind].
int? tmdSignatureSize(int kind) => switch (kind) {
      0x10003 => 0x240,
      0x10004 => 0x140,
      0x10005 => 0x80,
      _ => null,
    };

/// What the file at [path] says about itself, read anew. Null when it isn't
/// laid out the way its name says.
Future<N3dsFile?> readN3dsHeader(String path, int size, int modified) async {
  final f = await File(path).open();
  try {
    Future<ByteData> at(int offset, int length) async {
      await f.setPosition(offset);
      final bytes = await f.read(length);
      if (bytes.length < length) throw const FormatException('file too short');
      return ByteData.sublistView(bytes);
    }

    const le = Endian.little;
    if (isN3dsPackage(path)) {
      // Header, certificates, ticket and TMD, then the contents, each starting
      // on a multiple of 64.
      final h = await at(0, 0x20);
      int aligned(int offset) => (h.getUint32(offset, le) + 63) & ~63;
      if (h.getUint32(0, le) != 0x2020) return null;
      final tmd = aligned(0) + aligned(8) + aligned(12);
      // The signature in front of the TMD is as long as its kind says.
      final signature = tmdSignatureSize((await at(tmd, 4)).getUint32(0));
      if (signature == null) return null;
      final t = await at(tmd + signature, 0x9C4 + 8);
      return N3dsFile(
        titleId: _hex(t.getUint32(0x4C), t.getUint32(0x50)),
        version: t.getUint16(0x9C),
        // The package can be encrypted as a whole, or only what is inside.
        content: t.getUint16(0x9C4 + 6) & 1 != 0
            ? N3dsContent.encrypted
            : await _content(at, tmd + aligned(16)),
        size: size,
        modified: modified,
      );
    }
    final h = await at(0, 0x200);
    final magic = String.fromCharCodes(Uint8List.sublistView(h, 0x100, 0x104));
    // A cartridge image holds several parts, the game first; .cxi is just that.
    final game = switch (magic) {
      'NCSD' => h.getUint32(0x120, le) * (0x200 << h.getUint8(0x18E)),
      'NCCH' => 0,
      _ => null,
    };
    if (game == null) return null;
    return N3dsFile(
      titleId: _hex(h.getUint32(0x10C, le), h.getUint32(0x108, le)),
      content: await _content(at, game),
      size: size,
      modified: modified,
      markAt: game + 0x18F,
    );
  } finally {
    await f.close();
  }
}

/// Whether the game data starting at [start] can be read. A file can be
/// decrypted without its header saying so, so then the data itself is checked.
Future<N3dsContent> _content(
    Future<ByteData> Function(int, int) at, int start) async {
  const le = Endian.little;
  final h = await at(start, 0x200);
  String text(ByteData d, int from, int to) =>
      String.fromCharCodes(Uint8List.sublistView(d, from, to));
  if (text(h, 0x100, 0x104) != 'NCCH') return N3dsContent.encrypted;
  if (h.getUint8(0x18F) & 4 != 0) return N3dsContent.readable;
  // Offsets count in blocks, doubled as often as this byte says.
  final unit = 0x200 << h.getUint8(0x18E);
  final programs = h.getUint32(0x1A0, le) * unit;
  final assets = h.getUint32(0x1B0, le) * unit;
  final plain = [
    if (h.getUint32(0x180, le) != 0)
      // The second header repeats the game's id.
      text(await at(start + 0x400, 8), 0, 8) == text(h, 0x118, 0x120),
    if (programs != 0)
      const {'.code', 'icon', 'banner', 'logo'}.contains(
          text(await at(start + programs, 8), 0, 8).replaceAll('\x00', '')),
    if (assets != 0) text(await at(start + assets, 4), 0, 4) == 'IVFC',
  ];
  return plain.isNotEmpty && plain.every((ok) => ok)
      ? N3dsContent.mislabelled
      : N3dsContent.encrypted;
}
