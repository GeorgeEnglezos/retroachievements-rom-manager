import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/cartridge_trim.dart';
import 'package:rarm/services/free_space.dart';
import 'package:rarm/services/space_finder.dart';
import 'package:rarm/services/storage_scanner.dart';
import 'package:rarm/services/switch_files.dart';
import 'package:rarm/services/switch_grouping.dart';
import 'package:rarm/services/switch_keys.dart';
import 'package:rarm/services/switch_sets.dart';

import 'support/switch_image.dart';

const _id = '0100AAA0BBBC4000', _up = '0100AAA0BBBC4800';
String _dlcId(int n) => '0100AAA0BBBC500$n';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('switch'));
  tearDown(() => dir.deleteSync(recursive: true));

  File put(String name, List<int> bytes) =>
      File(p.normalize(p.join(dir.path, name)))
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);

  (List<SpaceItem>, Map<LeftOut, int>, List<SpaceItem>) all([SwitchKeys? keys]) =>
      switchSets({
        for (final f in dir.listSync(recursive: true).whereType<File>())
          f.path: f.lengthSync(),
      }, keys: keys);
  (List<SpaceItem>, Map<LeftOut, int>) sets() {
    final (items, leftOut, _) = all();
    return (items, leftOut);
  }

  Future<String> combine(SpaceItem item, [String name = 'out']) async {
    final made = p.join(dir.path, name, p.basename(item.path));
    Directory(p.dirname(made)).createSync();
    expect(await combineSwitch(item.parts, made), SwitchOutcome.done);
    return made;
  }

  void noneBut(Map<LeftOut, int> why) {
    final (items, leftOut) = sets();
    expect(items, isEmpty);
    expect(leftOut, why);
  }

  final base = title(1, id: _id), update = title(2, id: _up);
  for (final (kind, game) in [
    ('nsp', nsp(base)),
    ('xci', xci(base)),
    ('xci', xci(base, filler: List.filled(5000, 0xFF))),
    ('xci', xci(base, after: List.filled(256, 0), filler: List.filled(900, 0xFF))),
  ]) {
    test('a $kind of ${game.length} comes back byte for byte', () async {
      final files = {
        'Sample Game [$_id][v0].$kind': game,
        'Sample Game [$_up][v65536].nsp': nsp(update),
        'Sample Game Hat [${_dlcId(1)}][v0].nsp': nsp(title(3, id: _dlcId(1))),
        'Sample Game Coat [${_dlcId(2)}][v0].nsp': nsp(title(4)),
      };
      files.forEach(put);
      final (items, leftOut) = sets();
      expect(leftOut, isEmpty);
      final made = await combine(items.single);

      final file = readSwitchFile(made)!;
      expect(file.titles, 4);
      expect(file.isCombined, isTrue);
      expect(file.ticketIds, {_id, _up, _dlcId(1)});
      expect(file.size % 0x200, kind == 'xci' ? 0 : isA<int>());
      // Each of the files that share the name notes.xml is there.
      expect(file.entries.where((e) => e.name.endsWith('notes.xml')), hasLength(4));
      expect(trimmedSpace(made), 0, reason: 'it was never a whole cartridge');
      expect([for (final c in combinedContents(made)!) (c.part, c.version)], [
        (TitlePart.base, 0),
        (TitlePart.update, 65536),
        (TitlePart.dlc, 0),
        (TitlePart.dlc, 0),
      ]);

      final back = Directory(p.join(dir.path, 'back'))..createSync();
      final (outcome, names) = await splitSwitch(made, back.path);
      expect(outcome, SwitchOutcome.done);
      expect(names.toSet(), files.keys.toSet());
      for (final MapEntry(key: name, value: bytes) in files.entries) {
        expect(File(p.join(back.path, name)).readAsBytesSync(), bytes,
            reason: name);
      }
      expect(originalFiles(made).$1.toSet(), files.keys.toSet());
      expect(originalFiles(made).$2, files.values.fold(0, (s, b) => s + b.length));
    });
  }

  test('a newer update takes the place of the one in a combined file', () async {
    put('Sample Game [$_id][v0].xci', xci(base));
    put('Sample Game [$_up][v65536].nsp', nsp(update));
    final first = await combine(sets().$1.single, 'first');
    for (final f in dir.listSync().whereType<File>()) {
      f.deleteSync();
    }
    final next = nsp(title(9, id: _up));
    final late = put('first/Sample Game [$_up][v131072].nsp', next);
    put('first/Sample Game Hat [${_dlcId(1)}][v0].nsp', nsp(title(3)));
    final item = sets().$1.single;
    expect(item.path, first);
    final second = await combine(item, 'second');
    expect([for (final c in combinedContents(second)!) (c.part, c.version)], [
      (TitlePart.base, 0),
      (TitlePart.update, 131072),
      (TitlePart.dlc, 0),
    ]);
    final back = Directory(p.join(dir.path, 'back'))..createSync();
    expect((await splitSwitch(second, back.path)).$1, SwitchOutcome.done);
    expect(File(p.join(back.path, 'Sample Game [$_id][v0].xci')).readAsBytesSync(),
        xci(base));
    expect(File(p.join(back.path, p.basename(late.path))).readAsBytesSync(), next);

    // An older one than it holds is only an old file.
    Directory(p.join(dir.path, 'back')).deleteSync(recursive: true);
    Directory(p.join(dir.path, 'first')).deleteSync(recursive: true);
    final old = put('second/Sample Game [$_up][v65536].nsp', nsp(update));
    expect(sets().$1, isEmpty);
    expect(all().$3.single.files, [old.path]);
    // Nor do copies of what it holds make it ready to be combined again.
    put('second/Sample Game [$_up][v131072].nsp', next);
    put('second/Sample Game Hat [${_dlcId(1)}][v0].nsp', nsp(title(3)));
    noneBut({});
    expect(all().$3.single.files, [old.path]);
  });

  test('of two updates the newest goes in', () {
    put('Sample Game [$_id][v0].nsp', nsp(base));
    final old = put('a/Sample Game [$_up][v65536].nsp', nsp(update));
    put('b/Sample Game [$_up][v131072].nsp', nsp(title(5)));
    final item = sets().$1.single;
    expect([for (final s in item.parts) s.content.version], [0, 131072]);
    expect(item.files, isNot(contains(old.path)));
    expect(item.saving, 0);
    final found = all().$3.single;
    expect(found.old,
        [(path: old.path, version: 65536, size: old.lengthSync(), newer: 'v2')]);
    expect(found.files, [old.path]);
    expect(found.saving, old.lengthSync());
  });

  test('only updates known to be older are listed as old', () {
    put('Sample Game [$_up][v131072].nsp', nsp(title(5)));
    put('Sample Game [$_up].nsp', nsp(title(6)));
    put('Sample Game [Update][v65536].nsp', nsp(title(7)));
    put('Sample Game [0100DDD0EEEF2800][v65536].nsp', nsp(title(8)));
    expect(all().$3, isEmpty);
  });

  test('leaves a game alone when it is not clear what goes in', () {
    void only(Map<String, List<int>> files, LeftOut? why) {
      for (final f in dir.listSync()) {
        f.deleteSync(recursive: true);
      }
      files.forEach(put);
      final (items, leftOut) = sets();
      expect(items, isEmpty, reason: '$why');
      expect(leftOut, why == null ? isEmpty : {why: 1});
    }

    final game = {'Sample Game [$_id][v0].nsp': nsp(base)};
    final up = {'Sample Game [$_up][v65536].nsp': nsp(update)};
    only({...game, ...up, 'Sample Game [$_id][v0].xci': xci(base)},
        LeftOut.twoGames);
    only({...up, 'Sample Game [$_id].xci': xci({...base, ...title(7)})},
        LeftOut.holdsMore);
    only({...game, 'Sample Game [$_up][v65536].xci': xci(update)},
        LeftOut.cartridgeUpdate);
    only({...game, ...up, 'Sample Game [$_up].nsp': nsp(title(8))},
        LeftOut.whichIsNew);
    // Only the game, only an update, a file that is no title, a broken one.
    only(game, null);
    only(up, null);
    only({...game, 'Unlocker [0100AAA0BBBC500x][v0].nsp': nsp(title(6))}, null);
    only({...game, 'Sample Game [$_up][v1].nsp': nsp(update).sublist(0, 2000)}, null);
  });

  test('a game whose name has no id finds its update', () {
    put('Sample Game.xci', xci(base));
    put('Sample Game [$_up][v65536].nsp', nsp(update));
    put('Other.nsp', nsp(title(20)));
    put('Other [Update].nsp', nsp(title(21)));
    // Nothing but their names says that the other two belong together.
    final (items, leftOut) = sets();
    expect(p.basename(items.single.path), 'Sample Game.xci');
    expect(leftOut, {LeftOut.idUnknown: 1});
  });

  test('a game with no id is not combined with the update its name fits', () {
    put('Sample Game.nsp', nsp(title(1)));
    put('Sample Game [$_up][v65536].nsp', nsp(title(2)));
    noneBut({LeftOut.idUnknown: 1});
  });

  test("another game's update is not combined, whatever its name", () async {
    const other = '0100DDD0EEEF2800';
    final paths = [
      put('Sample Game [$_id][v0].nsp', nsp(base)),
      put('Sample Game [$other][v65536].nsp', nsp(title(2))),
      // The file says it is for the other game, the name that it isn't.
      put('Sample Game [$_up][v131072].nsp', nsp(title(3, id: other))),
    ].map((f) => f.path).toList();
    noneBut({});
    final page = await switchOverview(paths);
    expect((page.item, page.old), (null, null));
  });

  test('a file with no id stays out, and the rest goes in', () {
    put('Sample Game [$_id][v0].nsp', nsp(base));
    put('Sample Game [$_up][v65536].nsp', nsp(update));
    final extra = put('Sample Game [Update][v1].nsp', nsp(title(3)));
    final (items, leftOut) = sets();
    expect(items.single.files, hasLength(2));
    expect(items.single.files, isNot(contains(extra.path)));
    expect(leftOut, {LeftOut.idUnknown: 1});
  });

  test('the id in the file wins over the one in its name', () async {
    put('Sample Game [0100DDD0EEEF2000][v0].nsp', nsp(base));
    put('Sample Game [$_up][v65536].nsp', nsp(update));
    final item = sets().$1.single;
    expect([for (final s in item.parts) s.content.id], [_id, _up]);
    final back = Directory(p.join(dir.path, 'back'))..createSync();
    final (_, names) = await splitSwitch(await combine(item), back.path,
        tidyFor: back.path);
    expect(names.first, 'Sample Game [$_id][v0].nsp');
  });

  test('tidy names say the id and version, or stay as they were', () async {
    final files = {
      'sample_game [$_id][v0][Made by me].nsp': nsp(base),
      'up [$_up][v65536].nsp': nsp(update),
      'hat [${_dlcId(1)}].nsp': nsp(title(3)),
      'coat [${_dlcId(2)}][v0].nsp': nsp(title(4)),
    };
    files.forEach(put);
    final made = await combine(sets().$1.single);
    final mine = File(made)
        .renameSync(p.join(p.dirname(made), 'Sample Game [mine].nsp'))
        .path;
    // Somebody else's file has the name one of them would get.
    final into = Directory(p.join(dir.path, 'into'))..createSync();
    put('into/Sample Game [${_dlcId(2)}][v0].nsp', [1]);
    final back = Directory(p.join(dir.path, 'back'))..createSync();
    final (outcome, names) =
        await splitSwitch(mine, back.path, tidyFor: into.path);
    expect(outcome, SwitchOutcome.done);
    final expected = {
      'Sample Game [$_id][v0].nsp': 'sample_game [$_id][v0][Made by me].nsp',
      'Sample Game [$_up][v65536].nsp': 'up [$_up][v65536].nsp',
      'hat [${_dlcId(1)}].nsp': 'hat [${_dlcId(1)}].nsp',
      'coat [${_dlcId(2)}][v0].nsp': 'coat [${_dlcId(2)}][v0].nsp',
    };
    expect(names.toSet(), expected.keys.toSet());
    for (final MapEntry(key: now, value: was) in expected.entries) {
      expect(File(p.join(back.path, now)).readAsBytesSync(), files[was]);
    }
  });

  test('a file that is cut short, or has data after the game, is refused',
      () async {
    final game = put('Sample Game [$_id][v0].xci',
        xci(base, filler: [...List.filled(900, 0xFF), 1]));
    final up = put('Sample Game [$_up][v65536].nsp', nsp(update));
    final item = sets().$1.single;
    final out = p.join(dir.path, 'out.xci');
    expect(await combineSwitch(item.parts, out), SwitchOutcome.mismatch);
    game.writeAsBytesSync(xci(base));
    up.writeAsBytesSync(nsp(update).sublist(0, 1000));
    expect(await combineSwitch(item.parts, out), SwitchOutcome.mismatch);
    expect(readSwitchFile(up.path), isNull);
  });

  test('a changed combined file is not split', () async {
    put('Sample Game [$_id][v0].nsp', nsp(base));
    put('Sample Game [$_up][v65536].nsp', nsp(update));
    final made = File(await combine(sets().$1.single));
    final bytes = made.readAsBytesSync();
    bytes[readSwitchFile(made.path)!.start + 5] ^= 1;
    made.writeAsBytesSync(bytes);
    expect((await splitSwitch(made.path, dir.path)).$1, SwitchOutcome.mismatch);
  });

  test('stops when asked', () async {
    put('Sample Game [$_id][v0].nsp', nsp(base));
    put('Sample Game [$_up][v65536].nsp', nsp(update));
    final stop = SwitchStop()..stop();
    expect(
        await combineSwitch(
            sets().$1.single.parts, p.join(dir.path, 'x.nsp'),
            stop: stop),
        SwitchOutcome.stopped);
    stop.free();
  });

  test('trims a cartridge, and never its data', () async {
    final whole = xci(base, filler: List.filled(0x3000, 0xFF));
    final f = put('a.xci', whole);
    final advice = await findSpace(({dir.path: -1}, const StorageFilter({}, {}, {'xci'}), cleanUp: false));
    expect(advice.single.action, SpaceAction.trim);
    expect(advice.single.saving, 0x3000);
    expect(await trimCartridge(f.path), 0x3000);
    expect(f.lengthSync(), whole.length - 0x3000);
    expect(trimmedSpace(f.path), 0x3B800000 - f.lengthSync());

    f.writeAsBytesSync(whole..[whole.length - 9] = 0);
    expect(await trimCartridge(f.path), 0);
  });

  test('free space', () async {
    expect(await freeSpace(dir.path), greaterThan(0));
    expect(
        parseDf('Filesystem 1024-blocks Used Available Capacity Mounted on\n'
            '/dev/my disk 1000 400 600 40% /mnt\n'),
        600 * 1024);
    expect(parseDf('df: no such file'), isNull);
  });
}
