import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'emulator_catalog.dart';
import 'flatpak_host.dart';
import 'log_service.dart';

/// Where a found emulator turned up. [folder] covers a plain program folder
/// and the folder scan, which need no label of their own.
enum EmulatorSource { shortcut, emuDeck, steam, flatpak, appImage, folder }

/// One folder to search, [depth] folder levels down (null for all of them).
/// [bare] places hold Linux programs without an extension, matched by exact
/// name.
class EmulatorPlace {
  final String path;
  final int? depth;
  final EmulatorSource source;
  final bool bare;

  const EmulatorPlace(this.path,
      {this.depth = 2, this.source = EmulatorSource.folder, this.bare = false});
}

/// What only Windows itself can answer: the user's shortcut folders (moved by
/// OneDrive, or named in their language), the fixed drives and Steam's folder.
class WindowsFolders {
  final List<String> shortcuts;
  final List<String> drives;
  final String? steam;

  const WindowsFolders(
      {this.shortcuts = const [], this.drives = const [], this.steam});

  /// Reads the `name|value` lines [_script] prints.
  factory WindowsFolders.parse(String output) {
    final values = <String, List<String>>{};
    for (final line in const LineSplitter().convert(output)) {
      final bar = line.indexOf('|');
      final value = line.substring(bar + 1).trim();
      if (bar < 1 || value.isEmpty) continue;
      (values[line.substring(0, bar)] ??= []).add(value);
    }
    return WindowsFolders(
      shortcuts: values['shortcuts'] ?? const [],
      drives: values['drive'] ?? const [],
      steam: values['steam']?.first,
    );
  }

  // Fixed drives only: a sleeping network drive can stall a search for long.
  static const _script = r'''
[Console]::OutputEncoding = [Text.Encoding]::UTF8
foreach ($f in 'Desktop','CommonDesktopDirectory','Programs','CommonPrograms') {
  'shortcuts|' + [Environment]::GetFolderPath($f)
}
[IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { 'drive|' + $_.Name }
'steam|' + (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
exit 0''';

  static Future<WindowsFolders> read() async {
    try {
      final result = await Process.run(
          'powershell', ['-NoProfile', '-Command', _script],
          stdoutEncoding: utf8);
      if (result.exitCode == 0) {
        return WindowsFolders.parse(result.stdout as String);
      }
      LogService.error('EmulatorPlaces/windows',
          'exit=${result.exitCode}: ${result.stderr}');
    } catch (e) {
      LogService.error('EmulatorPlaces/windows', 'Failed', err: e);
    }
    return const WindowsFolders();
  }
}

