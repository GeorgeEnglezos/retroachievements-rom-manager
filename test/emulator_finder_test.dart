import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/android_emulators.dart';
import 'package:rarm/services/emulator_finder.dart';
import 'package:rarm/services/emulator_places.dart';
import 'package:rarm/services/emulator_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('emu_finder'));
  tearDown(() => root.deleteSync(recursive: true));

  // Creates an empty file at [relative], parent folders included.
  File touch(String relative) {
    final f = File(p.join(root.path, p.joinAll(relative.split('/'))));
    f.parent.createSync(recursive: true);
    return f..writeAsStringSync('');
  }

  Emulator added(String kindId, String exePath, {String id = '1'}) =>
      Emulator(id: id, name: kindId, exePath: exePath, kindId: kindId);

  // Stands in for FileActions.resolveShortcuts (Windows WScript.Shell), which
  // can't run on Linux CI: maps each .lnk name to a fixed target.
  Future<Map<String, String>> Function(List<String>) resolver(
          Map<String, String> byName) =>
      (paths) async => {
            for (final path in paths)
              if (byName[p.basename(path)] != null)
                path: byName[p.basename(path)]!,
          };

  group('folder scan', () {
    test('finds every known kind at any depth', () async {
      touch('RetroArch/retroarch.exe');
      touch('a/b/c/d/PCSX2/bin/pcsx2-qt.exe');
      touch('Dolphin/DolphinQt.exe');

      final found = await findEmulators(root);

      expect(found.map((e) => e.kindId).toSet(),
          {'retroarch', 'pcsx2', 'dolphin'});
    });

    test('ignores files that only share a name with an emulator', () async {
      touch('RetroArch/retroarch.cfg');
      touch('RetroArch/retroarch.log');
      touch('RetroArch/retroarch');
      touch('Tools/7zip.exe');

      expect(await findEmulators(root), isEmpty);
    });

    test('lists every copy, the shallowest first', () async {
      touch('Dolphin/backups/old/Dolphin.exe');
      touch('Dolphin/Dolphin.exe');

      final found = await findEmulators(root);

      expect(found.map((e) => p.basename(p.dirname(e.exePath))),
          ['Dolphin', 'old']);
    });

    test('builds side by side are one install, 64-bit preferred', () async {
      // The 64 in the folder says nothing about either build.
      touch('Win64/PPSSPPWindows.exe');
      touch('Win64/PPSSPPWindows64.exe');

      final found = await findEmulators(root);

      expect(found.map((e) => p.basename(e.exePath)), ['PPSSPPWindows64.exe']);
    });

    test('missing folder returns nothing instead of throwing', () async {
      expect(
          await findEmulators(Directory(p.join(root.path, 'nope'))), isEmpty);
    });
  });

  group('searchPlaces', () {
    EmulatorPlace place(String relative,
            {int depth = 2,
            EmulatorSource source = EmulatorSource.folder,
            bool bare = false}) =>
        EmulatorPlace(p.joinAll([root.path, ...relative.split('/')]),
            depth: depth, source: source, bare: bare);

    test('stops at the depth of the place', () async {
      touch('programs/xemu/xemu.exe');
      touch('programs/a/b/c/Cemu.exe');

      final found = await searchPlaces([place('programs')]);

      expect(found.map((e) => e.kindId), ['xemu']);
    });

    test('goes on past a place it cannot read', () async {
      touch('programs/xemu/xemu.exe');

      final found = await searchPlaces([place('nope'), place('programs')]);

      expect(found, hasLength(1));
    });

    test('a crowded place does not use up the next one', () async {
      for (var i = 0; i < 5; i++) {
        touch('roms/game$i.bin');
      }
      touch('programs/xemu/xemu.exe');

      final found = await searchPlaces([place('roms'), place('programs')],
          maxFiles: 3);

      expect(found, hasLength(1));
    });

    test('keeps what it found when the time is up', () async {
      touch('programs/xemu/xemu.exe');

      expect(
          await searchPlaces([place('programs')], timeLimit: Duration.zero),
          isEmpty);
      expect(
          await searchPlaces([place('programs')],
              timeLimit: const Duration(minutes: 1)),
          hasLength(1));
    });

    test('a program reached from two places is listed once', () async {
      touch('programs/xemu/xemu.exe');

      final found =
          await searchPlaces([place('programs'), place('programs/xemu')]);

      expect(found, hasLength(1));
    });

    test('takes Linux programs by exact name in bare places only', () async {
      touch('bin/org.DolphinEmu.dolphin-emu');
      touch('bin/org.kde.dolphin');
      touch('bin/dolphin');

      final found = await searchPlaces(
          [place('bin', source: EmulatorSource.flatpak, bare: true)]);

      expect(p.basename(found.single.exePath), 'org.DolphinEmu.dolphin-emu');
      expect(found.single.source, EmulatorSource.flatpak);
      expect(await searchPlaces([place('bin')]), isEmpty);
    });

    test('follows links to programs, not dead ones', () async {
      final real = touch('app/files/start');
      Directory(p.join(root.path, 'bin')).createSync();
      Link(p.join(root.path, 'bin', 'net.pcsx2.PCSX2')).createSync(real.path);
      Link(p.join(root.path, 'bin', 'app.xemu.xemu'))
          .createSync(p.join(root.path, 'gone'));

      final found = await searchPlaces([place('bin', bare: true)]);

      expect(found.map((e) => e.kindId), ['pcsx2']);
      // The link is what gets started and what survives an update.
      expect(p.basename(found.single.exePath), 'net.pcsx2.PCSX2');
    },
        // Making links needs a privilege on Windows.
        skip: Platform.isWindows);

    group('shortcuts', () {
      Future<List<FoundEmulator>> search(Map<String, String> targets) {
        for (final lnk in targets.keys) {
          touch('desktop/$lnk');
        }
        return searchPlaces([
          place('desktop', source: EmulatorSource.shortcut),
          place('programs'),
        ], resolveShortcuts: resolver(targets));
      }

      test('stores the target, and ranks it first', () async {
        final shallow = touch('programs/Dolphin.exe');
        final target = touch('elsewhere/deep/down/Dolphin-x64/Dolphin.exe');

        final found = await search({'My emulator.lnk': target.path});

        expect(found.map((e) => e.exePath), [target.path, shallow.path]);
        expect(found.first.source, EmulatorSource.shortcut);
      });

      test('ignores generic launchers and programs that are gone', () async {
        // EmuDeck's Start menu shortcuts start powershell.exe with a script.
        final shell = touch('system/powershell.exe');

        expect(
            await search({
              'dolphin.lnk': shell.path,
              'xemu.lnk': p.join(root.path, 'gone', 'xemu.exe'),
            }),
            isEmpty);
      });

      test('a portable copy kept on the desktop counts too', () async {
        touch('desktop/melonDS/melonDS.exe');

        final found = await search({});

        expect(found.single.kindId, 'melonds');
        expect(found.single.source, EmulatorSource.folder);
      });
    });
  });

  group('offersFor', () {
    Future<List<EmulatorOffer>> offers(
      List<FoundEmulator> found,
      List<Emulator> existing, [
      Map<String, ExeState> states = const {},
    ]) =>
        offersFor(found, existing,
            stateOf: (path) async => states[path] ?? ExeState.present);

    const xemu = FoundEmulator('xemu', r'D:\Emulators\xemu\xemu.exe');
    const cemu = FoundEmulator('cemu', r'D:\Emulators\cemu\Cemu.exe');

    test('leaves out programs already added, whatever the case', () async {
      final result = await offers(
          [xemu, cemu], [added('xemu', r'd:\emulators\XEMU\xemu.exe')]);

      expect(result.map((o) => o.found.kindId), ['cemu']);
    });

    test('offers a second copy of an added kind as new', () async {
      final result =
          await offers([xemu], [added('xemu', r'C:\other\xemu.exe')]);

      expect(result.single.moved, isNull);
      expect(result.single.savedDriveMissing, isFalse);
    });

    test('a found path replaces a saved one that is gone, listed first',
        () async {
      final result = await offers(
        [cemu, xemu],
        [added('xemu', r'C:\old\xemu.exe', id: 'kept')],
        {r'C:\old\xemu.exe': ExeState.missing},
      );

      expect(result.map((o) => o.moved?.id), ['kept', null]);
    });

    test('never repoints an emulator whose drive is not connected', () async {
      final result = await offers([xemu], [added('xemu', r'F:\xemu\xemu.exe')],
          {r'F:\xemu\xemu.exe': ExeState.driveMissing});

      expect(result.single.moved, isNull);
      expect(result.single.savedDriveMissing, isTrue);
    });

    test('names a copy after its folder only when that tells it apart',
        () async {
      const dolphin = FoundEmulator('dolphin', r'D:\e\Dolphin-x64\Dolphin.exe');
      const fork = FoundEmulator('dolphin', r'D:\e\PrimeHack\Dolphin.exe');

      expect((await offers([dolphin, fork], [])).map((o) => o.name),
          ['Dolphin', 'Dolphin (PrimeHack)']);
      expect((await offers([fork], [])).single.name, 'Dolphin');
    });

    test('accepting a moved one keeps its id and its systems', () async {
      SharedPreferences.setMockInitialValues({});
      const old = r'C:\old\PPSSPPWindows64.exe';
      await EmulatorStore.addEmulator(added('ppsspp', old, id: 'kept'));

      final result = await offers(
        [const FoundEmulator('ppsspp', r'D:\new\PPSSPPWindows64.exe')],
        await EmulatorStore.emulators(),
        {old: ExeState.missing},
      );
      await result.single.accept();

      final saved = (await EmulatorStore.emulators()).single;
      expect(saved.id, 'kept');
      expect(saved.exePath, r'D:\new\PPSSPPWindows64.exe');
      expect((await EmulatorStore.connectedEmulator(41))?.id, 'kept');
    });

    test('accepting a new one adds it and connects its systems', () async {
      SharedPreferences.setMockInitialValues({});

      await (await offers([xemu], [])).single.accept();

      expect((await EmulatorStore.connectedEmulator(-6))?.exePath,
          xemu.exePath);
    });
  });

  group('android', () {
    InstalledApp app(String package, String label) =>
        InstalledApp(package: package, label: label, known: true);

    test('maps recognised packages to kinds and keeps the app label', () {
      final found = emulatorsFromApps([
        app('com.retroarch', 'RetroArch'),
        app('org.ppsspp.ppsspp', 'PPSSPP'),
      ]);

      expect(found.map((e) => e.kindId), ['retroarch', 'ppsspp']);
      expect(found.first.name, 'RetroArch');
      // Android launches by package, so that's what exePath carries.
      expect(found.first.exePath, 'com.retroarch');
      expect(found.map((e) => e.id).toSet().length, 2); // unique ids
    });

    test('skips apps that are not known emulators', () {
      expect(emulatorsFromApps([app('com.whatsapp', 'WhatsApp')]), isEmpty);
    });

    test('takes one app per kind', () {
      final found = emulatorsFromApps([
        app('com.retroarch', 'RetroArch'),
        app('com.retroarch.aarch64', 'RetroArch (AArch64)'),
      ]);

      expect(found, hasLength(1));
      expect(found.single.name, 'RetroArch');
    });

    test('skips kinds the user already added', () {
      final found = emulatorsFromApps([
        app('com.retroarch', 'RetroArch'),
        app('org.dolphinemu.dolphinemu', 'Dolphin'),
      ], existing: [
        Emulator(
            id: '1',
            name: 'RetroArch',
            exePath: 'com.retroarch',
            kindId: 'retroarch'),
      ]);

      expect(found.map((e) => e.kindId), ['dolphin']);
    });
  });
}
