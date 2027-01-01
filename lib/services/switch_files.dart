import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:raw_hash/raw_hash.dart' show NativeMd5;

import 'scraper/rom_path_key.dart';
import 'switch_grouping.dart'
    show TitlePart, switchDisplayTitle, switchGroupKey, switchTitleId;

/// Reading Nintendo Switch packages (.nsp) and cartridge images (.xci), and
/// putting a game, its update and its DLC into one such file.
///
/// Both are plain lists of files with a table in front. Combining only moves
/// those files over to one list: nothing in them is opened, decrypted or
/// changed, so it needs no keys. What is left of each original (its table, and
/// the padding at its end) goes in one more small file, [_originalsName], which
/// emulators and installers pass over. It is what [splitSwitch] makes the
/// originals from again.

const _originalsName = 'rarm-originals.json';

typedef SwitchEntry = ({String name, int at, int size});

/// One file to go in, or that went in. [id] is its title id, uppercased.
typedef SwitchContent = ({TitlePart part, int? version, String? id});

class SwitchFile {
  final String path;
  final int size;

  /// The files in it, in the order they are stored.
  final List<SwitchEntry> entries;

  /// Where a cartridge image keeps the game's files; 0 in a package.
  final int base;

  /// The table of the cartridge's sections, as offset and length.
  final (int, int) root;

  /// The size of the cartridge as its header says it; null for a package.
  final int? cardSize;

  /// Where the game ends. Only empty space may follow.
  final int end;

  const SwitchFile._(this.path, this.size, this.entries, this.base, this.root,
      this.cardSize, this.end);

  bool get isCartridge => cardSize != null;
  int get start => entries.first.at;

  SwitchEntry? get _originals =>
      entries.where((e) => e.name == _originalsName).firstOrNull;

  /// Made by [combineSwitch].
  bool get isCombined => _originals != null;

  /// How many titles it holds: the game, an update and each DLC count as one.
  int get titles =>
      entries.where((e) => e.name.toLowerCase().endsWith('.cnmt.nca')).length;

  /// The title ids its tickets name, uppercased. Not every title has one.
  Set<String> get ticketIds => _ticketIds(entries.map((e) => e.name));
}

Set<String> _ticketIds(Iterable<String> names) => {
      for (final n in names)
        if (_ticket.firstMatch(n) case final m?) m[1]!.toUpperCase(),
    };

final _ticket = RegExp(r'^([0-9a-f]{16})[0-9a-f]{16}\.tik$', caseSensitive: false);

/// The title id of the file called [name] with the files [inside] in it. What
/// is in it counts for more than its name; null when neither says it.
String? switchFileId(String name, Iterable<String> inside) {
  final tickets = _ticketIds(inside);
  // A file with several titles has the ids of several.
  if (tickets.length == 1 &&
      inside.where((n) => n.toLowerCase().endsWith('.cnmt.nca')).length == 1) {
    return tickets.single;
  }
  final id = switchTitleId(name);
  if (id == null || id.contains('X')) return null;
  String? game(String id) => switchGroupKey('[$id].nsp');
  return tickets.every((t) => game(t) == game(id)) ? id : null;
}

/// Null for anything that isn't a whole .nsp or .xci.
SwitchFile? readSwitchFile(String path) {
  final cartridge = switch (p.extension(path).toLowerCase()) {
    '.nsp' => false,
    '.xci' => true,
    _ => null,
  };
  if (cartridge == null) return null;
  try {
    final f = File(path).openSync();
    try {
      final size = f.lengthSync();
      Uint8List read(int at, int length) => readSwitchBytes(f, at, length);
      var base = 0, root = (0, 0), sectionEnd = 0;
      int? cardSize;
      if (cartridge) {
        final h = readSwitchBytes(f, 0x100, 0x100);
        if (latin1.decode(h.sublist(0, 4)) != 'HEAD') return null;
        cardSize = h[0x0D];
        final at = ByteData.sublistView(h).getUint64(0x30, Endian.little);
        final (sections, length) = switchTable(read, at, 'HFS0', 0x40);
        // What follows the game's own section would be lost.
        if (sections.last.name != 'secure') return null;
        root = (at, length);
        base = sections.last.at;
        sectionEnd = base + sections.last.size;
      }
      final (entries, length) = cartridge
          ? switchTable(read, base, 'HFS0', 0x40)
          : switchTable(read, 0, 'PFS0', 0x18);
      var end = base + length;
      for (final e in entries) {
        if (e.at < end) return null;
        end = e.at + e.size;
      }
      if (end > size) return null;
      return SwitchFile._(path, size, entries, base, root, cardSize,
          math.max(end, math.min(sectionEnd, size)));
    } finally {
      f.closeSync();
    }
  } on FileSystemException {
    return null;
  } on BrokenSwitchFile {
    return null;
  }
}

