import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/console_map.dart';
import 'package:rarm/services/emulator_catalog.dart';

String? flag(String kind, {String exe = 'emu.exe', bool fullscreen = true}) =>
    EmulatorCatalog.screenFlag(kind, exe, fullscreen: fullscreen);

void main() {
  group('detectKind', () {
    test('matches Dolphin and PCSX2 and PPSSPP', () {
      expect(EmulatorCatalog.detectKind(r'C:\e\Dolphin.exe'), 'dolphin');
      expect(EmulatorCatalog.detectKind(r'C:\e\DolphinQt.exe'), 'dolphin');
      expect(EmulatorCatalog.detectKind(r'C:\e\pcsx2-qt.exe'), 'pcsx2');
      expect(EmulatorCatalog.detectKind(r'C:\e\PPSSPPWindows64.exe'), 'ppsspp');
    });
    test('unknown exe falls back to custom', () {
      expect(EmulatorCatalog.detectKind(r'C:\e\weird.exe'), 'custom');
    });
    test('matches the standalone (non-RetroArch) emulators by exe name', () {
      // Real exe names from an EmuDeck install (the shortcut targets).
      const cases = {
        r'C:\e\azahar\azahar.exe': 'azahar',
        r'C:\e\melonDS\melonDS.exe': 'melonds',
        r'C:\e\cemu\Cemu.exe': 'cemu',
        r'C:\e\Ryujinx\Ryujinx.exe': 'ryujinx',
        r'C:\e\citron\citron.exe': 'citron',
        r'C:\e\eden-windows-msvc\eden.exe': 'eden',
        r'C:\e\RPCS3\rpcs3.exe': 'rpcs3',
        r'C:\e\ShadPS4-qt\shadPS4QtLauncher.exe': 'shadps4',
        r'C:\e\Vita3K\Vita3K.exe': 'vita3k',
        r'C:\e\xemu\xemu.exe': 'xemu',
        r'C:\e\xenia\xenia_canary.exe': 'xenia',
      };
      cases.forEach((path, kind) =>
          expect(EmulatorCatalog.detectKind(path), kind, reason: path));
    });
    test('matches the newer additions and not their downloads or launchers', () {
      const programs = {
        'eglantine.exe': 'eglantine',
        'lichii.exe': 'lichii',
        'SharpEmu.exe': 'sharpemu',
        'kyty_emulator.exe': 'kytyps5',
        'kyty_launcher.exe': 'custom',
        'mGBA.exe': 'mgba',
        'flycast.exe': 'flycast',
        'snes9x-x64.exe': 'snes9x',
        'RASnes9x.exe': 'snes9x',
        'EmuHawk.exe': 'bizhawk',
        'mednafen.exe': 'mednafen',
        'mednaffe.exe': 'custom',
        'mame.exe': 'mame',
        'mame0273b_64bit.exe': 'custom',
        'RALibretro.exe': 'ralibretro',
        'RANes.exe': 'ranes',
        'RAVisualBoyAdvance-M.exe': 'ravba',
        'RAProject64.exe': 'raproject64',
        'RAmeka.exe': 'rameka',
        'RAppleWin.exe': 'rapplewin',
        'RAQUASI88.exe': 'raquasi88',
        'WinArcadia-x64.exe': 'winarcadia',
        'SkyEmu-v5-Windows.exe': 'skyemu',
        'Mesen.exe': 'mesen',
        'ares.exe': 'ares',
        'Project64.exe': 'project64',
        'visualboyadvance-m.exe': 'vbam',
        'sameboy.exe': 'sameboy',
        'DeSmuME_0.9.13_x64.exe': 'desmume',
        'Stella.exe': 'stella',
        'openmsx.exe': 'openmsx',
        'Play.exe': 'play',
        'playnite.exe': 'custom',
      };
      for (final MapEntry(key: name, value: kind) in programs.entries) {
        expect(EmulatorCatalog.detectKind('C:\\e\\$name'), kind, reason: name);
      }
    });
    test('matches AppImages, whose names carry a version', () {
      const cases = {
        'pcsx2-v2.9.275-linux-appimage-x64-Qt.AppImage': 'pcsx2',
        'DuckStation-x64.AppImage': 'duckstation',
        'PPSSPP-v2.0.2-anylinux-x86_64.AppImage': 'ppsspp',
        'azahar.AppImage': 'azahar',
        'Cemu-2.6-x86_64.AppImage': 'cemu',
        'Vita3K-x86_64.AppImage': 'vita3k',
        'xemu-0.8.141-8-gaebf21894f-x86_64.AppImage': 'xemu',
        'rpcs3-v0.0.30-1-abcdef12_linux64.AppImage': 'rpcs3',
        'Dolphin_Emulator-2512-x86_64.AppImage': 'dolphin',
        'Eden-Linux-v0.0.3-amd64.AppImage': 'eden',
      };
      cases.forEach((name, kind) => expect(
          EmulatorCatalog.detectKind('/home/user/Applications/$name'), kind,
          reason: name));
    });
    test('matches Flatpak ids and Linux program names whole', () {
      const cases = {
        'org.libretro.RetroArch': 'retroarch',
        'org.DolphinEmu.dolphin-emu': 'dolphin',
        'net.kuribo64.melonDS': 'melonds',
        'PPSSPPSDL': 'ppsspp',
        'dolphin-emu': 'dolphin',
      };
      cases.forEach((name, kind) => expect(
          EmulatorCatalog.detectKind('/usr/bin/$name'), kind,
          reason: name));
    });
    test('leaves namesakes and helper programs alone', () {
      for (final path in [
        '/usr/bin/dolphin', // KDE's file manager
        '/var/lib/flatpak/exports/bin/org.kde.dolphin',
        '/usr/bin/retroarch-cg2glsl',
        '/home/user/Applications/edenred.AppImage',
        r'C:\e\citron\citron-cmd.exe',
        r'C:\e\eden\eden-cli.exe',
        r'C:\e\azahar\azahar-room.exe',
        r'C:\e\Dolphin-x64\DolphinTool.exe',
        r'C:\e\duckstation-windows-x64-installer.exe',
        r'C:\e\CemuHook.exe',
      ]) {
        expect(EmulatorCatalog.detectKind(path), 'custom', reason: path);
      }
    });
  });

  group('detectKindFromPackage', () {
    test('maps known emulator packages to their kind', () {
      expect(EmulatorCatalog.detectKindFromPackage('com.retroarch'), 'retroarch');
      expect(EmulatorCatalog.detectKindFromPackage('org.ppsspp.ppsspp'), 'ppsspp');
      expect(
          EmulatorCatalog.detectKindFromPackage('com.github.stenzek.duckstation'),
          'duckstation');
      expect(EmulatorCatalog.detectKindFromPackage('org.dolphinemu.dolphinemu'),
          'dolphin');
    });
    test('unknown package falls back to custom', () {
      expect(EmulatorCatalog.detectKindFromPackage('com.georgeenglezos.notes'), 'custom');
    });
    test('forks are matched by pattern, not by an exact package', () {
      // Package ids the map has never seen. Only com.armsx3 is a real one
      // (confirmed on a device); the rest are stand-ins for the shape a fork
      // takes, since the point is that the matcher doesn't need the real id.
      const forks = {
        'com.armsx3': 'pcsx2',
        'xyz.aethersx2.someotherfork': 'pcsx2',
        'me.magnum.melonds.nightly': 'melonds',
        'org.citra.emu': 'azahar',
        'io.github.azahar_emu.azahar': 'azahar',
        'org.dolphinemu.mmjr': 'dolphin',
        'org.ppsspp.ppssppgold.beta': 'ppsspp',
        // Free and paid apps, and one family told apart by its suffix.
        'it.dbtecno.pizzaboy': 'pizzaboyc',
        'it.dbtecno.pizzaboypro': 'pizzaboyc',
        'it.dbtecno.pizzaboygba': 'pizzaboya',
        'it.dbtecno.pizzaboygbapro': 'pizzaboya',
        'it.dbtecno.pizzaboyscbasic': 'pizzaboysc',
        'org.devmiyax.yabasanshioro2': 'yabasanshiro',
        'org.devmiyax.yabasanshioro2.pro': 'yabasanshiro',
      };
      for (final entry in forks.entries) {
        expect(EmulatorCatalog.detectKindFromPackage(entry.key), entry.value,
            reason: entry.key);
      }
    });
    test('patterns are specific enough to leave ordinary apps alone', () {
      // Ordinary words show up inside app ids, so the patterns are
      // 'dolphinemu' and 'org.citra' rather than 'dolphin' and 'citra'.
      // com.edenred.eq.myedenred is a real app off a test device: it's why a
      // bare 'eden' pattern (for the Eden emulator) would be unsafe.
      for (final pkg in [
        'com.dolphin.browser',
        'com.citra.bank',
        'com.edenred.eq.myedenred',
        'mobi.infolife.appbackup',
      ]) {
        expect(EmulatorCatalog.detectKindFromPackage(pkg), 'custom',
            reason: pkg);
      }
    });
  });

  group('defaultArgsFor', () {
    test('RetroArch builds -L core path next to the exe', () {
      final args = EmulatorCatalog.defaultArgsFor(
          4, 'retroarch', r'C:\RetroArch-Win64\retroarch.exe');
      // Windows path context: matches how the catalog builds core paths so the
      // expectation holds on any host (including Linux CI).
      final dll =
          p.windows.join(r'C:\RetroArch-Win64', 'cores', 'gambatte_libretro.dll');
      expect(args, '-L "$dll" "{file.path}"');
    });
    test('RetroArch gets a bare core name off Windows', () {
      // It looks that up in its own cores folder, wherever its Flatpak,
      // AppImage or distribution put it.
      expect(
          EmulatorCatalog.defaultArgsFor(4, 'retroarch',
              '/var/lib/flatpak/exports/bin/org.libretro.RetroArch'),
          '-L gambatte "{file.path}"');
    });
    test('RetroArch returns null for a console with no core', () {
      expect(EmulatorCatalog.defaultArgsFor(999, 'retroarch', r'C:\r\ra.exe'),
          isNull);
    });
    test('standalone returns the kind args template', () {
      expect(EmulatorCatalog.defaultArgsFor(16, 'dolphin', r'C:\e\Dolphin.exe'),
          '--exec="{file.path}" --batch');
    });
  });

  group('standalone launch args', () {
    // These verified args are the whole point of the kind, so they get pinned.
    test('Cemu boots with -g and goes fullscreen with -f', () {
      expect(EmulatorCatalog.defaultArgsFor(-2, 'cemu', r'C:\e\Cemu.exe'),
          '-g "{file.path}"');
      expect(flag('cemu'), '-f');
    });
    test('xemu boots an ISO with -dvd_path and -full-screen', () {
      expect(EmulatorCatalog.defaultArgsFor(-6, 'xemu', r'C:\e\xemu.exe'),
          '-dvd_path "{file.path}"');
      expect(flag('xemu'), '-full-screen');
    });
    test('path-only kinds pass just the quoted ROM', () {
      for (final kind in ['rpcs3', 'xenia', 'vita3k', 'azahar', 'ryujinx']) {
        expect(EmulatorCatalog.defaultArgsFor(-3, kind, r'C:\e\emu.exe'),
            '"{file.path}"', reason: kind);
      }
    });
  });

  group('emulators that differ per console', () {
    test('Mednafen is told the module', () {
      expect(EmulatorCatalog.defaultArgsFor(7, 'mednafen', 'mednafen.exe'),
          '-force_module nes "{file.path}"');
      expect(EmulatorCatalog.defaultArgsFor(2, 'mednafen', 'mednafen.exe'),
          isNull); // no N64
    });
    test('ares is told the system', () {
      expect(EmulatorCatalog.defaultArgsFor(7, 'ares', 'ares.exe'),
          '--system "Famicom" "{file.path}"');
      expect(EmulatorCatalog.defaultArgsFor(21, 'ares', 'ares.exe'), isNull);
    });
    test('RALibretro is told the core and the console', () {
      expect(EmulatorCatalog.defaultArgsFor(29, 'ralibretro', 'RALibretro.exe'),
          '--core bluemsx_libretro --system 29 --game "{file.path}"');
    });
    test('every console a kind is offered for has a start command', () {
      for (final kind in EmulatorCatalog.kinds) {
        for (final id in EmulatorCatalog.consolesForKind(kind.id)) {
          expect(EmulatorCatalog.defaultArgsFor(id, kind.id, 'emu.exe'),
              isNotNull, reason: '${kind.id} for $id');
        }
      }
    });
  });

  test('every console has an emulator to start it with', () {
    expect([
      for (final id in [
        ...ConsoleMap.consoleNames.keys,
        ...ConsoleMap.displayNames.keys,
      ])
        if (EmulatorCatalog.kindsForConsole(id).isEmpty) id,
    ], isEmpty);
  });

  test('every emulator can be picked for some console', () {
    expect([
      for (final kind in EmulatorCatalog.kinds)
        if (EmulatorCatalog.consolesForKind(kind.id).isEmpty) kind.id,
    ], isEmpty);
    // melonDS is the default for DSi only, so the check above misses DS.
    expect(EmulatorCatalog.kindsForConsole(18), contains('melonds'));
  });

  group('fullscreenFlag', () {
    test('MAME needs telling to stay in a window instead', () {
      expect(flag('mame'), isNull);
      expect(flag('mame', fullscreen: false), '-window');
      expect(flag('mgba', fullscreen: false), isNull);
    });
    test('Snes9x has one only on Windows', () {
      expect(flag('snes9x', exe: r'C:\e\snes9x-x64.exe'), '-fullscreen');
      expect(flag('snes9x', exe: '/usr/bin/snes9x-gtk'), isNull);
    });
    test('returns the per-kind flag', () {
      expect(flag('retroarch'), '-f');
      expect(flag('pcsx2'), '-fullscreen');
      expect(flag('ppsspp'), '--fullscreen');
    });
    test('is null for kinds without a CLI fullscreen flag', () {
      expect(flag('dolphin'), isNull);
      expect(flag('custom'), isNull);
    });

    test('the flag is never baked into the default args', () {
      // It is applied at launch time from the user's preference instead.
      expect(EmulatorCatalog.defaultArgsFor(21, 'pcsx2', r'C:\e\pcsx2-qt.exe'),
          isNot(contains('fullscreen')));
      expect(
          EmulatorCatalog.defaultArgsFor(
              41, 'ppsspp', r'C:\e\PPSSPPWindows64.exe'),
          isNot(contains('fullscreen')));
    });
  });
}
