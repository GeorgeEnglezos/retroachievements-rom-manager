import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/emulator_store.dart';
import 'package:rarm/services/n3ds_files.dart';
import 'package:rarm/services/n3ds_installs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('n3dsinst'));
  tearDown(() => dir.deleteSync(recursive: true));

  Directory folder(List<String> parts) =>
      Directory(p.joinAll([dir.path, ...parts]))..createSync(recursive: true);

  test('tells an installed update from an older or a missing one', () async {
    const update = N3dsFile(titleId: '0004000E000ABC00', version: 2080);
    expect(await installStateIn(dir, update), N3dsInstall.none);

    final zeros = '0' * 32;
    final content = folder([
      'Nintendo 3DS', zeros, zeros, 'title', '0004000e', '000abc00', 'content',
    ]);
    expect(await installStateIn(dir, update), N3dsInstall.none,
        reason: 'an empty folder is no install');

    void tmd(String name, int version) {
      final d = ByteData(0x200)..setUint32(0, 0x10004);
      d.setUint16(0x140 + 0x9C, version);
      File(p.join(content.path, name))
          .writeAsBytesSync(d.buffer.asUint8List());
    }

    tmd('00000000.tmd', 1040);
    expect(await installStateIn(dir, update), N3dsInstall.older);
    tmd('00000001.tmd', 2080);
    expect(await installStateIn(dir, update), N3dsInstall.current);
  });

  test('Windows: portable first, then the account, then a chosen folder',
      () async {
    final exe = p.join(folder(['app']).path, 'azahar.exe');
    final env = {'APPDATA': folder(['roaming']).path};
    Future<String?> found() async =>
        (await azaharStorage(exe, environment: env, windows: true))?.path;
    expect(await found(), isNull, reason: 'never used');

    final usual = folder(['roaming', 'Azahar', 'sdmc']);
    expect(await found(), usual.path);

    final portable = folder(['app', 'user', 'sdmc']);
    expect(await found(), portable.path);

    final moved = folder(['xbox']);
    final ini = File(
        p.join(folder(['app', 'user', 'config']).path, 'qt-config.ini'));
    void settings(String path, {required bool custom}) =>
        ini.writeAsStringSync('use_custom_storage=$custom\n'
            'sdmc_directory\\default=false\n'
            'sdmc_directory=${path.replaceAll(r'\', r'\\')}\n');
    settings(moved.path, custom: true);
    expect(await found(), moved.path);
    settings(moved.path, custom: false);
    expect(await found(), portable.path, reason: 'written down, not in use');
    settings(p.join(dir.path, 'unplugged'), custom: true);
    expect(await found(), isNull);
  });

  test('Linux: the account, or the Flatpak\'s own folder', () async {
    final env = {'HOME': dir.path};
    Future<String?> found(String exe) async => (await azaharStorage(
            p.join(folder(['bin']).path, exe),
            environment: env,
            windows: false))
        ?.path;
    final usual = folder(['.local', 'share', 'azahar-emu', 'sdmc']);
    expect(await found('azahar'), usual.path);
    expect(await found('org.azahar_emu.Azahar'), isNull,
        reason: 'the other install says nothing about this one');

    final flatpak = folder([
      '.var', 'app', 'org.azahar_emu.Azahar', 'data', 'azahar-emu', 'sdmc',
    ]);
    expect(await found('org.azahar_emu.Azahar'), flatpak.path);

    folder(['bin', 'user']);
    expect(await found('azahar'), isNull);
  });

  test('says nothing without an emulator whose storage is known', () async {
    const update = N3dsFile(titleId: '0004000E000ABC00', version: 16);
    SharedPreferences.setMockInitialValues({});
    expect(await n3dsInstallState(update), isNull);

    await EmulatorStore.addEmulator(Emulator(
        id: 'x', name: 'Other', exePath: 'other', kindId: 'retroarch'));
    await EmulatorStore.setConnection(62, 'x', '{file.path}');
    expect(await n3dsInstallState(update), isNull);
  });
}