class BrokenSwitchFile implements Exception {}

typedef SwitchRead = Uint8List Function(int at, int length);

Uint8List readSwitchBytes(RandomAccessFile f, int at, int length) {
  if (at < 0 || length < 0) throw BrokenSwitchFile();
  f.setPositionSync(at);
  final bytes = f.readSync(length);
  if (bytes.length < length) throw BrokenSwitchFile();
  return bytes;
}

/// The files a table at [at] lists, by position, and how long the table is.
(List<SwitchEntry>, int) switchTable(
    SwitchRead read, int at, String magic, int entrySize) {
  final h = read(at, 16);
  if (latin1.decode(h.sublist(0, 4)) != magic) throw BrokenSwitchFile();
  final head = ByteData.sublistView(h);
  final count = head.getUint32(4, Endian.little);
  final names = head.getUint32(8, Endian.little);
  // No game comes near these; a broken header does.
  if (count == 0 || count > 10000 || names > 1 << 24) throw BrokenSwitchFile();
  final length = 16 + count * entrySize + names;
  final bytes = read(at, length);
  final data = ByteData.sublistView(bytes);
  final out = <SwitchEntry>[];
  for (var i = 16; i < 16 + count * entrySize; i += entrySize) {
    final offset = data.getUint64(i, Endian.little);
    final size = data.getUint64(i + 8, Endian.little);
    final name = 16 + count * entrySize + data.getUint32(i + 16, Endian.little);
    final end = name < length ? bytes.indexOf(0, name) : -1;
    if (end < 0 || offset < 0 || size < 0) throw BrokenSwitchFile();
    out.add((
      name: utf8.decode(bytes.sublist(name, end), allowMalformed: true),
      at: at + length + offset,
      size: size,
    ));
  }
  return (out..sort((a, b) => a.at.compareTo(b.at)), length);
}

/// An original file, and where each of its bytes is now: in a file of its own,
/// or in a combined one.
class _Original {
  final String name;
  final int size;
  final SwitchContent content;
  final String? md5;

  /// The file its contents are in.
  final String path;

  /// The bytes before its first file. Those of a cartridge image run to
  /// hundreds of MB, so they stay where they are: the first [headLength] bytes
  /// of [path], with [patches] laid over them.
  final Uint8List? head;
  final int headLength;
  final List<(int, Uint8List)> patches;

  /// Its files, each with the bytes that stand before it.
  final List<(Uint8List, String, SwitchEntry)> files;

  /// What stands between its last file and its end.
  final Uint8List after;

  /// The empty space that follows, and the byte it is filled with.
  final int tail, filler;

  const _Original({
    required this.name,
    required this.size,
    required this.content,
    required this.path,
    required this.files,
    required this.after,
    required this.tail,
    required this.filler,
    this.md5,
    this.head,
    this.headLength = 0,
    this.patches = const [],
  });

  static List<_Original> read(SwitchFile file, SwitchContent content) {
    final f = File(file.path).openSync();
    try {
      if (file._originals case final e?) {
        return _fromJson(file, jsonDecode(utf8.decode(readSwitchBytes(f, e.at, e.size))));
      }
      var at = file.start;
      final files = <(Uint8List, String, SwitchEntry)>[];
      for (final e in file.entries) {
        files.add((readSwitchBytes(f, at, e.at - at), e.name, e));
        at = e.at + e.size;
      }
      return [
        _Original(
          name: p.basename(file.path),
          size: file.size,
          content: content,
          path: file.path,
          files: files,
          after: readSwitchBytes(f, at, file.end - at),
          tail: file.size - file.end,
          filler: file.size == file.end ? 0xFF : readSwitchBytes(f, file.end, 1).single,
          head: file.isCartridge ? null : readSwitchBytes(f, 0, file.start),
          headLength: file.base,
          patches: [
            if (file.isCartridge)
              for (final (from, length) in [
                (0x100, 0x100),
                file.root,
                (file.base, file.start - file.base),
              ])
                (from, readSwitchBytes(f, from, length)),
          ],
        ),
      ];
    } finally {
      f.closeSync();
    }
  }

