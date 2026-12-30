import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/emulator_places.dart';

void main() {
  group('Windows places', () {
    const folders = WindowsFolders(
      shortcuts: [r'C:\Users\Sam\OneDrive\Schreibtisch'],
      drives: [r'C:\', r'G:\'],
    );
    final places = windowsEmulatorPlaces({
      'ProgramFiles': r'E:\Programme',
      'LOCALAPPDATA': r'C:\Users\Sam\AppData\Local',
      'APPDATA': r'C:\Users\Sam\AppData\Roaming',
    }, folders, steamLibraries: [r'G:\SteamLibrary']);
    EmulatorPlace at(String path) => places.firstWhere((e) => e.path == path);

    test('follow the user, not fixed paths', () {
      expect(at(r'C:\Users\Sam\OneDrive\Schreibtisch').source,
          EmulatorSource.shortcut);
      expect(at(r'C:\Users\Sam\AppData\Roaming\EmuDeck\Emulators').source,
          EmulatorSource.emuDeck);
      expect(at(r'G:\SteamLibrary\steamapps\common\RetroArch').source,
          EmulatorSource.steam);
      at(r'E:\Programme');
      at(r'G:\Emulators');
    });

    test('none is searched all the way down', () {
      expect(places.where((e) => e.depth == null), isEmpty);
    });

    test('a bare environment still gives a list', () {
      expect(windowsEmulatorPlaces({}, const WindowsFolders()), isEmpty);
    });
  });

  test('reads what Windows answers, blank values left out', () {
    final folders = WindowsFolders.parse('shortcuts|C:\\Users\\Zoë\\Bureau\r\n'
        'shortcuts|\r\ndrive|C:\\\r\ndrive|D:\\\r\nsteam|\r\n');

    expect(folders.shortcuts, [r'C:\Users\Zoë\Bureau']);
    expect(folders.drives, [r'C:\', r'D:\']);
    expect(folders.steam, isNull);
  });

  test('reads every Steam library', () {
    const vdf = r'''
"libraryfolders"
{
	"0" { "path"		"C:\\Program Files (x86)\\Steam" "label" "" }
	"1" { "path"		"G:\\SteamLibrary" }
}''';
    expect(steamLibraries(vdf),
        [r'C:\Program Files (x86)\Steam', r'G:\SteamLibrary']);
  });

  test('Linux places cover Flatpak, AppImages and PATH', () {
    final places = linuxEmulatorPlaces({
      'HOME': '/home/sam',
      'PATH': '/snap/bin:/usr/bin:relative',
    });
    final byPath = {for (final e in places) e.path: e};

    expect(byPath['/var/lib/flatpak/exports/bin']!.source,
        EmulatorSource.flatpak);
    expect(byPath['/home/sam/.local/share/flatpak/exports/bin']!.bare, isTrue);
    expect(byPath['/home/sam/Applications']!.source, EmulatorSource.appImage);
    expect(byPath['/snap/bin']!.bare, isTrue);
    expect(byPath, isNot(contains('relative')));
  });

  test('knows the drive or mount a path is on', () {
    expect(mountOf(r'F:\Emulators\xemu.exe'), r'F:\');
    expect(mountOf(r'\\nas\games\xemu.exe'), startsWith(r'\\nas\games'));
    expect(mountOf('/run/media/sam/SDCARD/a.AppImage'), '/run/media/sam/SDCARD');
    expect(mountOf('/mnt/games/a.AppImage'), '/mnt/games');
    expect(mountOf('/usr/bin/xemu'), isNull);
  });

  group('exeState', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('exe_state'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('tells a deleted program from a kept one', () async {
      final exe = File(p.join(dir.path, 'xemu.exe'))..writeAsStringSync('');

      expect(await exeState(exe.path), ExeState.present);
      exe.deleteSync();
      expect(await exeState(exe.path), ExeState.missing);
    });

    test('a drive that is not there is not a deleted program', () async {
      final gone = Platform.isWindows
          ? '${_freeDriveLetter()}:\\xemu\\xemu.exe'
          : '/mnt/rarm-no-such-mount/xemu.AppImage';

      expect(await exeState(gone), ExeState.driveMissing);
    });
  });
}

String _freeDriveLetter() => 'ZYXWVUTSRQPONMLKJIHGFED'
    .split('')
    .firstWhere((l) => !Directory('$l:\\').existsSync());
