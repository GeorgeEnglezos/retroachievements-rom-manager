import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show AesCtr;
import 'package:shared_preferences/shared_preferences.dart';

import 'pref_keys.dart';
import 'switch_files.dart';
import 'switch_grouping.dart' show TitlePart;

/// What a Switch file says about the titles in it, read with the keys of the
/// user's own console. Only headers and tables are decrypted, in memory. A key
/// is never written anywhere, nor is it part of any message.

/// The keys file the user chose, or null. It can have been moved since.
Future<String?> switchKeysPath() async =>
    (await SharedPreferences.getInstance()).getString(PrefKeys.switchKeysPath);

/// Remembers where the keys file is, or forgets it for null. False when the one
/// at [path] has no usable keys.
Future<bool> chooseSwitchKeys(String? path) async {
  final prefs = await SharedPreferences.getInstance();
  if (path == null) return prefs.remove(PrefKeys.switchKeysPath);
  if (SwitchKeys.read(path) == null) return false;
  return prefs.setString(PrefKeys.switchKeysPath, path);
}

/// The keys in a text file of `name = hex` lines.
class SwitchKeys {
  final Map<String, Uint8List> _keys;
  const SwitchKeys._(this._keys);

  static final _line =
      RegExp(r'^\s*([a-z0-9_]+)\s*=\s*((?:[0-9a-f]{2})+)\s*(?:[#;].*)?$');

  /// Null when the file at [path] can't be read, or has no key for the headers,
  /// without which the others are of no use.
  static SwitchKeys? read(String path) {
    final List<String> lines;
    try {
      final file = File(path);
      // Nothing with keys in it comes near this.
      if (file.lengthSync() > 1 << 20) return null;
      lines = const LineSplitter().convert(
          utf8.decode(file.readAsBytesSync(), allowMalformed: true));
    } on FileSystemException {
      return null;
    }
    final keys = SwitchKeys._({
      for (final line in lines)
        if (_line.firstMatch(line.toLowerCase()) case final m?)
          m[1]!: Uint8List.fromList([
            for (var i = 0; i < m[2]!.length; i += 2)
              int.parse(m[2]!.substring(i, i + 2), radix: 16),
          ]),
    });
    return keys._get('header_key', 32) == null ? null : keys;
  }

  Uint8List? _get(String name, [int length = 16]) {
    final key = _keys[name];
    return key?.length == length ? key : null;
  }

  /// The one of [name] for a [generation] as a content file counts it, where 0
  /// and 1 are both the first.
  Uint8List? _of(String name, int generation) => _get('${name}_'
      '${(generation < 2 ? 0 : generation - 1).toRadixString(16).padLeft(2, '0')}');
}

/// [name] is the official one. DLC has none.
typedef SwitchTitle = ({String id, int version, TitlePart part, String? name});

/// The titles in [file] that can be read with [keys], the game first. One that
/// can't be is missing, as it is when the keys are wrong or too old.
List<SwitchTitle> readSwitchTitles(SwitchFile file, SwitchKeys keys) {
  final out = <SwitchTitle>[];
  try {
    final f = File(file.path).openSync();
    try {
      final reader = _Reader(file, keys, (at, n) => readSwitchBytes(f, at, n));
      for (final e in file.entries) {
        if (!e.name.toLowerCase().endsWith('.cnmt.nca')) continue;
        try {
          if (reader.title(e) case final title?) out.add(title);
        } on BrokenSwitchFile {
          // Not readable with these keys.
        }
      }
    } finally {
      f.closeSync();
    }
  } on FileSystemException {
    // Gone, or in use.
  }
  return out..sort((a, b) => a.part.index - b.part.index);
}

const _metaContent = 1, _controlContent = 2;

class _Reader {
  final SwitchFile file;
  final SwitchKeys keys;
  final SwitchRead read;
  const _Reader(this.file, this.keys, this.read);

  SwitchTitle? title(SwitchEntry e) {
    final nca = _open(e, _metaContent);
    if (nca == null) return null;
    final (section, header) = nca;
    final (files, _) =
        switchTable(section, _long(header, 0x40), 'PFS0', 0x18);
    final meta =
        files.where((f) => f.name.toLowerCase().endsWith('.cnmt')).firstOrNull;
    if (meta == null) return null;
    final h = section(meta.at, 0x20);
    final d = ByteData.sublistView(h);
    final part = switch (h[0xC]) {
      0x80 => TitlePart.base,
      0x81 => TitlePart.update,
      0x82 => TitlePart.dlc,
      _ => null,
    };
    if (part == null) return null;
    String? name;
    try {
      // The list of its files follows a header whose size depends on the kind.
      final list = section(meta.at + 0x20 + d.getUint16(0xE, Endian.little),
          d.getUint16(0x10, Endian.little) * 0x38);
      for (var i = 0; i < list.length && name == null; i += 0x38) {
        if (list[i + 0x36] == 3) name = _name(_hex(list, i + 0x20, 16));
      }
    } on BrokenSwitchFile {
      // The rest is known without it.
    }
    return (
      id: _hex(Uint8List.fromList(h.sublist(0, 8).reversed.toList()), 0, 8)
          .toUpperCase(),
      version: d.getUint32(8, Endian.little),
      part: part,
      name: name,
    );
  }