  static List<_Original> _fromJson(SwitchFile file, Object? json) {
    final stored = {for (final e in file.entries) e.name: e};
    try {
      return [
        for (final o in (json as Map)['originals'] as List)
          _Original(
            name: p.basename(o['name'] as String),
            size: o['size'] as int,
            md5: o['md5'] as String,
            content: (
              part: TitlePart.values.byName(o['part'] as String),
              version: o['version'] as int?,
              // Files from before it was kept.
              id: o['id'] as String? ??
                  switchFileId(o['name'] as String,
                      [for (final f in o['files'] as List) f[1] as String]),
            ),
            path: file.path,
            files: [
              for (final [before, name, now] in o['files'] as List)
                (base64.decode(before as String), name as String, stored[now]!),
            ],
            after: base64.decode(o['after'] as String),
            tail: o['tail'] as int,
            filler: o['filler'] as int,
            head: switch (o['head']) {
              final String h => base64.decode(h),
              _ => null,
            },
            headLength: file.base,
            patches: [
              for (final [at, bytes] in (o['patches'] ?? const []) as List)
                (at as int, base64.decode(bytes as String)),
            ],
          ),
      ];
    } catch (_) {
      throw BrokenSwitchFile();
    }
  }

  Map<String, Object?> toJson(List<String> now, String md5) => {
        'name': name,
        'size': size,
        'md5': md5,
        'part': content.part.name,
        'version': content.version,
        'id': content.id,
        'files': [
          for (final (i, (before, name, _)) in files.indexed)
            [base64.encode(before), name, now[i]],
        ],
        'after': base64.encode(after),
        'tail': tail,
        'filler': filler,
        if (head != null) 'head': base64.encode(head!),
        if (head == null)
          'patches': [
            for (final (at, bytes) in patches) [at, base64.encode(bytes)],
          ],
      };
}

/// The originals in the combined file at [path], or null for any other file.
/// The first is the game.
List<SwitchContent>? combinedContents(String path) {
  final file = readSwitchFile(path);
  if (file == null || !file.isCombined) return null;
  try {
    return [
      for (final o in _Original.read(file, _unused)) o.content,
    ];
  } on FileSystemException {
    return null;
  } on BrokenSwitchFile {
    return null;
  }
}

/// The names of the originals in the combined file at [path], in the order of
/// [combinedContents], and the room they take together.
(List<String>, int) originalFiles(String path) {
  final all = _Original.read(readSwitchFile(path)!, _unused);
  return ([for (final o in all) o.name], all.fold(0, (s, o) => s + o.size));
}

const SwitchContent _unused = (part: TitlePart.base, version: null, id: null);

/// A file to combine. Of a combined one, [keepUpdate] can leave out the update,
/// for a newer one.
typedef SwitchSource = ({
  String path,
  SwitchContent content,
  bool keepUpdate,
});

/// Lets the app stop work in another isolate, which reads it between pieces.
class SwitchStop {
  final Pointer<Uint8> _flag = calloc<Uint8>();
  void stop() => _flag.value = 1;
  void free() => calloc.free(_flag);
}

enum SwitchOutcome { done, mismatch, stopped }

/// Puts [sources], the game first, into the new file [target]. Then reads it
/// back and checks that each original can be made from it.
Future<SwitchOutcome> combineSwitch(List<SwitchSource> sources, String target,
        {SwitchStop? stop, void Function(double? done, bool checking)? onProgress}) =>
    _inIsolate(stop, onProgress, _combining(sources, target));

typedef _Work = SwitchOutcome Function(_Job);

// Made here, as a closure takes everything around it along to the isolate.
_Work _combining(List<SwitchSource> sources, String target) =>
    (job) => _combine(sources, target, job);
_Work _splitting(String path, String folder, String? tidyFor, bool updateOnly) =>
    (job) => _split(path, folder, tidyFor, updateOnly, job);

