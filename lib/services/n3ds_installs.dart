import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'emulator_store.dart';
import 'flatpak_host.dart';
import 'log_service.dart';
import 'n3ds_files.dart';

/// What the 3DS emulator holds of an installable file.
enum N3dsInstall { none, older, current }

/// The console id 3DS games are listed under.
const _n3ds = 62;

/// Looks in the storage of the emulator set for 3DS. Null when that can't be
/// told: none set, one RARM doesn't know the storage of, or a storage out of
/// reach (Android).
Future<N3dsInstall?> n3dsInstallState(N3dsFile file) async {
  try {
    final id = (await EmulatorStore.connections())[_n3ds]?.emulatorId;
    if (id == null) return null;
    final emulator =
        (await EmulatorStore.emulators()).where((e) => e.id == id).firstOrNull;
    if (emulator == null || emulator.kindId != 'azahar') return null;
    final storage = await azaharStorage(emulator.exePath);
    return storage == null ? null : await installStateIn(storage, file);
  } catch (e) {
    LogService.error('N3dsInstalls', 'Cannot read the 3DS storage', err: e);
    return null;
  }
}

/// The emulated SD card of the Azahar at [exePath], found the way Azahar does:
/// a `user` folder next to the program makes it portable, else it uses the
/// account's data folder, and its settings can name a folder of their own.
/// Null when that can't be told, or nothing was ever saved there.
Future<Directory?> azaharStorage(String exePath,
    {Map<String, String>? environment, bool? windows}) async {
  final env = environment ?? await hostEnvironment();
  final portable = p.join(p.dirname(exePath), 'user');
  final hasPortable = await Directory(portable).exists();
  final String user;
  String? settings;
  if (windows ?? Platform.isWindows) {
    final appData = env['APPDATA'];
    if (!hasPortable && appData == null) return null;
    user = hasPortable ? portable : p.join(appData!, 'Azahar');
  } else {
    // Outside Windows the portable folder only counts when Azahar is started
    // from there, which can't be seen from here.
    final home = env['HOME'];
    if (hasPortable || home == null) return null;
    // Flatpak's launch script is named after the app, which keeps its data in
    // a folder of its own.
    final app = p.basename(exePath);
    final sandbox = app.toLowerCase() == 'org.azahar_emu.azahar'
        ? p.join(home, '.var', 'app', app)
        : null;
    final data = sandbox == null
        ? env['XDG_DATA_HOME'] ?? p.join(home, '.local', 'share')
        : p.join(sandbox, 'data');
    final config = sandbox == null
        ? env['XDG_CONFIG_HOME'] ?? p.join(home, '.config')
        : p.join(sandbox, 'config');
    user = p.join(data, 'azahar-emu');
    settings = p.join(config, 'azahar-emu');
  }
  final ini = File(p.join(settings ?? p.join(user, 'config'), 'qt-config.ini'));
  var path = p.join(user, 'sdmc');
  if (await ini.exists()) {
    final text = await ini.readAsString();
    String? value(String key) =>
        RegExp('^$key=(.*)\$', multiLine: true).firstMatch(text)?[1]?.trim();
    // Azahar writes the folder down even when it isn't using it.
    if (value('use_custom_storage') == 'true') {
      final own = value('sdmc_directory')?.replaceAll('"', '');
      // Letters outside ASCII are written as codes: better no answer than one
      // about the wrong folder.
      if (own == null || own.isEmpty || RegExp(r'(?<!\\)\\x').hasMatch(own)) {
        return null;
      }
      path = own.replaceAll(r'\\', r'\');
    }
  }
  final storage = Directory(path);
  return await storage.exists() ? storage : null;
}

Future<N3dsInstall> installStateIn(Directory storage, N3dsFile file) async {
  // An emulator has no console id of its own, so both folders are zeros.
  final none = '0' * 32;
  final id = file.titleId.toLowerCase();
  final content = Directory(p.join(storage.path, 'Nintendo 3DS', none, none,
      'title', id.substring(0, 8), id.substring(8), 'content'));
  if (!await content.exists()) return N3dsInstall.none;
  int? newest;
  await for (final f in content.list()) {
    if (f is! File || p.extension(f.path).toLowerCase() != '.tmd') continue;
    final version = _tmdVersion(await f.readAsBytes());
    if (version != null && version > (newest ?? -1)) newest = version;
  }
  if (newest == null) return N3dsInstall.none;
  return newest < file.version ? N3dsInstall.older : N3dsInstall.current;
}

int? _tmdVersion(Uint8List bytes) {
  if (bytes.length < 4) return null;
  final d = ByteData.sublistView(bytes);
  final signature = tmdSignatureSize(d.getUint32(0));
  if (signature == null || bytes.length < signature + 0x9E) return null;
  return d.getUint16(signature + 0x9C);
}
