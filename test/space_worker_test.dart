import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/disc_tools.dart';
import 'package:rarm/services/history_undo.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/services/space_finder.dart';
import 'package:rarm/services/space_worker.dart';
import 'package:rarm/services/storage_history.dart';
import 'package:rarm/services/switch_sets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/n3ds_image.dart';
import 'support/switch_image.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp, games;
  late Library lib;
  late String tool;
  late List<String> binned;
  late String? Function(String path) hash;
  late bool canBin;
  late int? room;
  late SpaceWorker worker;
  late ScrapedStore scraped;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PlaylistStore().clear();
    tmp = Directory.systemTemp.createTempSync('worker');
    games = Directory(p.join(tmp.path, 'psx'))..createSync();
    scraped = ScrapedStore(baseDir: tmp);
    lib = Library(baseDir: tmp);
    binned = [];
    canBin = true;
    room = null;
    hash = (_) => 'same';
    // Stands in for the converter: writes a small file and accepts any check.
    final win = Platform.isWindows;
    tool = p.join(tmp.path, win ? 'chdman.bat' : 'chdman');
    File(tool).writeAsStringSync(win
        ? '@echo off\r\nif "%1"=="verify" exit /b 0\r\n'
            'if exist "%~dp0broken" (echo disk full& exit /b 1)\r\n'
            'echo Compressing, 50.0%% complete...\r\necho x> %5\r\n'
        : '#!/bin/sh\n[ "\$1" = verify ] && exit 0\n'
            '[ -e "\$(dirname "\$0")/broken" ] && { echo disk full; exit 1; }\n'
            'echo "Compressing, 50.0% complete..."\necho x > "\$5"\n');
    if (!win) await Process.run('chmod', ['+x', tool]);
    worker = SpaceWorker(
      library: lib,
      scraped: scraped,
      recycle: (path) async {
        if (!canBin || path.contains('stays')) return false;
        binned.add(p.basename(path));
        File(path).deleteSync();
        return true;
      },
      hash: (path, _, _) async => hash(path),
      chdman: () async => tool,
      dolphinTool: () async => null,
      freeSpace: (_) async => room,
    );
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<SpaceItem> disc() async {
    final cue = File(p.join(games.path, 'Moon Quest.cue'))
      ..writeAsStringSync('FILE "Moon Quest.bin" BINARY\n');
    final bin = File(p.join(games.path, 'Moon Quest.bin'))
      ..writeAsBytesSync(List.filled(5000, 0));
    await lib.save(SystemData(
      systemId: '',
      systemPath: games.path,
      games: [GameEntry.unscanned(cue.path), GameEntry.unscanned(bin.path)],
      dismissedDuplicatePairs: const {},
      consoleId: 12,
    ));
    return SpaceItem([cue.path, bin.path], bytes: 5025, saving: 2000);
  }

  Future<SpaceOutcome?> convert(SpaceItem item) async {
    await worker.start(
        SpaceAdvice(
            systemPath: games.path,
            consoleId: 12,
            action: SpaceAction.toChd,
            items: [item]),
        [item]);
    return worker.results.firstOrNull?.outcome;
  }

  List<String> onDisk() =>
      [for (final f in games.listSync()) p.basename(f.path)]..sort();

  test('a converted game replaces its files, and keeps what is known of it',
      () async {
    final item = await disc();
    final chd = p.join(games.path, 'Moon Quest.chd');
    await scraped.putAll({
      'made-up': [ScrapedGame(romPath: item.path, title: 'Moon Quest')],
    });
    await PlaylistStore().addMember(favoritesId, 'path:${item.path}');

    expect(await convert(item), SpaceOutcome.done);

    expect(onDisk(), ['Moon Quest.chd']);
    expect(binned, ['Moon Quest.cue', 'Moon Quest.bin']);
    final entry = (await lib.load(games.path)).games.single;
    expect(entry.filePath, chd);
    expect(entry.fileName, 'Moon Quest.chd');
    expect(entry.fileSize, File(chd).lengthSync());
    expect(worker.freed, 5025 - entry.fileSize!);
    expect(scraped.get(chd)?.title, 'Moon Quest');
    expect(scraped.get(item.path), isNull);
    expect(PlaylistStore().isFavorite('path:$chd'), isTrue);
  });

  test('the original stays when anything is wrong', () async {
    final item = await disc();
    const original = ['Moon Quest.bin', 'Moon Quest.cue'];

    hash = (_) => null;
    expect(await convert(item), SpaceOutcome.cannotCheck);
    expect(onDisk(), original);

    hash = (path) => path.endsWith('.chd') ? 'other' : 'same';
    expect(await convert(item), SpaceOutcome.mismatch);
    expect(onDisk(), original);

    hash = (_) => 'same';
    File(p.join(tmp.path, 'broken')).createSync();
    expect(await convert(item), SpaceOutcome.toolFailed);
    expect(worker.results.single.detail, 'disk full');
    expect(onDisk(), original);
    File(p.join(tmp.path, 'broken')).deleteSync();

    // Stopped while the new file is being checked.
    hash = (path) {
      if (path.endsWith('.chd')) worker.stop();
      return 'same';
    };
    expect(await convert(item), isNull);
    expect(onDisk(), original);
    expect(binned, isEmpty);
    expect((await lib.load(games.path)).games, hasLength(2));
  });

  test('says so when the original could not go to the bin', () async {
    final item = await disc();
    canBin = false;
    expect(await convert(item), SpaceOutcome.originalKept);
    expect(worker.freed, 0);
    expect(onDisk(), ['Moon Quest.bin', 'Moon Quest.chd', 'Moon Quest.cue']);
  });

  test('trimming and fixing update the library', () async {
    final f = File(p.join(games.path, 'a.cci'))
      ..writeAsBytesSync(n3dsImage(flagged: false));
    await lib.save(SystemData(
      systemId: '',
      systemPath: games.path,
      games: [
        GameEntry.unscanned(f.path, fileSize: 0x1000)
            .copyWith(noMatch: true, hashConsoleId: 62),
      ],
      dismissedDuplicatePairs: const {},
      consoleId: 62,
    ));
    final item = SpaceItem([f.path], bytes: 0x1000, saving: 0x800);
    SpaceAdvice advice(SpaceAction a) => SpaceAdvice(
        systemPath: games.path, consoleId: 62, action: a, items: [item]);

    await worker.start(advice(SpaceAction.trim), [item]);
    expect(worker.freed, 0x800);
    var entry = (await lib.load(games.path)).games.single;
    expect((entry.fileSize, entry.noMatch), (0x800, true));

    await worker.start(advice(SpaceAction.fixMark), [item]);
    expect(worker.results.single.outcome, SpaceOutcome.done);
    entry = (await lib.load(games.path)).games.single;
    expect(entry.noMatch, isFalse, reason: 'it has to be looked up again');
  });

  test('keeps the original when the new file is not smaller', () async {
    final item = await disc();
    expect(await convert(SpaceItem(item.files, bytes: 1, saving: 1)),
        SpaceOutcome.notSmaller);
    expect(onDisk(), ['Moon Quest.bin', 'Moon Quest.cue']);
  });

  test('closing RARM ends the run and leaves nothing behind', () async {
    final item = await disc();
    hash = (_) {
      unawaited(worker.stopForExit());
      return 'same';
    };
    expect(await convert(item), isNull);
    expect(worker.running, isFalse);
    expect(onDisk(), ['Moon Quest.bin', 'Moon Quest.cue']);
  });

  group('the queue', () {
    SpaceItem cartridge(String name) {
      final path = p.join(games.path, name);
      File(path).writeAsBytesSync(n3dsImage());
      return SpaceItem([path], bytes: 0x1000, saving: 0x800);
    }

    Future<void> add(SpaceAction action, List<SpaceItem> items, {int id = 12}) =>
        worker.start(
            SpaceAdvice(
                systemPath: games.path,
                consoleId: id,
                action: action,
                items: items),
            items);

    List<(SpaceAction, SpaceOutcome)> went() =>
        [for (final r in worker.results) (r.action, r.outcome)];

    test('does jobs of any kind in turn, under one count', () async {
      final item = await disc();
      final a = cartridge('a.cci'), b = cartridge('b.cci');
      final c = cartridge('c.cci');
      final seen = <String>{};
      worker.addListener(() {
        if (worker.running) seen.add('${worker.position}/${worker.total}');
      });
      final run = add(SpaceAction.trim, [a, b]);
      expect((worker.position, worker.total), (1, 2));
      unawaited(add(SpaceAction.toChd, [item]));
      unawaited(add(SpaceAction.trim, [c]));
      expect((worker.position, worker.total), (1, 4));

      // Neither what waits nor what is being done goes in twice.
      unawaited(add(SpaceAction.trim, [a, b, c]));
      expect(worker.total, 4);
      worker.remove([worker.waiting.last]);
      expect(worker.waiting.map((t) => t.item), [b, item]);

      await run;
      expect(went(), [
        (SpaceAction.trim, SpaceOutcome.done),
        (SpaceAction.trim, SpaceOutcome.done),
        (SpaceAction.toChd, SpaceOutcome.done),
      ]);
      expect(seen, {'1/2', '1/4', '1/3', '2/3', '3/3'});
      expect(worker.left, 0);
      expect(File(c.path).lengthSync(), 0x1000, reason: 'taken out');
      final runs = [
        for (final e in lib.history.entries)
          if (e.kind != HistoryKind.firstScan) e.run,
      ];
      expect(runs[0], runs[1]);
      expect(runs[2], isNot(runs[0]), reason: 'each job is undone by itself');
    });

    test('leaves a game alone whose files changed while it waited', () async {
      final item = await disc();
      final gone = cartridge('gone.cci');
      // The listing isn't read again during a run: the disc is offered still.
      hash = (path) {
        if (path.endsWith('.chd')) {
          File(gone.path).deleteSync();
          unawaited(add(SpaceAction.fixMark, [SpaceItem([item.files[1]], bytes: 1, saving: 0)]));
        }
        return 'same';
      };
      final run = add(SpaceAction.toChd, [item]);
      unawaited(add(SpaceAction.trim, [gone]));
      await run;
      expect(went(), [
        (SpaceAction.toChd, SpaceOutcome.done),
        (SpaceAction.trim, SpaceOutcome.changed),
        (SpaceAction.fixMark, SpaceOutcome.changed),
      ]);
    });

    test('goes on with a file that was only trimmed or fixed', () async {
      final path = p.join(games.path, 'a.cci');
      File(path).writeAsBytesSync(n3dsImage(flagged: false));
      final item = SpaceItem([path], bytes: 0x1000, saving: 0x800);
      final run = add(SpaceAction.trim, [item], id: 62);
      unawaited(add(SpaceAction.fixMark, [item], id: 62));
      await run;
      expect(went(), [
        (SpaceAction.trim, SpaceOutcome.done),
        (SpaceAction.fixMark, SpaceOutcome.done),
      ]);
    });

    test('stops one job and goes on, or all of it', () async {
      final item = await disc();
      final a = cartridge('a.cci'), b = cartridge('b.cci');
      hash = (_) {
        worker.stopJob();
        return 'same';
      };
      final other = SpaceItem([b.path], bytes: 1, saving: 0);
      var run = add(SpaceAction.toChd, [item, other]);
      unawaited(add(SpaceAction.trim, [a]));
      await run;
      expect(went(), [(SpaceAction.trim, SpaceOutcome.done)]);
      expect(worker.left, 2);
      expect(onDisk(), contains('Moon Quest.cue'));

      hash = (_) {
        worker.stop();
        return 'same';
      };
      run = add(SpaceAction.toChd, [item]);
      unawaited(add(SpaceAction.trim, [b]));
      await run;
      expect(went(), isEmpty);
      expect((worker.left, worker.running), (2, false));
      expect(File(b.path).lengthSync(), 0x1000);
    });
  });

  group('one file per game', () {
    const id = '0100AAA0BBBC4000', up = '0100AAA0BBBC4800';
    const game = 'Moon Quest [$id][v0].nsp';
    final files = {
      game: nsp(title(1, id: id)),
      'Moon Quest [$up][v131072].nsp': nsp(title(2, id: up)),
      'Moon Quest [$up][v65536].nsp': nsp(title(3, id: up)),
    };
    String at(String name) => p.join(games.path, name);

    Future<SpaceItem> put([Map<String, List<int>>? other]) async {
      (other ?? files).forEach((n, b) => File(at(n)).writeAsBytesSync(b));
      await lib.save(SystemData(
        systemId: '',
        systemPath: games.path,
        games: [for (final n in (other ?? files).keys) GameEntry.unscanned(at(n))],
        dismissedDuplicatePairs: const {},
        consoleId: -1,
      ));
      return switchSets({
        for (final MapEntry(key: n, value: b) in (other ?? files).entries)
          at(n): b.length,
      }).$1.single;
    }

    Future<SpaceResult?> run(SpaceAction action, SpaceItem item) async {
      await worker.start(
          SpaceAdvice(
              systemPath: games.path, consoleId: -1, action: action, items: [item]),
          [item]);
      return worker.results.firstOrNull;
    }

    Future<List<String>> listed() async => [
          for (final g in (await lib.load(games.path)).games) g.fileName,
        ]..sort();

    test('takes the name of the game, and can be split again', () async {
      final item = await put();
      final done = (await run(SpaceAction.combine, item))!;
      expect(done.outcome, SpaceOutcome.done);
      // The older update is none of its business.
      const old = 'Moon Quest [$up][v65536].nsp';
      expect(onDisk(), [game, old]);
      expect(await listed(), [game, old]);
      expect(binned, [game, 'Moon Quest [$up][v131072].nsp']);
      expect(File(at(game)).lengthSync(), greaterThan(item.bytes));
      expect(done.freed, 0, reason: 'the list of originals outweighs tiny files');

      final split = (await run(
          SpaceAction.split, SpaceItem([at(game)], bytes: 9000, saving: 0)))!;
      expect(split.outcome, SpaceOutcome.done);
      final back = [game, 'Moon Quest [$up][v131072].nsp'];
      expect(onDisk(), [...back, old]);
      expect(await listed(), [...back, old]);
      expect(split.made, [for (final n in back) at(n)]);
      for (final n in back) {
        expect(File(at(n)).readAsBytesSync(), files[n]);
      }
    });

    test('split files can get tidy names, which the history has too', () async {
      await run(SpaceAction.combine, await put());
      final renamed = at('Moon.nsp');
      File(at(game)).renameSync(renamed);
      await lib.replaceFile(at(game), renamed, 1);
      final split = (await run(SpaceAction.split,
          SpaceItem([renamed], bytes: 1, saving: 0, tidyNames: true)))!;
      final names = ['Moon [$id][v0].nsp', 'Moon [$up][v131072].nsp'];
      expect(split.made, [for (final n in names) at(n)]);
      expect(onDisk(), ['Moon Quest [$up][v65536].nsp', ...names]..sort());
      expect(await listed(), onDisk());
      expect(lib.history.entries.last.path, at(names.first));
    });

    test('an update that gives way to a newer one is a file again', () async {
      const newest = 'Moon Quest [$up][v131072].nsp';
      const older = 'Moon Quest [$up][v65536].nsp';
      await run(SpaceAction.combine,
          await put({game: files[game]!, older: files[older]!}));
      expect(onDisk(), [game]);
      File(at(newest)).writeAsBytesSync(files[newest]!);
      final item = switchSets({
        for (final n in onDisk()) at(n): File(at(n)).lengthSync(),
      }).$1.single;
      expect((await run(SpaceAction.combine, item))!.outcome, SpaceOutcome.done);
      expect(onDisk(), [game, older]);
      expect(File(at(older)).readAsBytesSync(), files[older]);
      expect(await listed(), contains(older));
    });

    test('deletes the old updates that were chosen, and nothing else', () async {
      const oldest = 'Moon Quest [$up][v1].nsp';
      final all = {...files, oldest: nsp(title(4, id: up))};
      await put(all);
      final found = switchSets({
        for (final MapEntry(key: n, value: b) in all.entries) at(n): b.length,
      }).$3.single;
      expect([for (final o in found.old) o.version], [1, 65536]);
      final done = (await run(
          SpaceAction.oldUpdates, SpaceItem.oldUpdates([found.old.first])))!;
      expect((done.outcome, done.freed),
          (SpaceOutcome.done, all[oldest]!.length));
      expect(binned, [oldest]);
      expect(onDisk(), files.keys.toList()..sort());
      expect(await listed(), onDisk());
      final entry = lib.history.entries.last;
      expect((entry.kind, entry.path), (HistoryKind.deleted, at(oldest)));
      expect(lib.history.entries.where((e) => e.kind.removes), hasLength(1));
    });

    test('can wait for its game to be trimmed, and counts that once', () async {
      const card = 'Moon Quest [$id][v0].xci';
      final item = await put({
        card: xci(title(1, id: id), filler: List.filled(5000, 0xFF)),
        'Moon Quest [$up][v65536].nsp': nsp(title(3, id: up)),
      });
      final all = item.bytes;
      SpaceAdvice advice(SpaceAction a) => SpaceAdvice(
          systemPath: games.path, consoleId: -1, action: a, items: [item]);
      final trim = SpaceItem([at(card)], bytes: 1, saving: 1);
      final done = worker.start(advice(SpaceAction.trim), [trim]);
      unawaited(worker.start(advice(SpaceAction.combine), [item]));
      await done;
      expect([for (final r in worker.results) r.outcome],
          [SpaceOutcome.done, SpaceOutcome.done]);
      expect(worker.results.first.freed, 5000);
      expect(worker.freed,
          math.max(5000, all - File(at(card)).lengthSync()));
    });

    test('lists read the folder again once the separate files are gone', () async {
      final item = await put();
      var seen = lib.replacedCount;
      List<String>? last;
      void look() {
        if (lib.replacedCount == seen) return;
        seen = lib.replacedCount;
        last = onDisk();
      }

      lib.addListener(look);
      await run(SpaceAction.combine, item);
      lib.removeListener(look);
      expect(last, [game, 'Moon Quest [$up][v65536].nsp']);
    });

    test('a renamed combined file splits into the old names', () async {
      await run(SpaceAction.combine, await put());
      final renamed = at('Mine.nsp');
      File(at(game)).renameSync(renamed);
      await lib.replaceFile(at(game), renamed, 1);
      expect((await run(SpaceAction.split, SpaceItem([renamed], bytes: 1, saving: 0)))!.outcome,
          SpaceOutcome.done);
      expect(onDisk(), files.keys.toList()..sort());
    });

    test('changes nothing when it cannot finish', () async {
      final item = await put();
      final before = onDisk();
      room = item.needs;
      expect((await run(SpaceAction.combine, item))!.outcome, SpaceOutcome.noRoom);
      room = item.needs + spareRoom;
      canBin = false;
      expect((await run(SpaceAction.combine, item))!.outcome, SpaceOutcome.fileFailed);
      expect(onDisk(), before);
      canBin = true;
      // Stopped by the user, or by closing RARM, halfway.
      for (final end in [worker.stop, worker.stopForExit]) {
        var ended = false;
        void halfway() {
          if (worker.progress == null || ended) return;
          ended = true;
          end();
        }

        worker.addListener(halfway);
        expect(await run(SpaceAction.combine, item), isNull);
        worker.removeListener(halfway);
        expect(ended, isTrue);
        expect(onDisk(), before);
        expect(Directory(at(convertingFolder)).existsSync(), isFalse);
      }
      expect(await listed(), before);
      expect(binned, isEmpty);

      // Something else has the name of a file that would come out.
      await run(SpaceAction.combine, item);
      File(at('Moon Quest [$up][v131072].nsp')).writeAsStringSync('mine');
      expect((await run(SpaceAction.split, SpaceItem([at(game)], bytes: 1, saving: 0)))!.outcome,
          SpaceOutcome.nameTaken);
      expect(onDisk(), files.keys.toList()..sort());
    });

    test('says so when an update could not go to the bin', () async {
      final item = await put({
        game: files[game]!,
        'Moon Quest stays [$up][v65536].nsp': nsp(title(3, id: up)),
      });
      final r = (await run(SpaceAction.combine, item))!;
      expect((r.outcome, r.freed), (SpaceOutcome.originalKept, 0));
      expect(onDisk(), [game, 'Moon Quest stays [$up][v65536].nsp']);
    });
  });

  test('reads progress and errors apart, whatever the pieces', () async {
    final win = Platform.isWindows;
    final noisy = File(p.join(tmp.path, win ? 'noisy.bat' : 'noisy'))
      ..writeAsStringSync(win
          ? '@echo off\r\necho 25.0%% complete... 1>&2\r\n'
              'echo disk full 1>&2\r\necho answer\r\n'
          : '#!/bin/sh\nprintf "25.0%% complete...\\rdisk full\\n" >&2\n'
              'echo answer\n');
    if (!win) await Process.run('chmod', ['+x', noisy.path]);
    final seen = <double>[];
    final run = await ToolRun.start(noisy.path, const [], onProgress: seen.add);
    await run.exitCode;
    expect(seen, [0.25]);
    expect(run.answer, 'answer');
    expect(run.output, contains('disk full'));
  });

  group('converting back', () {
    Future<SpaceOutcome?> back(HistoryEntry entry) async {
      final item = SpaceItem([entry.path],
          bytes: 0, saving: 0, entry: entry, way: UndoWay.convertBack);
      await worker.start(
          SpaceAdvice(
              systemPath: games.path,
              consoleId: 12,
              action: SpaceAction.undo,
              items: [item]),
          [item]);
      return worker.results.firstOrNull?.outcome;
    }

    test('makes the original again and keeps what is known of it', () async {
      final item = await disc();
      await convert(item);
      await PlaylistStore()
          .addMember(favoritesId, 'path:${p.join(games.path, 'Moon Quest.chd')}');
      final entry = lib.history.entries.last;
      expect((entry.kind, entry.from.length), (HistoryKind.toChd, 2));
      binned.clear();

      expect(await back(entry), SpaceOutcome.done);
      expect(onDisk(), ['Moon Quest.cue']);
      expect(binned, ['Moon Quest.chd']);
      expect((await lib.load(games.path)).games.single.filePath, item.path);
      expect(PlaylistStore().isFavorite('path:${item.path}'), isTrue);
      expect(lib.history.entries.last.undone, isNotNull);
    });

    test('leaves the CHD alone when the new file is another game', () async {
      await convert(await disc());
      hash = (path) => path.endsWith('.chd') ? 'same' : 'other';
      expect(await back(lib.history.entries.last), SpaceOutcome.mismatch);
      expect(onDisk(), ['Moon Quest.chd']);
      expect(lib.history.entries.last.undone, isNull);

      hash = (_) => 'same';
      room = 1000;
      expect(await back(lib.history.entries.last), SpaceOutcome.noRoom);
    });

    test("chdman's command goes by the disc", () {
      String command(String original, int console) =>
          chdmanBackArgs('a.chd', original, 'w', console)
              .map(p.basename)
              .join(' ');
      expect(command('x/Game.iso', 21), 'extractdvd -i a.chd -o Game.iso');
      expect(command('x/Game.iso', 12),
          'extractcd -i a.chd -o Game.cue -ob Game.bin');
      expect(command('x/Game.gdi', 40), 'extractcd -i a.chd -o Game.gdi');
    });
  });
}
