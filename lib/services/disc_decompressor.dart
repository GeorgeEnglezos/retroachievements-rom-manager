import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'disc_tools.dart' show findOnPath;
import 'emulator_store.dart';
import 'flatpak_host.dart';

/// Runs Dolphin's `DolphinTool` CLI to convert rvz/wbfs/... into a hashable
/// `.iso`. Desktop-only; every entry point degrades to null/false without it.
class DiscDecompressor {
  DiscDecompressor._();

  /// True on the desktop platforms where we can run a CLI subprocess.
  static bool get isSupportedPlatform =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  /// Where DolphinTool can be for the Dolphin at [dolphinExe]. Linux packages
  /// call it `dolphin-tool`.
  static List<String> toolPathsNextTo(String dolphinExe) => [
        for (final name in Platform.isWindows
            ? const ['DolphinTool.exe']
            : const ['dolphin-tool', 'DolphinTool'])
          p.join(p.dirname(dolphinExe), name),
      ];

  /// DolphinTool path from the configured Dolphin emulator, or null. Call on
  /// the main isolate (reads SharedPreferences).
  static Future<String?> resolveToolPath() async {
    if (!isSupportedPlatform) return null;
    for (final emu in await EmulatorStore.emulators()) {
      if (emu.kindId != 'dolphin') continue;
      for (final tool in toolPathsNextTo(emu.exePath)) {
        if (await programExists(tool)) return tool;
      }
    }
    return findOnPath('dolphin-tool');
  }

  /// Decompresses [srcPath] to a temp `.iso` (caller deletes it); on failure
  /// `error` explains why. Panic dialogs are disabled and the process is
  /// killed after [timeout] so a malformed dump can't freeze the scan.
  static Future<({String? isoPath, String? error})> decompressToIso(
    String toolPath,
    String srcPath, {
    Duration timeout = const Duration(minutes: 15),
  }) async {
    final out = p.join(
      Directory.systemTemp.path,
      'ravld_${p.basenameWithoutExtension(srcPath)}_'
          '${DateTime.now().microsecondsSinceEpoch}.iso',
    );
    final proc = await Process.start(
      toolPath,
      ['convert', '-u', panicFreeUserDir(), '-i', srcPath, '-o', out,
        '-f', 'iso'],
    );
    final err = StringBuffer();
    // Tool output isn't guaranteed UTF-8; a strict decoder's error would be
    // unhandled and take the isolate down.
    proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(err.write, onError: (_) {});
    proc.stdout.drain<void>();

    var timedOut = false;
    // Real conversions finish in under a minute; this only fires on a hang.
    final exitCode = await proc.exitCode.timeout(timeout, onTimeout: () {
      timedOut = true;
      proc.kill(ProcessSignal.sigkill);
      return -1;
    });

    if (exitCode != 0 || !File(out).existsSync()) {
      try {
        File(out).deleteSync();
      } catch (_) {}
      final stderr = err.toString().trim();
      return (
        isoPath: null,
        error: timedOut
            ? 'DolphinTool timed out after ${timeout.inMinutes} min'
            : (stderr.isEmpty ? 'DolphinTool exited with code $exitCode' : stderr),
      );
    }
    return (isoPath: out, error: null);
  }

  /// Private Dolphin user folder with panic dialogs off (`-u`), so failures
  /// return errors instead of a blocking message box.
  static String panicFreeUserDir() {
    final dir = p.join(Directory.systemTemp.path, 'ravld_dolphin_user');
    final ini = File(p.join(dir, 'Config', 'Dolphin.ini'));
    if (!ini.existsSync()) {
      ini.parent.createSync(recursive: true);
      ini.writeAsStringSync('[Interface]\nUsePanicHandlers = False\n');
    }
    return dir;
  }
}
