import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'log_service.dart';

/// Whether RARM itself runs as a Flatpak. Emulators then live outside its
/// sandbox, so they are looked up and started on the computer ("the host")
/// with flatpak-spawn. That needs `--talk-name=org.freedesktop.Flatpak` in the
/// Flatpak manifest.
final bool inFlatpak =
    Platform.isLinux && File('/.flatpak-info').existsSync();

/// The arguments for flatpak-spawn that run [program] on the computer, from
/// [workdir]. Without one it starts in `/`, since the sandbox's own folder may
/// not exist out there. No `--watch-bus`: it would close the emulator together
/// with RARM.
List<String> hostArgs(String program, List<String> args, {String? workdir}) =>
    ['--host', '--directory=${workdir ?? '/'}', program, ...args];

Future<ProcessResult> _runOnHost(String program, List<String> args) =>
    Process.run('flatpak-spawn', hostArgs(program, args));

/// The computer's folders the sandbox replaces with its own. Flatpak shows the
/// real ones under /run/host.
final _replaced = RegExp(r'^/(usr|bin|sbin|lib|lib32|lib64)(?=/|$)');

/// Where the sandbox sees the computer's [path].
String sandboxPath(String path) =>
    _replaced.hasMatch(path) ? '/run/host$path' : path;

/// The computer's own name for [path], the reverse of [sandboxPath].
String hostPath(String path) {
  final inner = path.startsWith('/run/host/') ? path.substring(9) : path;
  return _replaced.hasMatch(inner) ? inner : path;
}

/// Whether the program at [path] exists. Asked outside the sandbox in a
/// Flatpak, where links to folders the sandbox replaces work too.
Future<bool> programExists(String path) async {
  if (!inFlatpak) return File(path).exists();
  try {
    return (await _runOnHost('test', ['-e', path])).exitCode == 0;
  } on ProcessException catch (e) {
    LogService.error('FlatpakHost/exists', 'Failed for $path', err: e);
    return false;
  }
}

/// [path] with every link followed. Throws an [IOException] when it leads
/// nowhere.
String resolveProgram(String path) {
  if (!inFlatpak) return File(path).resolveSymbolicLinksSync();
  // ponytail: blocks for one short call per emulator; make it async if the
  // search ever stutters.
  final result =
      Process.runSync('flatpak-spawn', hostArgs('readlink', ['-e', path]));
  if (result.exitCode != 0) {
    throw FileSystemException('Cannot resolve on the computer', path);
  }
  return const LineSplitter().convert(result.stdout as String).first;
}

/// The computer's environment. A Flatpak's own PATH and XDG_DATA_HOME point
/// into its sandbox.
Future<Map<String, String>> hostEnvironment() async {
  if (!inFlatpak) return Platform.environment;
  try {
    final result = await _runOnHost('env', ['-0']);
    if (result.exitCode == 0) return parseEnvironment(result.stdout as String);
    LogService.error('FlatpakHost/environment',
        'exit=${result.exitCode}: ${result.stderr}');
  } catch (e) {
    LogService.error('FlatpakHost/environment', 'Failed', err: e);
  }
  return const {};
}

/// Reads `env -0` output: NAME=value entries, each ended by a zero byte.
Map<String, String> parseEnvironment(String output) => {
      for (final entry in output.split('\u0000'))
        if (entry.indexOf('=') case final eq when eq > 0)
          entry.substring(0, eq): entry.substring(eq + 1),
    };

/// Starts [program] on the computer, detached. flatpak-spawn itself always
/// starts, so a missing or non-runnable program is caught up front.
Future<bool> startOnHost(String program, List<String> args) async {
  final absolute = p.isAbsolute(program);
  if (absolute) {
    final check = await _runOnHost('test', ['-x', program]);
    if (check.exitCode != 0) {
      LogService.error('FlatpakHost/start',
          'Not a runnable program on the computer: $program ${check.stderr}');
      return false;
    }
  }
  await Process.start(
      'flatpak-spawn',
      hostArgs(program, args, workdir: absolute ? p.dirname(program) : null),
      mode: ProcessStartMode.detached);
  return true;
}
