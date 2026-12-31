import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/services/disc_grouping.dart';
import 'package:rarm/services/n3ds_files.dart';
import 'package:rarm/services/title_parts.dart';

const _game = 0x00040000, _update = 0x0004000E, _dlc = 0x0004008C;

/// The game data inside a file: its header, and assets that start with [data].
Uint8List _ncch({required bool flagged, String data = 'IVFC'}) {
  final b = ByteData(0x400);
  final bytes = b.buffer.asUint8List();
  bytes.setAll(0x100, 'NCCH'.codeUnits);
  b.setUint8(0x18F, flagged ? 4 : 0);
  b.setUint32(0x1B0, 1, Endian.little);
  bytes.setAll(0x200, data.codeUnits);
  return bytes;
}

Uint8List _cci(int low, Uint8List game) {
  final b = ByteData(0x200);
  b.buffer.asUint8List().setAll(0x100, 'NCSD'.codeUnits);
  b.setUint32(0x108, low, Endian.little);
  b.setUint32(0x10C, _game, Endian.little);
  b.setUint32(0x120, 1, Endian.little);
  return (BytesBuilder()..add(b.buffer.asUint8List())..add(game)).toBytes();
}

Uint8List _cia(int high, int low, int version, Uint8List content,
    {bool encrypted = false}) {
  const tmdSize = 0x140 + 0x9C4 + 0x30;
  final h = ByteData(0x2040);
  h.setUint32(0, 0x2020, Endian.little);
  h.setUint32(8, 10, Endian.little); // both end up as 64
  h.setUint32(12, 64, Endian.little);
  h.setUint32(16, tmdSize, Endian.little);
  final tmd = ByteData((tmdSize + 63) & ~63);
  tmd.setUint32(0, 0x10004);
  tmd.setUint32(0x140 + 0x4C, high);
  tmd.setUint32(0x140 + 0x50, low);
  tmd.setUint16(0x140 + 0x9C, version);
  tmd.setUint16(0x140 + 0x9C4 + 6, encrypted ? 1 : 0);
  return (BytesBuilder()
        ..add(h.buffer.asUint8List())
        ..add(Uint8List(128))
        ..add(tmd.buffer.asUint8List())
        ..add(content))
      .toBytes();
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('n3ds'));
  tearDown(() {
    clearN3dsFiles();
    dir.deleteSync(recursive: true);
  });

  String put(String name, List<int> bytes) {
    final f = File(p.join(dir.path, name))..createSync(recursive: true);
    f.writeAsBytesSync(bytes);
    return f.path;
  }

  Future<N3dsFile?> read(String name, List<int> bytes) async {
    final path = put(name, bytes);
    await readN3dsFiles([path], Directory(p.join(dir.path, 'data')));
    return n3dsFile(path);
  }

  test('reads a cartridge image', () async {
    final f = (await read('a.3ds', _cci(0xABC00, _ncch(flagged: true))))!;
    expect(f.titleId, '00040000000ABC00');
    expect(f.part, TitlePart.base);
    expect(f.content, N3dsContent.readable);
  });

  test('tells a wrong label from real encryption', () async {
    final wrong = await read('a.cci', _cci(1, _ncch(flagged: false)));
    expect(wrong!.content, N3dsContent.mislabelled);
    final locked =
        await read('b.cci', _cci(1, _ncch(flagged: false, data: '....')));
    expect(locked!.content, N3dsContent.encrypted);
  });

  test('reads packages', () async {
    final ok = _ncch(flagged: true);
    final update = (await read('u.cia', _cia(_update, 0xABC00, 2080, ok)))!;
    expect(update.titleId, '0004000E000ABC00');
    expect((update.part, update.version), (TitlePart.update, 2080));
    expect(update.content, N3dsContent.readable);
    expect((await read('d.cia', _cia(_dlc, 0xABC00, 0, ok)))!.part,
        TitlePart.dlc);
    final locked = await read(
        'e.cia', _cia(_game, 0xABC00, 0, Uint8List(0x400), encrypted: true));
    expect(locked!.content, N3dsContent.encrypted);
  });

  test('a file that is something else is left alone', () async {
    expect(await read('short.cia', [1, 2, 3]), isNull);
    expect(await read('zeros.cci', Uint8List(0x1000)), isNull);
  });

  test('remembers headers, and reads a changed file again', () async {
    final data = Directory(p.join(dir.path, 'data'));
    final path = put('a.cci', _cci(1, _ncch(flagged: false)));
    expect(await readN3dsFiles([path], data), true);
    expect(await readN3dsFiles([path], data), false);

    clearN3dsFiles();
    expect(await readN3dsFiles([path], data), true, reason: 'from the cache');
    expect(n3dsFile(path)!.content, N3dsContent.mislabelled);

    put('a.cci', _cci(1, _ncch(flagged: true)));
    File(path).setLastModifiedSync(DateTime(2020));
    expect(await readN3dsFiles([path], data), true);
    expect(n3dsFile(path)!.content, N3dsContent.readable);
  });

  test('sees a decrypted file even when its size and date stayed', () async {
    final data = Directory(p.join(dir.path, 'data'));
    final path = put('a.cci', _cci(1, _ncch(flagged: false, data: '....')));
    final date = DateTime(2020);
    File(path).setLastModifiedSync(date);
    await readN3dsFiles([path], data);
    expect(n3dsFile(path)!.content, N3dsContent.encrypted);
    expect(await readN3dsFiles([path], data), false, reason: 'no news');

    put('a.cci', _cci(1, _ncch(flagged: true)));
    File(path).setLastModifiedSync(date);
    expect(await readN3dsFiles([path], data), true);
    expect(n3dsFile(path)!.content, N3dsContent.readable);
  });

  group('one game', () {
    // Path, title id, version and content.
    const parts = [
      ('/3ds/Sample Quest DLC.cia', '0004008C00000100', 0, true),
      ('/3ds/Sample Quest (Europe).cia', '0004000000000100', 0, false),
      ('/3ds/Updates/SQ Updaste v1.2.cia', '0004000E00000100', 2080, true),
      ('/3ds/Other Game.cci', '0004000000000200', 0, true),
      ('/3ds/Sample Quest (USA).cci', '0004000000000100', 0, true),
      ('/3ds/Updates/SQ Update v1.1.cia', '0004000E00000100', 1040, true),
      ('/3ds/Sample Quest Demo.cia', '0004000200000100', 0, true),
    ];
    final files = [
      for (final (path, _, _, _) in parts)
        RomResult(filePath: path, fileName: p.basename(path)),
    ];
    setUp(() {
      for (final (path, id, version, readable) in parts) {
        seedN3dsFile(
            path,
            N3dsFile(
              titleId: id,
              version: version,
              content:
                  readable ? N3dsContent.readable : N3dsContent.encrypted,
            ));
      }
    });

    test('is one entry, whatever its files are called', () {
      final groups = groupDiscs(files);
      expect([for (final g in groups) g.discs.length], [5, 1, 1]);
      expect(gameCount([for (final f in files) f.filePath]), 3);
      final paths = [for (final d in groups.first.discs) d.filePath];
      expect(titlePartLabels(paths),
          ['Base .cci', 'Base .cia', 'Update 1.1', 'Update 1.2', 'DLC']);
      expect(titleName(paths), 'Sample Quest');
    });

    test('Play gets the file that starts', () {
      expect(groupDiscs(files).first.representative, files[4]);
    });

    test('files not read yet stay apart', () {
      clearN3dsFiles();
      expect(groupDiscs(files).length, files.length);
    });
  });
}
