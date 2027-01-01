import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show AesCtr;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/space_finder.dart';
import 'package:rarm/services/storage_scanner.dart';
import 'package:rarm/services/switch_files.dart';
import 'package:rarm/services/switch_grouping.dart';
import 'package:rarm/services/switch_keys.dart';
import 'package:rarm/services/switch_sets.dart';

import 'support/switch_image.dart';

// Made-up keys, and files encrypted with them. The offsets are written out here
// as the documentation has them, not taken from the reader.

Uint8List _made(int seed, [int length = 16]) =>
    Uint8List.fromList([for (var i = 0; i < length; i++) (i * 37 + seed) & 0xFF]);
final _headerKey = _made(1, 32), _areaKey = _made(2), _titleKek = _made(3);
final _contentKey = _made(4), _titleKey = _made(5);

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
Uint8List _bytes(String hex) => Uint8List.fromList([
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);

String _keyFile({Uint8List? header, String area = '0a'}) => '''
; made up
header_key = ${_hex(header ?? _headerKey)}
key_area_key_application_$area = ${_hex(_areaKey)}
titlekek_0a = ${_hex(_titleKek)}
''';

Uint8List _encrypt(Uint8List key, List<int> data) => Uint8List.fromList([
      for (var i = 0; i < data.length; i += 16)
        ...() {
          final out = Uint8List(16);
          AesCtr(key, Uint8List.fromList(data.sublist(i, i + 16))).process(out);
          return out;
        }(),
    ]);

Uint8List _encryptSector(Uint8List data, int sector) {
  var t = _encrypt(_headerKey.sublist(16), [...List.filled(15, 0), sector]);
  final out = BytesBuilder();
  for (var i = 0; i < data.length; i += 16) {
    Uint8List mask(List<int> b) =>
        Uint8List.fromList([for (var j = 0; j < 16; j++) b[j] ^ t[j]]);
    out.add(mask(_encrypt(
        _headerKey.sublist(0, 16), mask(data.sublist(i, i + 16)))));
    // Times x, the lowest byte first.
    var n = BigInt.zero;
    for (final b in t.reversed) {
      n = n << 8 | BigInt.from(b);
    }
    n <<= 1;
    if (n.bitLength > 128) n ^= (BigInt.one << 128) | BigInt.from(0x87);
    t = Uint8List.fromList(
        [for (var j = 0; j < 16; j++) (n >> (8 * j)).toUnsigned(8).toInt()]);
  }
  return out.takeBytes();
}

/// A content file of [type] with one section. [layout] says where in it things
/// are, by their place in the section's header.
Uint8List _nca(int type, List<int> section, Map<int, int> layout,
    {String? rights}) {
  final h = Uint8List(0xC00), d = ByteData.sublistView(h);
  h
    ..setAll(0x200, 'NCA3'.codeUnits)
    ..[0x205] = type
    ..[0x206] = 2
    ..[0x220] = 0x0B
    ..setAll(0x300, _encrypt(_areaKey,
        [..._made(90), ..._made(91), ..._contentKey, ..._made(92)]))
    ..[0x402] = type == 1 ? 1 : 0
    ..[0x403] = type == 1 ? 2 : 3
    ..[0x404] = 3;
  if (rights != null) h.setAll(0x230, _bytes(rights));
  d
    ..setUint16(0x400, 2, Endian.little)
    ..setUint32(0x240, 0xC00 ~/ 0x200, Endian.little)
    ..setUint32(0x244, (0xC00 + section.length + 0x1FF) ~/ 0x200, Endian.little)
    ..setUint32(0x540, 0x01020304, Endian.little) // generation
    ..setUint32(0x544, 0x0A0B0C0D, Endian.little); // secure value
  layout.forEach((at, value) => d.setUint64(0x400 + at, value, Endian.little));
  final counter = _bytes('0a0b0c0d01020304' '00000000000000c0');
  final body = Uint8List.fromList(section);
  AesCtr(rights == null ? _contentKey : _titleKey, counter).process(body);
  return Uint8List.fromList([
    for (var s = 0; s < 6; s++)
      ..._encryptSector(h.sublist(s * 0x200, (s + 1) * 0x200), s),
    ...body,
  ]);
}

Uint8List _meta(String id, int version, int type, String control) {
  final d = ByteData(0x20 + 0x10 + 2 * 0x38), b = d.buffer.asUint8List();
  b
    ..setAll(0, _bytes(id).reversed)
    ..[0xC] = type
    ..[0x30 + 0x36] = 1 // the program comes first
    ..setAll(0x68 + 0x20, _bytes(control))
    ..[0x68 + 0x36] = 3;
  d
    ..setUint32(8, version, Endian.little)
    ..setUint16(0xE, 0x10, Endian.little)
    ..setUint16(0x10, 2, Endian.little);
  return _nca(1, [...Uint8List(0x200), ...nsp({'Made.cnmt': b})], {0x40: 0x200});
}

Uint8List _control(String name, {String? rights, bool packed = false}) {
  final names = Uint8List(0x3000)
    // Nothing in the first language.
    ..setAll(0x300, utf8.encode(name));
  final nacp = Uint8List(0x4000)..setAll(0, names);
  if (packed) {
    final small = ZLibEncoder(raw: true).convert(names);
    nacp
      ..fillRange(0, 0x3000, 0)
      ..setAll(0, [small.length & 0xFF, small.length >> 8, ...small])
      ..[0x3215] = 1;
  }
  final table = BytesBuilder();
  for (final (file, at) in [('icon.dat', 0), ('control.nacp', 0x10)]) {
    final d = ByteData(0x20)
      ..setUint64(8, at, Endian.little)
      ..setUint64(0x10, at == 0 ? 0x10 : 0x4000, Endian.little)
      ..setUint32(0x1C, file.length, Endian.little);
    table
      ..add(d.buffer.asUint8List())
      ..add(file.codeUnits);
  }
  final files = table.takeBytes();
  final root = ByteData(0x50)
    ..setUint64(0, 0x50, Endian.little)
    ..setUint64(0x38, 0x50, Endian.little)
    ..setUint64(0x40, files.length, Endian.little)
    ..setUint64(0x48, 0x200, Endian.little);
  return _nca(2, [
    ...Uint8List(0x400),
    ...root.buffer.asUint8List(),
    ...files,
    ...Uint8List(0x200 - 0x50 - files.length + 0x10),
    ...nacp,
  ], {0x90: 0x400}, rights: rights);
}

Map<String, List<int>> _title(int seed, String id, int version, int type,
    {bool ticket = false, bool packed = false}) {
  final control = _hex(_made(seed));
  final rights = '${id.toLowerCase()}000000000000000b';
  return {
    '$control.nca': _control('Made Up ${'I' * seed}',
        rights: ticket ? rights : null, packed: packed),
    '${_hex(_made(seed + 100))}.cnmt.nca': _meta(id, version, type, control),
    if (ticket)
      '$rights.tik': Uint8List(0x2C0)
        ..setAll(0x180, _encrypt(_titleKek, _titleKey)),
  };
}

void main() {
  const id = '0100AAA0BBBC4000', up = '0100AAA0BBBC4800', dlc = '0100AAA0BBBC5001';
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('keys'));
  tearDown(() => dir.deleteSync(recursive: true));

  File put(String name, List<int> bytes) =>
      File(p.join(dir.path, name))..writeAsBytesSync(bytes);
  SwitchKeys? keys([String? text]) =>
      SwitchKeys.read(put('made.keys', utf8.encode(text ?? _keyFile())).path);

  test('AES, as FIPS 197 and IEEE 1619 have it', () {
    expect(
        _hex(aesDecrypt(_bytes('000102030405060708090a0b0c0d0e0f'),
            _bytes('69c4e0d86a7b0430d8cdb78070b4c55a'))),
        '00112233445566778899aabbccddeeff');
    expect(
        aesXtsDecrypt(
            Uint8List(32),
            _bytes('917cf69ebd68b2ec9b9fe9a3eadda692'
                'cd43d2f59598ed858c02c2652fbf922e'),
            Uint8List(16)),
        Uint8List(32));
    expect(
        _hex(aesXtsDecrypt(
            _bytes('${'11' * 16}${'22' * 16}'),
            _bytes('c454185e6a16936e39334038acef838b'
                'fb186fff7480adc4289382ecd6d394f0'),
            _bytes('3333333333${'00' * 11}'))),
        '44' * 32);
  });

  test('a key file with anything in it', () {
    final file = put('a.nsp', nsp(_title(1, id, 0, 0x80)));
    List<SwitchTitle>? read(String text) => switch (keys(text)) {
          final k? => readSwitchTitles(readSwitchFile(file.path)!, k),
          null => null,
        };
    expect(
        read('\uFEFF# mine\r\n\r\nnot a key\r\nheader_key=nonsense\r\n'
            '${_keyFile().toUpperCase().replaceAll('\n', ' # x\r\n')}'),
        hasLength(1));
    expect(read('header_key = 00'), isNull);
    expect(read(''), isNull);
    expect(read('header_key = ${_hex(_headerKey)}'), isEmpty);
    expect(SwitchKeys.read(p.join(dir.path, 'none')), isNull);
  });

  for (final (kind, make) in [('nsp', nsp), ('xci', xci)]) {
    test('reads the titles in a $kind', () {
      final file = put('a.$kind', make({
        ..._title(3, dlc, 0, 0x82),
        ..._title(2, up, 65536, 0x81, ticket: true),
        ..._title(1, id, 0, 0x80, packed: true),
      }));
      expect(readSwitchTitles(readSwitchFile(file.path)!, keys()!), [
        (id: id, version: 0, part: TitlePart.base, name: 'Made Up I'),
        (id: up, version: 65536, part: TitlePart.update, name: 'Made Up II'),
        (id: dlc, version: 0, part: TitlePart.dlc, name: 'Made Up III'),
      ]);
    });
  }

  test('what else is in the file of a game', () async {
    final keysPath = put('my.keys', Uint8List.fromList(_keyFile().codeUnits)).path;
    final whole = put('Sample Game.xci', xci({
      ..._title(1, id, 0, 0x80),
      ..._title(2, up, 131072, 0x81, ticket: true),
      ..._title(3, dlc, 0, 0x82),
    })).path;
    expect(await switchHolds(whole, keysPath: keysPath),
        (update: true, version: 'v2', dlc: 1, unknown: 0));
    // Only the update has a ticket, which says what it is without keys.
    expect(await switchHolds(whole),
        (update: true, version: null, dlc: 0, unknown: 1));
    expect(await switchHolds(put('One.xci', xci(_title(1, id, 0, 0x80))).path),
        (update: false, version: null, dlc: 0, unknown: 0));
    final two = put('Two.nsp', nsp({
      ..._title(1, id, 0, 0x80),
      ..._title(2, '0100DDD0EEEF2000', 0, 0x80),
    })).path;
    expect(await switchHolds(two, keysPath: keysPath), isNull);
    expect(await switchHolds(put('Not.xci', nsp(title(1))).path), isNull);
  });

  test('with keys the names of the files do not matter', () async {
    put('Sample Game.nsp', nsp(_title(1, id, 0, 0x80)));
    put('What [0100DDD0EEEF2000][v9].nsp', nsp(_title(2, up, 131072, 0x81)));
    final old = put('Else.nsp', nsp(_title(4, up, 65536, 0x81)));
    Future<List<SpaceAdvice>> find(SwitchKeys? keys) => findSpace((
          {dir.path: -1},
          const StorageFilter({}, {}, {'nsp'}),
          cleanUp: false
        ), keys: keys);

    final [combine, olds] = await find(keys());
    expect((combine.action, olds.action),
        (SpaceAction.combine, SpaceAction.oldUpdates));
    final item = combine.items.single;
    expect([for (final s in item.parts) s.content], [
      (part: TitlePart.base, version: 0, id: id),
      (part: TitlePart.update, version: 131072, id: up),
    ]);
    expect(olds.items.single.files, [old.path]);
    final page = await switchOverview([...item.files, old.path], keys: keys());
    expect(page.item!.files, item.files);

    // What was read is kept in the combined file, so no keys are needed here.
    final made = p.join(Directory(p.join(dir.path, 'out')).path, 'Sample Game.nsp');
    Directory(p.dirname(made)).createSync();
    expect(await combineSwitch(item.parts, made), SwitchOutcome.done);
    final back = Directory(p.join(dir.path, 'back'))..createSync();
    expect((await splitSwitch(made, back.path, tidyFor: back.path)).$2,
        ['Sample Game [$id][v0].nsp', 'Sample Game [$up][v131072].nsp']);
    for (final d in [back.path, p.dirname(made)]) {
      Directory(d).deleteSync(recursive: true);
    }

    // Wrong or too old: as if there were none.
    for (final k in [
      null,
      keys(_keyFile(header: _made(50, 32))),
      keys(_keyFile(area: '09')),
    ]) {
      expect(await find(k), isEmpty);
    }
  });
}
