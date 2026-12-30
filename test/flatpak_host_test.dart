import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/emulator_places.dart';
import 'package:rarm/services/file_actions.dart';
import 'package:rarm/services/flatpak_host.dart';

void main() {
  test('runs the emulator outside the sandbox, from its own folder', () {
    final tokens = FileActions.tokenizeCommand(
        '"/home/sam/My Apps/pcsx2.AppImage" -batch -- "/games/A & B (EU).iso"');

    // The exact command line flatpak-spawn gets. A path with spaces stays one
    // argument, and --watch-bus stays out: it would close the emulator when
    // RARM closes.
    expect(
        hostArgs(tokens.first, tokens.sublist(1),
            workdir: '/home/sam/My Apps'),
        [
          '--host',
          '--directory=/home/sam/My Apps',
          '/home/sam/My Apps/pcsx2.AppImage',
          '-batch',
          '--',
          '/games/A & B (EU).iso',
        ]);
  });

  test('never starts in a folder only the sandbox has', () {
    expect(hostArgs('test', ['-e', '/usr/bin/xemu']),
        ['--host', '--directory=/', 'test', '-e', '/usr/bin/xemu']);
  });

  test('reads replaced folders under /run/host, all others in place', () {
    for (final path in ['/usr/bin', '/usr/local/bin/xemu', '/bin', '/lib64']) {
      expect(sandboxPath(path), '/run/host$path');
      expect(hostPath(sandboxPath(path)), path);
    }
    for (final path in [
      '/home/sam/Applications',
      '/var/lib/flatpak/exports/bin',
      '/snap/bin',
      '/library/xemu', // only starts like /lib
      '/run/media/sam/SD',
    ]) {
      expect(sandboxPath(path), path);
      expect(hostPath(path), path);
    }
  });

  test('searches where the computer says, not where the sandbox does', () {
    final env = parseEnvironment('HOME=/home/sam\u0000PATH=/opt/emu:/usr/bin'
        '\u0000XDG_DATA_HOME=/data/sam\u0000ODD=a=b\nc\u0000');

    expect(env['ODD'], 'a=b\nc');
    expect(
        linuxEmulatorPlaces(env).map((e) => e.path),
        containsAll(
            ['/opt/emu', '/usr/bin', '/data/sam/flatpak/exports/bin']));
  });
}
