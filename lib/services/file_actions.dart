import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'flatpak_host.dart';
import 'log_service.dart';
import 'launch_history.dart';

/// File-system and shell actions for a single ROM, plus pure URL builders.
/// Side-effecting methods work on Windows, macOS, and Linux, never throw to
/// the UI, and return false on failure (after logging).
class FileActions {
  FileActions._();

  /// RetroAchievements game page for [gameId].
  static String raGameUrl(int gameId) =>
      'https://retroachievements.org/game/$gameId';

  /// The ROM versions RA accepts for a game, with any patch they need.
  static String raHashesUrl(int gameId) => '${raGameUrl(gameId)}/hashes';

  /// Supported-games list for a console; full game list when unknown.
  static String raSupportedListUrl(int? consoleId) => consoleId == null
      ? 'https://retroachievements.org/gameList.php'
      : 'https://retroachievements.org/system/$consoleId/games';

  /// Google search from the file stem (minus (...)/[...]) + parent folder.
  static String googleSearchUrl(String filePath) {
    final stem = p.basenameWithoutExtension(filePath);
    final folder = p.basename(p.dirname(filePath));
    final clean = stem
        .replaceAll(RegExp(r'\([^)]*\)'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .trim();
    final query = '$clean $folder'.trim();
    return 'https://www.google.com/search?q=${Uri.encodeQueryComponent(query)}';
  }

  /// Reveals [path] in the file manager, selected where the OS supports it
  /// (Linux can only open the containing folder).
  static Future<bool> revealInExplorer(String path) async {
    try {
      if (Platform.isWindows) {
        // Dart's arg quoting produces "/select,path", which explorer's custom
        // parser rejects, so the raw /select,"path" goes through [shellStartCommand].
        final winPath = path.replaceAll('/', '\\');
        return await _runShellStart(
            shellStartCommand('explorer.exe', '/select,"$winPath"'));
      }
      if (Platform.isMacOS) {
        await Process.run('open', ['-R', path]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.run('xdg-open', [p.dirname(path)]);
        return true;
      }
      LogService.error('FileActions/revealInExplorer',
          'Unsupported platform: ${Platform.operatingSystem}');
      return false;
    } catch (e) {
      LogService.error('FileActions/revealInExplorer', 'Failed for $path', err: e);
      return false;
    }
  }

  /// The Windows PowerShell call that recycles [path]. The path travels in an
  /// environment variable, never in the script text: PowerShell treats
  /// ' and the curly quotes ‘ ’ ‚ ‛ alike, so no escaping is safe.
  static ({List<String> args, Map<String, String> env}) recycleBinCommand(
          String path) =>
      (
        args: [
          '-NoProfile',
          '-Command',
          'Add-Type -AssemblyName Microsoft.VisualBasic; '
              '[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile('
              r"$env:RARM_RECYCLE_PATH,'OnlyErrorDialogs','SendToRecycleBin')",
        ],
        env: {'RARM_RECYCLE_PATH': path},
      );

  /// Moves the file to the platform trash. True only when the file is gone.
  static Future<bool> moveToRecycleBin(String path) async {
    try {
      if (Platform.isAndroid) {
        // Android apps have no user-facing trash; hard-delete the raw path
        // (we hold MANAGE_EXTERNAL_STORAGE, so this works). Ground truth is
        // the file being gone; an already-absent file is success.
        if (File(path).existsSync()) await File(path).delete();
        return !File(path).existsSync();
      }
      ProcessResult result;
      if (Platform.isWindows) {
        final cmd = recycleBinCommand(path);
        result = await Process.run('powershell', cmd.args,
            environment: cmd.env);
      } else if (Platform.isMacOS) {
        // POSIX path -> Finder alias; backslash/quote escaped for AppleScript.
        final escaped = path.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
        final script =
            'tell application "Finder" to delete (POSIX file "$escaped" as alias)';
        result = await Process.run('osascript', ['-e', script]);
      } else if (Platform.isLinux) {
        result = await Process.run('gio', ['trash', '--', path]);
      } else {
        LogService.error('FileActions/moveToRecycleBin',
            'Unsupported platform: ${Platform.operatingSystem}');
        return false;
      }
      // Ground truth is the file being gone, not the exit code; an
      // already-absent file is success, not failure.
      if (!File(path).existsSync()) return true;
      LogService.error('FileActions/moveToRecycleBin',
          'exit=${result.exitCode} for $path: ${result.stderr}');
      return false;
    } catch (e) {
      LogService.error('FileActions/moveToRecycleBin', 'Failed for $path', err: e);
      return false;
    }
  }

  /// Shows the recycle bin in the system's file manager.
  static Future<bool> openRecycleBin() async {
    try {
      final (program, target) = Platform.isWindows
          ? ('explorer.exe', 'shell:RecycleBinFolder')
          : Platform.isMacOS
              ? ('open', p.join(Platform.environment['HOME'] ?? '', '.Trash'))
              : ('xdg-open', 'trash:///');
      final result = await Process.run(program, [target]);
      // Explorer's exit code is 1 even when it worked.
      return Platform.isWindows || result.exitCode == 0;
    } catch (e) {
      LogService.error('FileActions/openRecycleBin', 'Failed', err: e);
      return false;
    }
  }

  /// Opens [path] with the OS default handler for its file type.
  static Future<bool> launchWithDefaultApp(String path) =>
      LaunchHistory.instance.tracking(path, _openWithDefaultApp(path));

  static Future<bool> _openWithDefaultApp(String path) async {
    try {
      if (Platform.isWindows) {
        // Not `cmd /c start`: cmd re-parses the line, so a `&` in a name
        // splits it into a second command.
        await Process.run('explorer.exe', [path]);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.run('open', [path]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.run('xdg-open', [path]);
        return true;
      }
      LogService.error('FileActions/launchWithDefaultApp',
          'Unsupported platform: ${Platform.operatingSystem}');
      return false;
    } catch (e) {
      LogService.error(
          'FileActions/launchWithDefaultApp', 'Failed for $path', err: e);
      return false;
    }
  }

  /// Quote-aware split of a launch command into `[program, ...args]`.
  /// Returns [] on an unterminated quote so a typo'd template fails loudly.
  static List<String> tokenizeCommand(String command) {
    final tokens = <String>[];
    final buf = StringBuffer();
    String? quote;
    var inToken = false;
    for (var i = 0; i < command.length; i++) {
      final c = command[i];
      if (quote != null) {
        if (c == quote) {
          quote = null;
        } else {
          buf.write(c);
        }
      } else if (c == '"' || c == "'") {
        quote = c;
        inToken = true;
      } else if (c == ' ' || c == '\t') {
        if (inToken) {
          tokens.add(buf.toString());
          buf.clear();
          inToken = false;
        }
      } else {
        buf.write(c);
        inToken = true;
      }
    }
    if (quote != null) return [];
    if (inToken) tokens.add(buf.toString());
    return tokens;
  }

  /// Fills {file.path}/{file.dir} into [template] (template does the quoting),
  /// tokenizes, and launches detached so the emulator survives this app closing.
  // Literal " in a path breaks tokenizing (illegal on Windows, not handled).
  // macOS .app bundles are dirs Process.start can't exec; revisit if supported.
  static Future<bool> launchWithTemplate(String template, String romPath) =>
      LaunchHistory.instance
          .tracking(romPath, _startWithTemplate(template, romPath));

  static Future<bool> _startWithTemplate(
      String template, String romPath) async {
    try {
      final filled = template
          .replaceAll('{file.path}', romPath)
          .replaceAll('{file.dir}', p.dirname(romPath));
      final tokens = tokenizeCommand(filled);
      if (tokens.isEmpty) {
        LogService.error('FileActions/launchWithTemplate',
            'Empty command from template: $template');
        return false;
      }
      if (inFlatpak) return await startOnHost(tokens.first, tokens.sublist(1));
      // Run from the emulator's folder; many resolve config/cores relative
      // to the working directory.
      final program = tokens.first;
      final workdir = p.isAbsolute(program) ? p.dirname(program) : null;
      if (Platform.isWindows && isConsoleExe(program)) {
        return await _startWithConsole(program, tokens.sublist(1), workdir);
      }
      await Process.start(program, tokens.sublist(1),
          mode: ProcessStartMode.detached, workingDirectory: workdir);
      return true;
    } catch (e) {
      LogService.error(
          'FileActions/launchWithTemplate', 'Failed for $romPath', err: e);
      return false;
    }
  }

  /// Windows: launches a console-subsystem program detached but *with* a
  /// console. [ProcessStartMode.detached] gives the child no console at all,
  /// which kills such a program during runtime startup, before it can log a
  /// word (Ryujinx is one; every GUI emulator is unaffected). A shell start
  /// hands it its own console and still detaches.
  static Future<bool> _startWithConsole(
      String program, List<String> args, String? workdir) async {
    if (!File(program).existsSync()) {
      LogService.error(
          'FileActions/launchWithTemplate', 'Emulator not found: $program');
      return false;
    }
    return _runShellStart(
        shellStartCommand(program, windowsArgs(args), workdir: workdir));
  }

  /// The PowerShell call that shell-starts [program] with the raw command
  /// line [arguments]. Every value travels in an environment variable, never
  /// in the script text or through cmd, so `&`, `%NAME%` and quote
  /// characters in a path stay literal.
  static ({List<String> args, Map<String, String> env}) shellStartCommand(
          String program, String arguments, {String? workdir}) =>
      (
        args: [
          '-NoProfile',
          '-Command',
          r'$i = New-Object System.Diagnostics.ProcessStartInfo '
              r'$env:RARM_PROG, $env:RARM_ARGS; '
              r'$i.UseShellExecute = $true; '
              r'if ($env:RARM_DIR) { $i.WorkingDirectory = $env:RARM_DIR }; '
              r'[System.Diagnostics.Process]::Start($i) | Out-Null',
        ],
        env: {
          'RARM_PROG': program,
          // An empty value would unset the variable; the script reads it as
          // $null either way, which ProcessStartInfo takes as no arguments.
          if (arguments.isNotEmpty) 'RARM_ARGS': arguments,
          'RARM_DIR': ?workdir,
        },
      );

  static Future<bool> _runShellStart(
      ({List<String> args, Map<String, String> env}) cmd) async {
    final result =
        await Process.run('powershell', cmd.args, environment: cmd.env);
    if (result.exitCode == 0) return true;
    LogService.error('FileActions/shellStart',
        'exit=${result.exitCode} for ${cmd.env['RARM_PROG']}: ${result.stderr}');
    return false;
  }

  /// Joins [args] into a Windows command line that CommandLineToArgvW splits
  /// back into the same list: quoted when needed, backslashes doubled only
  /// where they precede a quote.
  static String windowsArgs(List<String> args) => args.map((a) {
        if (a.isNotEmpty && !a.contains(RegExp(r'[\s"]'))) return a;
        final b = StringBuffer('"');
        var slashes = 0;
        for (final c in a.split('')) {
          if (c == r'\') {
            slashes++;
            continue;
          }
          b.write(r'\' * (c == '"' ? slashes * 2 + 1 : slashes));
          slashes = 0;
          b.write(c);
        }
        b
          ..write(r'\' * (slashes * 2))
          ..write('"');
        return b.toString();
      }).join(' ');

  /// Whether [exePath] is a Windows console-subsystem program, read from the
  /// PE header's Subsystem field (2 = GUI, 3 = console). False for anything
  /// that isn't a readable PE file, so an odd path takes the normal path.
  static bool isConsoleExe(String exePath) {
    RandomAccessFile? file;
    try {
      file = File(exePath).openSync();
      final dos = file.readSync(0x40);
      // 'MZ', then the PE header offset at 0x3c.
      if (dos.length < 0x40 || dos[0] != 0x4D || dos[1] != 0x5A) return false;
      final peOffset = ByteData.sublistView(dos).getUint32(0x3c, Endian.little);
      file.setPositionSync(peOffset);
      // 'PE\0\0' + 20-byte COFF header, then Subsystem 0x44 into the optional
      // header; same offset for PE32 and PE32+.
      final header = file.readSync(0x5e);
      if (header.length < 0x5e) return false;
      return ByteData.sublistView(header).getUint16(0x5c, Endian.little) == 3;
    } catch (_) {
      return false;
    } finally {
      try {
        file?.closeSync();
      } catch (_) {}
    }
  }

  /// Creates a Desktop .lnk launching [targetPath] with [arguments].
  /// Windows-only; returns the shortcut path, or null on failure/other OS.
  static Future<String?> createEmulatorShortcut({
    required String shortcutName,
    required String targetPath,
    required String arguments,
    String? workingDir,
    String? iconPath,
  }) async {
    if (!Platform.isWindows) {
      LogService.error('FileActions/createEmulatorShortcut',
          'Shortcuts are Windows-only (${Platform.operatingSystem})');
      return null;
    }
    try {
      final safeName =
          shortcutName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
      final desktop = p.join(
          Platform.environment['USERPROFILE'] ?? '', 'Desktop');
      final lnkPath = p.join(desktop, '$safeName.lnk');
      final wd = workingDir ?? p.dirname(targetPath);
      String q(String s) => "'${s.replaceAll("'", "''")}'";
      final script = StringBuffer()
        ..writeln(r'$ws = New-Object -ComObject WScript.Shell')
        ..writeln('\$s = \$ws.CreateShortcut(${q(lnkPath)})')
        ..writeln('\$s.TargetPath = ${q(targetPath)}')
        ..writeln('\$s.Arguments = ${q(arguments)}')
        ..writeln('\$s.WorkingDirectory = ${q(wd)}')
        ..writeln('\$s.IconLocation = ${q(iconPath ?? targetPath)}')
        ..writeln(r'$s.Save()');
      final result = await Process.run(
          'powershell', ['-NoProfile', '-Command', script.toString()]);
      if (result.exitCode == 0 && File(lnkPath).existsSync()) return lnkPath;
      LogService.error('FileActions/createEmulatorShortcut',
          'exit=${result.exitCode}: ${result.stderr}');
      return null;
    } catch (e) {
      LogService.error('FileActions/createEmulatorShortcut',
          'Failed for $shortcutName', err: e);
      return null;
    }
  }

  /// Resolves Windows `.lnk` shortcuts to their target paths in one shell call.
  /// Returns a map of input path -> TargetPath; a shortcut that won't resolve is
  /// simply absent. Empty off Windows or when [lnkPaths] is empty.
  static Future<Map<String, String>> resolveShortcuts(
      List<String> lnkPaths) async {
    if (!Platform.isWindows || lnkPaths.isEmpty) return {};
    File? listFile;
    try {
      // Pass the paths via a temp file (one per line) so arbitrary path chars
      // never have to survive PowerShell -Command quoting.
      listFile = File(p.join(Directory.systemTemp.path,
          'rarm_lnk_${DateTime.now().microsecondsSinceEpoch}.txt'));
      await listFile.writeAsString(lnkPaths.join('\n'));
      // UTF-8 both ways, or a path in another alphabet comes back garbled.
      // WScript.Shell only knows the system's own alphabet (blank or ? for
      // the rest); Shell.Application reads those but is slower and blind to
      // some installers' shortcuts, so it only fills the gaps.
      const script = r'''
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$ws = New-Object -ComObject WScript.Shell
$sh = New-Object -ComObject Shell.Application
Get-Content -LiteralPath $env:RARM_LNK_LIST -Encoding UTF8 | ForEach-Object {
  if ($_ -ne '') {
    $t = try { $ws.CreateShortcut($_).TargetPath } catch { '' }
    if (-not $t -or $t.Contains('?')) {
      $t = try { $sh.NameSpace([IO.Path]::GetDirectoryName($_)).ParseName([IO.Path]::GetFileName($_)).GetLink.Path } catch { '' }
    }
    "$t"
  }
}''';
      final result = await Process.run(
          'powershell', ['-NoProfile', '-Command', script],
          environment: {'RARM_LNK_LIST': listFile.path},
          stdoutEncoding: utf8);
      if (result.exitCode != 0) {
        LogService.error('FileActions/resolveShortcuts',
            'exit=${result.exitCode}: ${result.stderr}');
        return {};
      }
      // One output line per input, in order; blank when it didn't resolve.
      final targets = (result.stdout as String).split(RegExp(r'\r?\n'));
      final out = <String, String>{};
      for (var i = 0; i < lnkPaths.length && i < targets.length; i++) {
        final t = targets[i].trim();
        if (t.isNotEmpty) out[lnkPaths[i]] = t;
      }
      return out;
    } catch (e) {
      LogService.error('FileActions/resolveShortcuts', 'Failed', err: e);
      return {};
    } finally {
      try {
        listFile?.deleteSync();
      } catch (_) {}
    }
  }

  /// Opens a URL in the default browser. Returns false on failure.
  static Future<bool> openUrl(String url) async {
    try {
      final ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!ok) {
        LogService.error('FileActions/openUrl', 'launchUrl returned false for $url');
      }
      return ok;
    } catch (e) {
      LogService.error('FileActions/openUrl', 'Failed for $url', err: e);
      return false;
    }
  }
}