/// Makes the originals in the combined file at [path] again, in [folder].
/// Their names, the game first.
///
/// They get the names they had. With [tidyFor], the folder they will end up in,
/// they get `Game [id][v0].nsp` instead, where that is free and both the id and
/// the version are known. [updateOnly] makes nothing but the update.
Future<(SwitchOutcome, List<String>)> splitSwitch(String path, String folder,
    {String? tidyFor,
    bool updateOnly = false,
    SwitchStop? stop,
    void Function(double? done, bool checking)? onProgress}) async {
  var names = const <String>[];
  final outcome = await _inIsolate(
      stop, onProgress, _splitting(path, folder, tidyFor, updateOnly),
      onNames: (n) => names = n);
  return (outcome, names);
}

Future<SwitchOutcome> _inIsolate(
    SwitchStop? stop,
    void Function(double?, bool)? onProgress,
    _Work work,
    {void Function(List<String>)? onNames}) async {
  final port = ReceivePort();
  port.listen((m) => switch (m) {
        (final double done, final bool checking) =>
          onProgress?.call(done, checking),
        final List<String> names => onNames?.call(names),
        _ => null,
      });
  try {
    return await _run(work, port.sendPort, stop?._flag.address ?? 0);
  } finally {
    // Whatever was sent last is in the queue already.
    await Future<void>.delayed(Duration.zero);
    port.close();
  }
}

// On its own, so the isolate isn't sent anything but these.
Future<SwitchOutcome> _run(_Work work, SendPort port, int stop) =>
    Isolate.run(() {
      try {
        return work(_Job(port, stop));
      } on _Stopped {
        return SwitchOutcome.stopped;
      } on BrokenSwitchFile {
        return SwitchOutcome.mismatch;
      }
    });

class _Stopped implements Exception {}

const _chunk = 1 << 23;

class _Job {
  final SendPort port;
  final int _stop;
  int total = 0, _done = 0;
  int _told = -1;
  bool checking = false;
  _Job(this.port, this._stop);

  void step(int bytes) {
    if (_stop != 0 && Pointer<Uint8>.fromAddress(_stop).value != 0) {
      throw _Stopped();
    }
    _done += bytes;
    final now = total == 0 ? 0 : _done * 200 ~/ total;
    if (now == _told) return;
    _told = now;
    port.send((math.min(1.0, _done / total), checking));
  }
}

/// Goes through [o] from its first byte to its last. [onEntry] gets the
/// contents of the file with that index, [onRest] everything in between.
void _walk(_Original o, _Job job, void Function(List<int>) onRest,
    void Function(int, List<int>) onEntry) {
  final f = File(o.path).openSync();
  try {
    if (o.head != null) {
      onRest(o.head!);
      job.step(o.head!.length);
    } else {
      // The last patch goes past the head: it is the table after it.
      final end = o.patches.last.$1 + o.patches.last.$2.length;
      for (var at = 0; at < end;) {
        final piece = Uint8List(math.min(_chunk, end - at));
        final there = math.min(piece.length, math.max(0, o.headLength - at));
        if (there > 0) piece.setAll(0, readSwitchBytes(f, at, there));
        _patch(piece, at, o.patches);
        onRest(piece);
        job.step(piece.length);
        at += piece.length;
      }
    }
    for (final (i, (before, _, e)) in o.files.indexed) {
      onRest(before);
      for (var at = 0; at < e.size;) {
        final bytes = readSwitchBytes(f, e.at + at, math.min(_chunk, e.size - at));
        onEntry(i, bytes);
        job.step(bytes.length);
        at += bytes.length;
      }
    }
    onRest(o.after);
    final filler = Uint8List(math.min(_chunk, o.tail))
      ..fillRange(0, math.min(_chunk, o.tail), o.filler);
    for (var left = o.tail; left > 0;) {
      final n = math.min(left, filler.length);
      onRest(n == filler.length ? filler : Uint8List.sublistView(filler, 0, n));
      job.step(n);
      left -= n;
    }
  } finally {
    f.closeSync();
  }
}

/// Lays [patches] over [piece], which stands at [at].
void _patch(Uint8List piece, int at, List<(int, Uint8List)> patches) {
  for (final (from, bytes) in patches) {
    final first = math.max(from, at);
    final last = math.min(from + bytes.length, at + piece.length);
    if (first < last) {
      piece.setRange(first - at, last - at, bytes, first - from);
    }
  }
}

