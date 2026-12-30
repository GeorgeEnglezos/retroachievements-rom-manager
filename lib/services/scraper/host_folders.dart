import 'dart:io';

import 'package:path/path.dart' as p;

import '../emulator_places.dart';
import '../emulator_store.dart';
import 'media_files.dart';

/// The folders on this computer that apps keep their data under.
class HostFolders {
  final String? home;

  /// `%APPDATA%` and `%LOCALAPPDATA%`; Windows only.
  final String? roaming;
  final String? local;

  /// Fixed drives on Windows; shared storage and SD cards on Android.
  final List<String> drives;

  /// Folders holding the emulators the user added, for apps that keep their
  /// data beside the program.
  final List<String> programs;

  const HostFolders({
    this.home,
    this.roaming,
    this.local,
    this.drives = const [],
    this.programs = const [],
  });

  static Future<HostFolders> read() async {
    final env = Platform.environment;
    if (Platform.isAndroid) {
      return HostFolders(drives: [
        '/storage/emulated/0',
        for (final f in foldersIn('/storage'))
          if (!const {'emulated', 'self'}.contains(p.basename(f))) f,
      ]);
    }
    return HostFolders(
      home: env[Platform.isWindows ? 'USERPROFILE' : 'HOME'],
      roaming: Platform.isWindows ? env['APPDATA'] : null,
      local: Platform.isWindows ? env['LOCALAPPDATA'] : null,
      drives: Platform.isWindows
          ? (await WindowsFolders.read()).drives
          : const [],
      programs: [
        for (final e in await EmulatorStore.emulators()) p.dirname(e.exePath),
      ],
    );
  }
}
