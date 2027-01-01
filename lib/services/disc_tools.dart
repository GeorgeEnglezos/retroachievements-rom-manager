import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'disc_decompressor.dart';
import 'flatpak_host.dart';
import 'log_service.dart';
import 'pref_keys.dart';

/// The programs that convert discs: Dolphin's DolphinTool and MAME's chdman.
/// RARM ships neither; it starts the user's own.

/// Where chdman's official builds are.
const mameReleasesUrl = 'https://github.com/mamedev/mame/releases/latest';

/// What is at a path the user says is chdman.
enum ChdmanCheck { ok, notChdman, tooOld }

/// The user's chdman, or null. Package managers on Linux and macOS put it in a
/// known place, so there it is found without asking.
Future<String?> chdmanPath() async {
  if (!DiscDecompressor.isSupportedPlatform) return null;
  final prefs = await SharedPreferences.getInstance();
  final chosen = prefs.getString(PrefKeys.chdmanPath);
  if (chosen != null && await programExists(chosen)) return chosen;
  return findOnPath('chdman');
}

/// Where a package manager put [program], on Linux and macOS.
Future<String?> findOnPath(String program) async {
  if (Platform.isWindows) return null;
  final path = (await hostEnvironment())['PATH'] ?? '';
  for (final dir in {
    ...path.split(':').where(p.isAbsolute),
    '/usr/bin',
    '/usr/local/bin',
    '/opt/homebrew/bin',
  }) {
    final file = p.join(dir, program);
    if (await programExists(file)) return file;
  }
  return null;
}

/// Checks that [path] is a chdman RARM can use, and remembers it if so.
Future<ChdmanCheck> chooseChdman(String path) async {
  final host = hostPath(path);
  // A new file name may be anything at all; only one that looks right is run.
  if (!p.basenameWithoutExtension(host).toLowerCase().startsWith('chdman')) {
    return ChdmanCheck.notChdman;
  }
  final run = await ToolRun.start(host, const []);
  await run.exitCode.timeout(const Duration(seconds: 20), onTimeout: () {
    run.stop();
    return -1;
  });
  final check = chdmanCheck(run.output);
  if (check == ChdmanCheck.ok) {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefKeys.chdmanPath, host);
  }
  return check;
}

/// Reads the help text chdman prints when started without a command.
ChdmanCheck chdmanCheck(String output) {
  if (!output.contains('createcd')) return ChdmanCheck.notChdman;
  // Needed for PS2 and PSP; older ones only know CDs.
  return output.contains('createdvd') ? ChdmanCheck.ok : ChdmanCheck.tooOld;
}

final _percent = RegExp(r'([\d.]+)% complete');

/// The share done that [text], a piece of chdman's output, last reports.
double? chdmanProgress(String text) {
  final last = _percent.allMatches(text).lastOrNull;
  final value = last == null ? null : double.tryParse(last[1]!);
  return value == null ? null : (value / 100).clamp(0.0, 1.0);
}

/// One run of a converter.
class ToolRun {
  final Process _process;
  final _output = StringBuffer(), _errors = StringBuffer();
  late final Future<int> exitCode;
  bool stopped = false;

  ToolRun._(this._process, void Function(double)? onProgress) {
    Future<void> read(Stream<List<int>> stream, StringBuffer into) => stream
        // The text isn't guaranteed to be UTF-8.
        .transform(const Utf8Decoder(allowMalformed: true))
        // Also splits at the lone \r chdman rewrites its progress line with.
        .transform(const LineSplitter())
        .forEach((text) {
          final done = chdmanProgress(text);
          if (done != null) {
            onProgress?.call(done);
          } else {
            into.writeln(text);
          }
        })
        .catchError((_) {});
    final streams = [
      read(_process.stdout, _output),
      read(_process.stderr, _errors),
    ].wait;
    exitCode = _process.exitCode.then((code) async {
      await streams;
      return code;
    });
  }

  /// What it printed but the progress, errors left out.
  String get answer => _output.toString().trim();

  /// Everything it printed but the progress.
  String get output => '$_output$_errors'.trim();

  static Future<ToolRun> start(String program, List<String> args,
      {void Function(double)? onProgress}) async {
    LogService.info('DiscTools', 'Running $program ${args.join(' ')}');
    final process = inFlatpak
        ? await Process.start('flatpak-spawn', hostArgs(program, args))
        : await Process.start(program, args);
    return ToolRun._(process, onProgress);
  }

  void stop() {
    stopped = true;
    // flatpak-spawn passes this on to the program outside the sandbox.
    _process.kill();
  }
}
