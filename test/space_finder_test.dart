import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/space_finder.dart';
import 'package:rarm/services/storage_scanner.dart';

import 'support/n3ds_image.dart';

const _filter = StorageFilter({}, {}, {
  'cue', 'gdi', 'bin', 'raw', 'iso', 'gcm', 'chd', 'rvz', '3ds', 'cci', 'm3u', //
});

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('space'));
  tearDown(() => root.deleteSync(recursive: true));

  void put(String name, Object content) {
    final f = File(p.join(root.path, name))..createSync(recursive: true);
    content is String
        ? f.writeAsStringSync(content)
        : f.writeAsBytesSync(content as List<int>);
  }

  Future<List<SpaceAdvice>> find(int consoleId) =>
      findSpace(({root.path: consoleId}, _filter, cleanUp: true));

  List<String> names(SpaceItem i) => [for (final f in i.files) p.basename(f)];

  test('3DS: what can be cut, what can be fixed, what is left out', () async {
    put('cut.cci', n3dsImage());
    put('saves.cci', n3dsImage(savesThere: true));
    put('locked.cci', n3dsImage(flagged: false, readable: false));
    put('wrong.3ds', n3dsImage(flagged: false));
    put('done.cci', n3dsImage(filler: const []));
    put('data.cci', n3dsImage(filler: List.filled(0x800, 7)));
    put('broken.cci', [1, 2, 3]);

    final [trim, fix] = await find(62);

    expect(trim.action, SpaceAction.trim);
    expect(trim.items.map((i) => p.basename(i.path)), ['cut.cci', 'wrong.3ds']);
    expect(trim.saving, 0x1000);
    expect(trim.leftOut, {LeftOut.keepsSave: 1, LeftOut.encrypted: 1});
    expect(fix.action, SpaceAction.fixMark);
    expect(fix.items.map((i) => p.basename(i.path)), ['wrong.3ds']);
    expect(fix.saving, 0);
  });

  test('a sheet stands for the tracks it names, and no others', () async {
    put('Moon Quest.cue',
        'FILE "Moon Quest (Track 1).bin" BINARY\r\n  TRACK 01 MODE2/2352\r\n'
        'FILE "moon quest (track 2).bin" BINARY\r\n');
    put('Moon Quest (Track 1).bin', List.filled(100, 0));
    put(Platform.isLinux ? 'moon quest (track 2).bin' : 'Moon Quest (Track 2).bin',
        List.filled(50, 0));
    put('Stray.bin', List.filled(900, 0));
    put('Plain.iso', List.filled(20, 0));

    final [chd] = await find(12);

    expect(chd.action, SpaceAction.toChd);
    expect(chd.items.map((i) => i.files.length), [3, 1]);
    expect(names(chd.items.first).first, 'Moon Quest.cue');
    expect(chd.items.any((i) => names(i).contains('Stray.bin')), isFalse);
  });

  test('a .gdi and a .cue for the same tracks are one game', () async {
    put('disc.gdi', '2\n1 0 4 2352 track01.bin 0\n2 450 0 2352 "track 02.raw" 0\n');
    put('disc.cue', 'FILE "track01.bin" BINARY\nFILE "track 02.raw" BINARY\n');
    put('track01.bin', [1]);
    put('track 02.raw', [1, 2]);

    final [chd] = await find(40);

    expect(names(chd.items.single),
        ['disc.gdi', 'track01.bin', 'track 02.raw', 'disc.cue']);
  });

  test('leaves out sets in a playlist, with tracks missing, or converted',
      () async {
    put('Saga (Disc 1).cue', 'FILE "Saga (Disc 1).bin" BINARY\n');
    put('Saga (Disc 1).bin', [1]);
    put('Saga.m3u', '#EXTM3U\nSaga (Disc 1).cue\n');
    put('Half.cue', 'FILE "gone.bin" BINARY\n');
    put('Twice.iso', [1]);
    put('Twice.chd', [1]);
    put('.rarm-converting/Busy.iso', [1]);
    put('Good.iso', [1]);

    final [chd] = await find(12);

    expect(names(chd.items.single), ['Good.iso']);
    expect(chd.leftOut, {
      LeftOut.inPlaylist: 1,
      LeftOut.incomplete: 1,
      LeftOut.converted: 1,
    });
  });

  test('GameCube goes to RVZ; Wii, NKit and cartridges get nothing', () async {
    put('Kart.iso', [1]);
    put('Kart 2.gcm', [1]);
    put('Kart 3.nkit.iso', [1]);

    final [rvz] = await find(16);
    expect(rvz.action, SpaceAction.toRvz);
    expect(rvz.items, hasLength(2));
    expect(await find(19), isEmpty);
    expect(await find(7), isEmpty);
  });

  test('a disc whose music would be lost is not offered', () async {
    // No sheet, a sheet RARM hides, and one with a track missing.
    put('Alone.iso', [1]);
    put('Alone 02.mp3', [1]);
    put('Hidden.iso', [1]);
    put('Hidden.cue', 'FILE "Hidden.iso" BINARY\nFILE "Hidden 02.bin" BINARY\n');
    put('Half.iso', [1]);
    put('Half.cue', 'FILE "Half.iso" BINARY\nFILE "Gone.bin" BINARY\n');
    put('Fine.iso', [1]);
    final filter = StorageFilter(
        const {}, {p.join(root.path, 'Hidden.cue').toLowerCase()},
        _filter.enabledExtensions);

    final [chd] =
        await findSpace(({root.path: 9}, filter, cleanUp: false));

    expect(chd.items.map(names), [
      ['Fine.iso'],
    ]);
    expect(chd.leftOut, {LeftOut.incomplete: 2});
  });

  test('a sheet never claims files outside the system or of another sheet',
      () async {
    final outside = File(p.join(root.parent.path, 'outside-space.bin'))
      ..writeAsBytesSync([1]);
    addTearDown(outside.deleteSync);
    put('Out.cue', 'FILE "../outside-space.bin" BINARY\n');
    put('A.cue', 'FILE "a.bin" BINARY\nFILE "shared.bin" BINARY\n');
    put('B.cue', 'FILE "b.bin" BINARY\nFILE "shared.bin" BINARY\n');
    for (final n in ['a', 'b', 'shared']) {
      put('$n.bin', [1]);
    }
    final [chd] = await find(12);
    expect(chd.items, hasLength(1));
    expect(chd.leftOut, {LeftOut.incomplete: 2});
  });

  test('the one .iso a DVD sheet names is the game', () async {
    put('Moon.cue', 'FILE "Moon.iso" BINARY\n');
    put('Moon.iso', [1]);
    final [chd] = await find(21);
    expect(names(chd.items.single), ['Moon.iso', 'Moon.cue']);
  });

  test('clears what a cut-off conversion left', () async {
    put('sub/$convertingFolder/Moon.chd', [1]);
    put('Moon.iso', [1]);
    await find(12);
    expect(Directory(p.join(root.path, 'sub', convertingFolder)).existsSync(),
        isFalse);
  });
}