/// The checksum of [o] as it can be made now. [write] gets all of it.
String _sum(_Original o, _Job job, [void Function(List<int>)? write]) {
  final sum = _Sum();
  void both(List<int> bytes) {
    sum.add(bytes);
    write?.call(bytes);
  }

  _walk(o, job, both, (_, bytes) => both(bytes));
  return sum.close();
}

/// Whether the native library is there; tests run without it.
final _nativeMd5 = () {
  try {
    NativeMd5().close();
    return true;
  } on ArgumentError {
    return false;
  }
}();

class _Sum {
  final NativeMd5? _native = _nativeMd5 ? NativeMd5() : null;
  late final Digest _digest;
  late final ByteConversionSink _in = md5.startChunkedConversion(
      ChunkedConversionSink.withCallback((d) => _digest = d.single));
  void add(List<int> bytes) =>
      _native == null ? _in.add(bytes) : _native.add(bytes);
  String close() {
    if (_native != null) return _native.close();
    _in.close();
    return '$_digest';
  }
}

const _noSum = '00000000000000000000000000000000';

/// Kept under its own name whatever else goes in: the game is looked up by it.
bool _isContent(String name) =>
    const {'.nca', '.ncz', '.tik', '.cert'}.contains(p.extension(name).toLowerCase());

bool _sameBytes(String a, SwitchEntry x, String b, SwitchEntry y) {
  final f = File(a).openSync(), g = File(b).openSync();
  try {
    final one = readSwitchBytes(f, x.at, x.size), two = readSwitchBytes(g, y.at, y.size);
    for (var i = 0; i < one.length; i++) {
      if (one[i] != two[i]) return false;
    }
    return true;
  } finally {
    f.closeSync();
    g.closeSync();
  }
}

SwitchOutcome _combine(List<SwitchSource> sources, String target, _Job job) {
  final originals = <_Original>[];
  SwitchFile? game;
  for (final s in sources) {
    final file = readSwitchFile(s.path);
    if (file == null) throw BrokenSwitchFile();
    if (game != null && (file.isCartridge || file.isCombined)) throw BrokenSwitchFile();
    game ??= file;
    originals.addAll(_Original.read(file, s.content).where(
        (o) => s.keepUpdate || o.content.part != TitlePart.update));
  }
  _checkTails(originals);

  // What goes in, each file once, and what each original's files are called.
  final stored = <String, (String, SwitchEntry)>{};
  final now = <List<String>>[];
  final isNew = <List<bool>>[];
  for (final (i, o) in originals.indexed) {
    final names = <String>[], fresh = <bool>[];
    for (final (_, original, e) in o.files) {
      var name = original;
      var there = stored[name.toLowerCase()];
      if (there != null &&
          (there.$2.size != e.size ||
              // Bigger ones are found out by the checksum at the end.
              (e.size <= 1 << 20 && !_sameBytes(there.$1, there.$2, o.path, e)))) {
        if (_isContent(name)) throw BrokenSwitchFile();
        name = '$i-$name';
        there = stored[name.toLowerCase()];
        if (there != null) throw BrokenSwitchFile();
      }
      if (there == null) stored[name.toLowerCase()] = (o.path, e);
      names.add(there == null
          ? name
          : now
              .expand((n) => n)
              .followedBy(names)
              .firstWhere((n) => n.toLowerCase() == name.toLowerCase()));
      fresh.add(there == null);
    }
    now.add(names);
    isNew.add(fresh);
  }

  final sums = List.filled(originals.length, _noSum);
  Uint8List notes() => utf8.encode(jsonEncode({
        'format': 1,
        'originals': [
          for (final (i, o) in originals.indexed) o.toJson(now[i], sums[i]),
        ],
      }));
  // The checksums come in later and are always as long.
  final listed = <(String, int, Uint8List)>[];
  final open = <String, RandomAccessFile>{};
  final cartridge = game!.isCartridge;
  try {
    for (final (i, o) in originals.indexed) {
      for (final (j, (_, _, e)) in o.files.indexed) {
        if (!isNew[i][j]) continue;
        final f = open[o.path] ??= File(o.path).openSync();
        listed.add((
          now[i][j],
          e.size,
          cartridge ? readSwitchBytes(f, e.at, math.min(e.size, 0x200)) : Uint8List(0),
        ));
      }
    }
  } finally {
    for (final f in open.values) {
      f.closeSync();
    }
  }
  listed.add((_originalsName, notes().length, Uint8List(0)));

  final base = game.base;
  final header = _makeTable(listed, cartridge);
  job.total = 2 * originals.fold(0, (s, o) => s + o.size);
  final out = File(target).openSync(mode: FileMode.write);
  try {
    out.writeFromSync(Uint8List(0));
    if (cartridge) {
      // As it is in the source: what has to change is written at the end.
      final f = File(game.path).openSync();
      try {
        for (var at = 0; at < base;) {
          final bytes = readSwitchBytes(f, at, math.min(_chunk, base - at));
          _patch(bytes, at, originals.first.patches);
          out.writeFromSync(bytes);
          at += bytes.length;
        }
      } finally {
        f.closeSync();
      }
    }
    out.writeFromSync(header);
    for (final (i, o) in originals.indexed) {
      final sum = _Sum();
      _walk(o, job, sum.add, (j, bytes) {
        sum.add(bytes);
        if (isNew[i][j]) out.writeFromSync(bytes);
      });
      sums[i] = sum.close();
      if (o.md5 != null && o.md5 != sums[i]) throw BrokenSwitchFile();
    }
    final last = notes();
    out.writeFromSync(last);
    listed.last = (
      _originalsName,
      last.length,
      Uint8List.sublistView(last, 0, math.min(last.length, 0x200)),
    );
    final table = _makeTable(listed, cartridge);
    if (table.length != header.length) throw BrokenSwitchFile();
    if (cartridge) {
      var size = out.positionSync();
      out.writeFromSync(Uint8List(-size % 0x200));
      size = out.positionSync();
      _writeCartridgeHead(out, game.root, base, table, size,
          originals.first.patches);
    }
    out.setPositionSync(base);
    out.writeFromSync(table);
    out.flushSync();
  } finally {
    out.closeSync();
  }

  job.checking = true;
  final made = readSwitchFile(target);
  if (made == null || !made.isCombined) throw BrokenSwitchFile();
  final again = _Original.read(made, _unused);
  for (final (i, o) in again.indexed) {
    if (_sum(o, job) != sums[i]) return SwitchOutcome.mismatch;
  }
  return SwitchOutcome.done;
}