/// Steam's library folders, from the text of its libraryfolders.vdf.
List<String> steamLibraries(String vdf) => [
      for (final m in RegExp(r'"path"\s+"([^"]+)"').allMatches(vdf))
        m[1]!.replaceAll(r'\\', r'\'),
    ];

/// The usual places on Windows, the likeliest first since the search has a
/// time limit. Portable copies are mostly reached through their shortcuts.
List<EmulatorPlace> windowsEmulatorPlaces(
  Map<String, String> env,
  WindowsFolders folders, {
  List<String> steamLibraries = const [],
}) {
  final w = p.windows;
  final local = env['LOCALAPPDATA'];
  final roaming = env['APPDATA'];
  return [
    for (final path in [
      ...folders.shortcuts,
      if (roaming != null)
        w.join(roaming, r'Microsoft\Internet Explorer\Quick Launch',
            r'User Pinned\TaskBar'),
    ])
      EmulatorPlace(path, source: EmulatorSource.shortcut),
    if (roaming != null)
      EmulatorPlace(w.join(roaming, 'EmuDeck', 'Emulators'),
          source: EmulatorSource.emuDeck),
    for (final library in steamLibraries)
      EmulatorPlace(w.join(library, 'steamapps', 'common', 'RetroArch'),
          depth: 0, source: EmulatorSource.steam),
    for (final path in {
      env['ProgramFiles'], env['ProgramFiles(x86)'],
      if (local != null) w.join(local, 'Programs'),
      roaming,
    })
      if (path != null && path.isNotEmpty) EmulatorPlace(path),
    for (final drive in folders.drives)
      for (final name in const [
        'RetroArch', 'RetroArch-Win64', 'Emulators', 'Emulation', 'EmuDeck',
        r'LaunchBox\Emulators',
      ])
        EmulatorPlace(w.join(drive, name)),
    // By far the most crowded one.
    if (local != null) EmulatorPlace(local),
  ];
}

/// The usual places on Linux: Flatpak's launch scripts (which run like any
/// program), AppImage folders and everything on PATH, which also covers Snap
/// and NixOS.
List<EmulatorPlace> linuxEmulatorPlaces(Map<String, String> env) {
  final x = p.posix;
  final home = env['HOME'];
  final data = env['XDG_DATA_HOME'] ??
      (home == null ? null : x.join(home, '.local', 'share'));
  return [
    for (final root in ['/var/lib/flatpak', if (data != null) '$data/flatpak'])
      EmulatorPlace(x.join(root, 'exports', 'bin'),
          depth: 0, source: EmulatorSource.flatpak, bare: true),
    if (home != null)
      for (final name in const [
        'Applications', 'AppImages', '.local/bin', 'Downloads', 'Desktop',
      ])
        EmulatorPlace(x.join(home, name),
            depth: 1, source: EmulatorSource.appImage),
    for (final path in {
      ...?env['PATH']?.split(':'),
      '/usr/bin', '/usr/local/bin', '/usr/games',
      if (home != null) x.join(home, '.local', 'bin'),
    })
      if (x.isAbsolute(path)) EmulatorPlace(path, depth: 0, bare: true),
  ];
}

/// The usual places on this computer. Empty on macOS, where programs are .app
/// folders that RARM can't start yet.
Future<List<EmulatorPlace>> installedEmulatorPlaces() async {
  if (Platform.isLinux) return linuxEmulatorPlaces(await hostEnvironment());
  if (!Platform.isWindows) return const [];
  final folders = await WindowsFolders.read();
  var libraries = const <String>[];
  if (folders.steam case final steam?) {
    libraries = [p.windows.normalize(steam)];
    try {
      libraries = {
        ...libraries,
        ...steamLibraries(await File(
                p.windows.join(steam, 'steamapps', 'libraryfolders.vdf'))
            .readAsString()),
      }.toList();
    } on FileSystemException {
      // No list of extra libraries: Steam's own folder still gets searched.
    }
  }
  return windowsEmulatorPlaces(Platform.environment, folders,
      steamLibraries: libraries);
}

/// Whether a saved emulator can still be found where it was.
enum ExeState { present, missing, driveMissing }

/// Looks for [exePath]. A path on a drive, share or mount that isn't there
/// (or doesn't answer) is [ExeState.driveMissing], never [ExeState.missing]:
/// it comes back when the drive does.
Future<ExeState> exeState(String exePath) async {
  try {
    const patience = Duration(seconds: 2);
    if (await programExists(exePath).timeout(patience)) return ExeState.present;
    final mount = mountOf(exePath);
    if (mount == null) return ExeState.missing;
    // An unmounted Linux folder can stay behind empty.
    final dir = Directory(mount);
    final there = await dir.exists().timeout(patience) &&
        !await dir.list().isEmpty.timeout(patience);
    return there ? ExeState.missing : ExeState.driveMissing;
  } catch (_) {
    return ExeState.driveMissing; // timed out, or the drive refused to answer
  }
}

/// The removable root [path] lives on: `D:\`, `\\server\share`, or the Linux
/// mount folder. Null for a path on the system's own disk.
String? mountOf(String path) {
  final root = p.windows.rootPrefix(path);
  if (root.length > 1) return root;
  return RegExp(r'^(/run/media/[^/]+/[^/]+|/media/[^/]+/[^/]+|/mnt/[^/]+)/')
      .firstMatch(path)?[1];
}

/// Kind of the program at [path] found in [place], or null when it isn't one.
String? emulatorKindAt(String path, EmulatorPlace place) {
  final ext = p.windows.extension(path).toLowerCase();
  final kind = place.bare || ext == '.exe' || ext == '.appimage'
      ? EmulatorCatalog.detectKind(path)
      : EmulatorCatalog.customKindId;
  return kind == EmulatorCatalog.customKindId ? null : kind;
}