  SwitchEntry? _entry(String name) =>
      file.entries.where((e) => e.name.toLowerCase() == name).firstOrNull;

  /// The first section of the content file [e], decrypted as it is read, and
  /// that section's header. Null when it isn't readable, or not of [kind].
  (SwitchRead, Uint8List)? _open(SwitchEntry e, int kind) {
    if (e.size < 0xC00) return null;
    // Two blocks: the header without its signatures, and the section's.
    final h = read(e.at + 0x200, 0x400);
    final key = keys._get('header_key', 32)!;
    for (final sector in [1, 2]) {
      final tweak = Uint8List(16)..[15] = sector;
      h.setAll((sector - 1) * 0x200,
          aesXtsDecrypt(key, h.sublist((sector - 1) * 0x200, sector * 0x200), tweak));
    }
    if (latin1.decode(h.sublist(0, 4)) != 'NCA3' || h[5] != kind) return null;
    final header = h.sublist(0x200);
    final Uint8List? content;
    switch (header[4]) {
      case 1:
        content = null;
      case 3:
        content = _contentKey(h);
        if (content == null) return null;
      default:
        return null;
    }
    final start =
        ByteData.sublistView(h).getUint32(0x40, Endian.little) * 0x200;
    return (
      (at, length) {
        if (at < 0 || length < 0 || length > 1 << 22 || start + at + length > e.size) {
          throw BrokenSwitchFile();
        }
        final from = start + at, skip = from % 16;
        final bytes = read(e.at + from - skip, skip + length);
        if (content != null) {
          final counter = Uint8List(16)
            ..setAll(0, header.sublist(0x140, 0x148).reversed);
          ByteData.sublistView(counter).setUint64(8, from ~/ 16);
          AesCtr(content, counter).process(bytes);
        }
        return Uint8List.sublistView(bytes, skip);
      },
      header,
    );
  }

  /// The key for the sections of the content file with the header [h].
  Uint8List? _contentKey(Uint8List h) {
    final generation = h[6] > h[0x20] ? h[6] : h[0x20];
    final rights = _hex(h, 0x30, 16);
    if (rights == '0' * 32) {
      final area = switch (h[7]) {
        0 => 'application',
        1 => 'ocean',
        2 => 'system',
        _ => '',
      };
      final key = keys._of('key_area_key_$area', generation);
      return key == null ? null : aesDecrypt(key, h.sublist(0x120, 0x130));
    }
    final ticket = _entry('$rights.tik');
    final key = keys._of('titlekek', generation);
    if (ticket == null || key == null || ticket.size < 0x2C0) return null;
    final t = read(ticket.at, 0x2C0);
    // One that is for a single console has its key in another form.
    return t[0x281] == 0 ? aesDecrypt(key, t.sublist(0x180, 0x190)) : null;
  }

  /// The title in the content file [id].
  String? _name(String id) {
    final e = _entry('$id.nca');
    final nca = e == null ? null : _open(e, _controlContent);
    if (nca == null) return null;
    final (section, header) = nca;
    final root = _long(header, 0x90);
    final h = section(root, 0x50);
    if (_long(h, 0) != 0x50) return null;
    final table = section(root + _long(h, 0x38), _long(h, 0x40));
    final d = ByteData.sublistView(table);
    for (var at = 0; at + 0x20 <= table.length;) {
      final end = at + 0x20 + d.getUint32(at + 0x1C, Endian.little);
      if (end > table.length) return null;
      if (latin1.decode(table.sublist(at + 0x20, end)) == 'control.nacp') {
        return _firstName(
            section(root + _long(h, 0x48) + _long(table, at + 8), 0x4000));
      }
      at = (end + 3) & ~3;
    }
    return null;
  }

  /// The first name there is, one per language, American English before others.
  static String? _firstName(Uint8List control) {
    List<int> names = Uint8List.sublistView(control, 0, 0x3000);
    if (control[0x3215] == 1) {
      final length = names[0] | names[1] << 8;
      if (length > names.length - 2) return null;
      try {
        names = ZLibDecoder(raw: true).convert(names.sublist(2, 2 + length));
      } on FormatException {
        return null;
      }
    }
    for (var at = 0; at + 0x300 <= names.length; at += 0x300) {
      final name = utf8
          .decode(names.sublist(at, at + 0x200).takeWhile((b) => b != 0).toList(),
              allowMalformed: true)
          .trim();
      if (name.isNotEmpty) return name;
    }
    return null;
  }
}