/// Only filler may follow the game: it is made again, not kept.
void _checkTails(List<_Original> originals) {
  for (final o in originals) {
    // One from a combined file has no end of its own any more.
    if (o.md5 != null || o.tail == 0) continue;
    final f = File(o.path).openSync();
    try {
      for (var at = o.size - o.tail; at < o.size;) {
        final bytes = readSwitchBytes(f, at, math.min(_chunk, o.size - at));
        for (final b in bytes) {
          if (b != o.filler) throw BrokenSwitchFile();
        }
        at += bytes.length;
      }
    } finally {
      f.closeSync();
    }
  }
}

/// The table of a package, or of a cartridge's section, for [files]: name,
/// size and, for a cartridge, the first bytes.
Uint8List _makeTable(List<(String, int, Uint8List)> files, bool cartridge) {
  final entrySize = cartridge ? 0x40 : 0x18;
  final names = BytesBuilder();
  final entries = ByteData(files.length * entrySize);
  final entryBytes = entries.buffer.asUint8List();
  var at = 0;
  for (final (i, (name, size, first)) in files.indexed) {
    final e = i * entrySize;
    entries
      ..setUint64(e, at, Endian.little)
      ..setUint64(e + 8, size, Endian.little)
      ..setUint32(e + 16, names.length, Endian.little);
    if (cartridge) {
      entries.setUint32(e + 20, math.min(size, 0x200), Endian.little);
      entryBytes.setAll(e + 32, sha256.convert(first).bytes);
    }
    names
      ..add(utf8.encode(name))
      ..addByte(0);
    at += size;
  }
  final align = cartridge ? 0x200 : 0x10;
  names.add(Uint8List(-(16 + entryBytes.length + names.length) % align));
  final head = ByteData(16)
    ..setUint32(4, files.length, Endian.little)
    ..setUint32(8, names.length, Endian.little);
  return Uint8List.fromList([
    ...latin1.encode(cartridge ? 'HFS0' : 'PFS0'),
    ...head.buffer.asUint8List(4),
    ...entryBytes,
    ...names.takeBytes(),
  ]);
}

