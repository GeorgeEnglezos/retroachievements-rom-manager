import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/history_undo.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/recycle_bin.dart';
import 'package:rarm/services/scraper/rom_path_key.dart';
import 'package:rarm/services/space_finder.dart';
import 'package:rarm/services/space_worker.dart';
import 'package:rarm/services/storage_history.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/n3ds_image.dart';

/// Puts [path] in a made-up recycle bin, the way this system does it.
String bin(Directory tmp, String path) {
  final bin = Directory(p.join(tmp.path, 'bin'))..createSync();
  final name = '${bin.listSync(recursive: true).length}${p.extension(path)}';
  if (Platform.isWindows) {
    final units = [...path.codeUnits, 0];
    final info = BytesBuilder()
      ..add((ByteData(28)
            ..setInt64(0, 2, Endian.little)
            ..setInt32(24, units.length, Endian.little))
          .buffer
          .asUint8List())
      ..add(Uint16List.fromList(units).buffer.asUint8List());
    File(p.join(bin.path, '\$I$name')).writeAsBytesSync(info.takeBytes());
    File(path).renameSync(p.join(bin.path, '\$R$name'));
  } else {
    File(p.join(bin.path, 'info', '$name.trashinfo'))
      ..createSync(recursive: true)
      ..writeAsStringSync('[Trash Info]\nPath=${Uri.encodeFull(path)}\n');
    Directory(p.join(bin.path, 'files')).createSync();
    File(path).renameSync(p.join(bin.path, 'files', name));
  }
  return bin.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp, games;
  late Library lib;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tmp = Directory.systemTemp.createTempSync('history');
    games = Directory(p.join(tmp.path, 'psx'))..createSync();
    lib = Library(baseDir: tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String put(String name, [int size = 10]) {
    final f = File(p.join(games.path, name))..createSync(recursive: true);
    f.writeAsBytesSync(List.filled(size, 0));
    return f.path;
  }

  Future<void> scan(List<String> paths) async {
    final now = await lib.load(games.path);
    await lib.save(now.copyWith(games: [
      for (final f in paths)
        GameEntry.unscanned(f,
            fileSize: File(f).existsSync() ? File(f).lengthSync() : 10),
    ]));
  }

  List<String> told() => [
        for (final e in lib.history.entries)
          '${e.kind.name} ${p.basename(e.path)}',
      ];

  test('what came and went between two scans', () async {
    final a = put('Moon Quest.iso'), b = put('Sky Kart.iso');
    final c = put('River.iso');
    await scan([a, b, c]);
    expect(lib.history.entries.single.kind, HistoryKind.firstScan);
    expect(lib.history.entries.single.count, 3);

    final d = put('Tin Parade.iso', 20);
    File(b).deleteSync();
    // The user hid this one: it is still there.
    await scan([a, d]);
    expect(told().skip(1), ['added Tin Parade.iso', 'gone Sky Kart.iso']);

    // Saved again, as every lookup does.
    await scan([a, d]);
    // Into another folder of the system.
    final moved = put('best/Moon Quest.iso');
    File(a).deleteSync();
    await scan([moved, d]);
    expect(lib.history.entries, hasLength(3));
  });

  test('a file deleted in RARM is told once, and can be put back', () async {
    final a = put('Moon Quest.iso'), b = put('Sky Kart.iso');
    await scan([a, b]);
    final now = await lib.load(games.path);
    await lib.save(now.copyWith(games: [
      now.games.first.copyWith(md5: 'abc123'),
      ...now.games.skip(1),
    ]));
    late String folder;
    expect(
        await lib.deleteRom(a, recycle: (f) async {
          folder = bin(tmp, f);
          return true;
        }),
        isTrue);
    await scan([b]);
    expect(told().skip(1), ['deleted Moon Quest.iso']);

    Future<Map<String, BinnedFile>> inBin(Map<String, int> files) =>
        findInRecycleBin(files, bins: [folder]);
    final entry = lib.history.entries.last;
    expect(HistoryEntry.fromJson(entry.toJson())!.md5, 'abc123');
    expect(await findUndo([entry], inBin: inBin), {entry: UndoWay.fromBin});
    // Another file with the same name isn't it.
    expect(await inBin({a: 11}), isEmpty);

    final worker = SpaceWorker(library: lib, inBin: inBin);
    final item = SpaceItem([a],
        bytes: 0, saving: 0, entry: entry, way: UndoWay.fromBin);
    final advice = SpaceAdvice(
        systemPath: games.path,
        consoleId: 12,
        action: SpaceAction.undo,
        items: [item]);
    await worker.start(advice, [item]);
    expect(worker.results.single.outcome, SpaceOutcome.done);
    expect(File(a).lengthSync(), 10);
    expect([for (final g in (await lib.load(games.path)).games) g.filePath],
        containsAll([a, b]));
    expect(lib.history.entries.last.undone, isNotNull);
    expect(await findUndo([lib.history.entries.last], inBin: inBin), isEmpty);

    await worker.start(advice, [item]);
    expect(worker.results.single.outcome, SpaceOutcome.notInBin);
  }, skip: Platform.isMacOS);

  test('is there after a restart, also when that cut a line off', () async {
    await scan([put('Moon Quest.iso')]);
    await lib.history.add([
      HistoryEntry(
          kind: HistoryKind.toChd,
          systemPath: games.path,
          path: p.join(games.path, 'Sky Kart.chd'),
          from: {p.join(games.path, 'Sky Kart.iso'): 90},
          before: 90,
          after: 40),
    ]);
    await lib.history.markUndone(lib.history.entries.last);
    final file = File(p.join(tmp.path, 'data', 'history.jsonl'));
    file.writeAsStringSync('\n{"id":"cut', mode: FileMode.append);

    final again = StorageHistory(baseDir: tmp);
    await again.add([
      HistoryEntry(
          kind: HistoryKind.fixed, systemPath: games.path, path: games.path),
    ]);
    final last = StorageHistory(baseDir: tmp);
    await last.load();
    expect(last.entries.map((e) => e.kind),
        [HistoryKind.firstScan, HistoryKind.toChd, HistoryKind.fixed]);
    final chd = last.entries.elementAt(1);
    expect(chd.undone, isNotNull);
    expect(chd.from.values, [90]);

    await last.moveAll((f) => f.replaceFirst(games.path, 'elsewhere'));
    final moved = StorageHistory(baseDir: tmp);
    await moved.load();
    expect(p.dirname(moved.entries.elementAt(1).from.keys.single), 'elsewhere');
    await moved.clear();
    expect(file.existsSync(), isFalse);
  });

  test('a trimmed game is offered by its file, recorded or not', () async {
    final path = p.join(games.path, 'Moon Quest.cci');
    File(path).writeAsBytesSync(n3dsImage());
    final whole = File(path).lengthSync();
    await lib.save(SystemData(
      systemId: '',
      systemPath: games.path,
      games: [GameEntry.unscanned(path, fileSize: whole)],
      dismissedDuplicatePairs: const {},
      consoleId: 62,
    ));
    final worker = SpaceWorker(library: lib, freeSpace: (_) async => null);
    SpaceAdvice advice(SpaceAction action, SpaceItem item) => SpaceAdvice(
        systemPath: games.path, consoleId: 62, action: action, items: [item]);
    final item = SpaceItem([path], bytes: whole, saving: 1);
    await worker.start(advice(SpaceAction.trim, item), [item]);
    final entry = lib.history.entries.last;
    expect((entry.kind, entry.before), (HistoryKind.trimmed, whole));
    expect(entry.after, File(path).lengthSync());

    final found = (await findTrimmed({path: games.path})).single;
    for (final e in [entry, found]) {
      expect(await findUndo([e]), {e: UndoWay.spaceBack});
    }
    final back = SpaceItem([path],
        bytes: 0, saving: 0, entry: found, way: UndoWay.spaceBack);
    await worker.start(advice(SpaceAction.undo, back), [back]);
    expect(File(path).lengthSync(), whole);
    expect(await findTrimmed({path: games.path}), isEmpty);
    // Goes by the file, so the record offers nothing any more either.
    expect(await findUndo([entry]), isEmpty);
  });

  test('a converted game: the bin first, then the converter', () async {
    final iso = put('Moon Quest.iso', 90);
    final chd = p.join(games.path, 'Moon Quest.chd');
    final entry = HistoryEntry(
        kind: HistoryKind.toChd,
        systemPath: games.path,
        path: chd,
        from: {iso: 90},
        before: 90,
        after: 40);
    Future<UndoWay?> way(bool inBin) async => (await findUndo([entry],
        inBin: (_) async => {
              if (inBin)
                romPathKey(iso): BinnedFile('', '', 90, DateTime(2026)),
            }))[entry];
    expect(await way(false), isNull, reason: 'no CHD');
    put('Moon Quest.chd', 40);
    expect(await way(false), isNull, reason: 'the original is still there');
    File(iso).deleteSync();
    expect(await way(false), UndoWay.convertBack);
    expect(await way(true), UndoWay.fromBin);
  });

  test('where a deleted file came from, as the system wrote it down', () {
    // Before Windows 10: no length, always 260 characters.
    final old = Uint8List(24 + 520);
    ByteData.sublistView(old).setInt64(0, 1, Endian.little);
    for (final (i, c) in r'D:\a\b.iso'.codeUnits.indexed) {
      old[24 + i * 2] = c;
    }
    expect(windowsOrigin(old), r'D:\a\b.iso');
    expect(windowsOrigin(Uint8List(5)), isNull);
    if (Platform.isWindows) return;
    expect(linuxOrigin('[Trash Info]\nPath=roms/A%20b.iso\n', '/mnt/x/.Trash-1000'),
        '/mnt/x/roms/A b.iso');
    expect(jsonEncode(linuxOrigin('[Trash Info]\n', '/x')), 'null');
  });
}