int _long(Uint8List bytes, int at) =>
    ByteData.sublistView(bytes).getUint64(at, Endian.little);

String _hex(Uint8List bytes, int at, int length) => [
      for (final b in bytes.sublist(at, at + length))
        b.toRadixString(16).padLeft(2, '0'),
    ].join();

// -- AES-128. `archive` has the cipher forwards only.

int _times(int a, int b) {
  var out = 0;
  for (; b > 0; b >>= 1) {
    if (b & 1 != 0) out ^= a;
    a = a << 1 ^ (a & 0x80 != 0 ? 0x11B : 0);
  }
  return out;
}

final _box = () {
  final box = Uint8List(256)..[0] = 0x63;
  // p goes through every number, and q is always what p has to be multiplied
  // with to get 1.
  var p = 1, q = 1;
  do {
    p = _times(p, 3);
    q = _times(q, 0xF6);
    final twice = q << 8 | q;
    box[p] = 0x63 ^ q ^ twice >> 7 ^ twice >> 6 ^ twice >> 5 ^ twice >> 4;
  } while (p != 1);
  return box;
}();

final _boxBack = () {
  final back = Uint8List(256);
  for (var i = 0; i < 256; i++) {
    back[_box[i]] = i;
  }
  return back;
}();

final _mix = [
  for (final n in [14, 11, 13, 9])
    Uint8List.fromList([for (var i = 0; i < 256; i++) _times(i, n)]),
];

/// Decrypts every 16 bytes of [data] on their own.
Uint8List aesDecrypt(Uint8List key, Uint8List data) {
  final keys = Uint8List(176)..setAll(0, key);
  for (var i = 16, round = 1; i < 176; i += 4) {
    var word = keys.sublist(i - 4, i);
    if (i % 16 == 0) {
      word = Uint8List.fromList([
        _box[word[1]] ^ round, _box[word[2]], _box[word[3]], _box[word[0]], //
      ]);
      round = _times(round, 2);
    }
    for (var j = 0; j < 4; j++) {
      keys[i + j] = keys[i + j - 16] ^ word[j];
    }
  }
  final out = Uint8List(data.length);
  final a = Uint8List(16), b = Uint8List(16);
  final [by14, by11, by13, by9] = _mix;
  for (var at = 0; at < data.length; at += 16) {
    for (var i = 0; i < 16; i++) {
      a[i] = data[at + i] ^ keys[160 + i];
    }
    for (var round = 9; round >= 0; round--) {
      for (var i = 0; i < 16; i++) {
        // Each row moves as many columns as it is down.
        b[(i + 4 * (i % 4)) % 16] = _boxBack[a[i]];
      }
      for (var i = 0; i < 16; i++) {
        a[i] = b[i] ^ keys[round * 16 + i];
      }
      if (round == 0) break;
      for (var c = 0; c < 16; c += 4) {
        final w = a[c], x = a[c + 1], y = a[c + 2], z = a[c + 3];
        a[c] = by14[w] ^ by11[x] ^ by13[y] ^ by9[z];
        a[c + 1] = by9[w] ^ by14[x] ^ by11[y] ^ by13[z];
        a[c + 2] = by13[w] ^ by9[x] ^ by14[y] ^ by11[z];
        a[c + 3] = by11[w] ^ by13[x] ^ by9[y] ^ by14[z];
      }
    }
    out.setAll(at, a);
  }
  return out;
}

/// Decrypts one sector, which [tweak] numbers. [key] is two: one for the data,
/// one for the number.
Uint8List aesXtsDecrypt(Uint8List key, Uint8List data, Uint8List tweak) {
  final t = Uint8List(16);
  // What it adds to nothing is the encrypted number.
  AesCtr(key.sublist(16), tweak).process(t);
  final mask = Uint8List(data.length);
  for (var at = 0; at < data.length; at += 16) {
    mask.setAll(at, t);
    var carry = 0;
    for (var i = 0; i < 16; i++) {
      final next = t[i] >> 7;
      t[i] = t[i] << 1 | carry;
      carry = next;
    }
    if (carry == 1) t[0] ^= 0x87;
  }
  Uint8List masked(Uint8List bytes) => Uint8List.fromList(
      [for (var i = 0; i < bytes.length; i++) bytes[i] ^ mask[i]]);
  return masked(aesDecrypt(key.sublist(0, 16), masked(data)));
}