/// What the front of a cartridge says of the section that grew: its size, the
/// checksums over it, and the cartridge it would fit on.
void _writeCartridgeHead(RandomAccessFile out, (int, int) root, int base,
    Uint8List table, int size, List<(int, Uint8List)> patches) {
  final head = Uint8List.fromList(patches[0].$2);
  final sections = Uint8List.fromList(patches[1].$2);
  final s = ByteData.sublistView(sections);
  // The one that starts last, wherever it stands in the table.
  var entry = 16;
  for (var i = 1; i < s.getUint32(4, Endian.little); i++) {
    final e = 16 + i * 0x40;
    if (s.getUint64(e, Endian.little) > s.getUint64(entry, Endian.little)) {
      entry = e;
    }
  }
  s
    ..setUint64(entry + 8, size - base, Endian.little)
    ..setUint32(entry + 20, table.length, Endian.little);
  sections.setAll(entry + 32, sha256.convert(table).bytes);
  final h = ByteData.sublistView(head);
  final length = h.getUint64(0x38, Endian.little);
  head.setAll(
      0x40,
      sha256
          .convert(length == sections.length
              ? sections
              : [...sections, ...Uint8List(math.max(0, length - sections.length))])
          .bytes);
  h.setUint32(0x18, size ~/ 0x200 - 1, Endian.little);
  for (final (code, gigabytes) in const [
    (0xFA, 1), (0xF8, 2), (0xF0, 4), (0xE0, 8), (0xE1, 16), (0xE2, 32), //
  ]) {
    if (size <= gigabytes * 0x3B800000 || code == 0xE2) {
      head[0x0D] = code;
      break;
    }
  }
  out
    ..setPositionSync(0x100)
    ..writeFromSync(head)
    ..setPositionSync(root.$1)
    ..writeFromSync(sections);
}

final _notInNames = RegExp(r'[<>:"/\\|?*\x00-\x1f]');

/// A name for each of [originals], which go to the folder [into].
List<String> _tidyNames(List<_Original> originals, String path, String into) {
  final game = switchDisplayTitle(p.basename(path))
      .replaceAll(_notInNames, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final names = [
    for (final o in originals)
      switch (o.content) {
        (part: _, :final version?, :final id?) when game.isNotEmpty =>
          '$game [$id][v$version]${p.extension(o.name)}',
        _ => o.name,
      },
  ];
  bool taken(int i) {
    final name = names[i].toLowerCase();
    if (names.where((n) => n.toLowerCase() == name).length > 1) return true;
    // No file system takes more; some room is left for a name on the way.
    if (utf8.encode(name).length > 240) return true;
    final there = p.join(into, names[i]);
    // The game takes the place of the combined file.
    return File(there).existsSync() &&
        (i > 0 || romPathKey(there) != romPathKey(path));
  }

  // A name that is given back can be one that another file was to get.
  for (var clash = [-1]; clash.isNotEmpty;) {
    clash = [
      for (final (i, o) in originals.indexed)
        if (names[i] != o.name && taken(i)) i,
    ];
    for (final i in clash) {
      names[i] = originals[i].name;
    }
  }
  return names;
}

SwitchOutcome _split(
    String path, String folder, String? tidyFor, bool updateOnly, _Job job) {
  final file = readSwitchFile(path);
  if (file == null || !file.isCombined) throw BrokenSwitchFile();
  final originals = [
    for (final o in _Original.read(file, _unused))
      if (!updateOnly || o.content.part == TitlePart.update) o,
  ];
  job.total = originals.fold(0, (s, o) => s + o.size);
  final names = tidyFor == null
      ? [for (final o in originals) o.name]
      : _tidyNames(originals, path, tidyFor);
  if ({for (final n in names) n.toLowerCase()}.length != names.length ||
      names.any((n) => n.isEmpty || n == '.' || n == '..')) {
    throw BrokenSwitchFile();
  }
  for (final (i, o) in originals.indexed) {
    final out = File(p.join(folder, names[i])).openSync(mode: FileMode.write);
    try {
      if (_sum(o, job, out.writeFromSync) != o.md5) {
        return SwitchOutcome.mismatch;
      }
      out.flushSync();
    } finally {
      out.closeSync();
    }
  }
  job.port.send(names);
  return SwitchOutcome.done;
}
