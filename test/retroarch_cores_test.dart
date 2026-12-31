import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/android_emulators.dart';
import 'package:rarm/services/emulator_catalog.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:rarm/services/retroarch_cores.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('cores per console', () {
    test('every offered core has a display name and appears once', () {
      for (final id in EmulatorCatalog.retroArchCore.keys) {
        final cores = EmulatorCatalog.androidCoresFor(id);
        expect(cores.toSet().length, cores.length, reason: 'console $id');
        for (final c in cores) {
          // A raw file name with underscores means the name is missing.
          expect(EmulatorCatalog.coreName(c), isNot(contains('_')),
              reason: '$c for console $id');
        }
      }
    });

    // Android has no plain mupen64plus_next build, only one per graphics API.
    test('N64 asks for a core that exists on Android', () {
      expect(EmulatorCatalog.androidCoresFor(2).first,
          isNot(EmulatorCatalog.retroArchCore[2]));
    });

    test('a console RetroArch cannot run has none', () async {
      expect(EmulatorCatalog.androidCoresFor(62), isEmpty);
      expect(await RetroArchCores.coreFor(62), isNull);
    });
  });

  group('RetroArchCores', () {
    test('starts on the default and remembers a pick per console', () async {
      expect(await RetroArchCores.coreFor(7),
          EmulatorCatalog.androidCoresFor(7).first);
      await RetroArchCores.choose(7, 'mesen');
      await RetroArchCores.choose(5, 'gpsp');
      expect(await RetroArchCores.coreFor(7), 'mesen');
      expect(await RetroArchCores.coreFor(5), 'gpsp');
    });

    test('a new core is untried again, picking the same one is not', () async {
      await RetroArchCores.choose(7, 'mesen');
      await RetroArchCores.markWorking(7);
      await RetroArchCores.choose(7, 'mesen');
      expect(await RetroArchCores.isWorking(7), isTrue);
      expect(await RetroArchCores.isWorking(5), isFalse);
      await RetroArchCores.choose(7, 'nestopia');
      expect(await RetroArchCores.isWorking(7), isFalse);
    });

    test('falls back to the default on an unknown core or bad data', () async {
      final byDefault = EmulatorCatalog.androidCoresFor(7).first;
      for (final bad in ['{"7":"gone"}', 'not json', '{"7":3}']) {
        SharedPreferences.setMockInitialValues({PrefKeys.retroArchCores: bad});
        expect(await RetroArchCores.coreFor(7), byDefault, reason: bad);
      }
    });
  });

  group('launchRom', () {
    Map<dynamic, dynamic>? sent;
    String? error;

    setUp(() {
      sent = null;
      error = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('rarm/emulators'),
              (call) async {
        sent = call.arguments as Map;
        return error;
      });
      AndroidEmulators.takeUntriedCoreLaunch();
    });

    Future<void> launch({String kind = 'retroarch'}) =>
        AndroidEmulators.launchRom(
            package: 'com.retroarch',
            kindId: kind,
            consoleId: 7,
            romPath: '/roms/game.nes');

    test('sends the picked core and hands the launch out once', () async {
      await RetroArchCores.choose(7, 'mesen');
      await launch();
      expect((sent!['extras'] as Map)['LIBRETRO'],
          endsWith('/mesen_libretro_android.so'));
      expect(AndroidEmulators.takeUntriedCoreLaunch()?.core, 'mesen');
      expect(AndroidEmulators.takeUntriedCoreLaunch(), isNull);
    });

    test('nothing to ask once the core works, or for a failed launch',
        () async {
      error = 'ActivityNotFoundException';
      await launch();
      expect(AndroidEmulators.takeUntriedCoreLaunch(), isNull);
      error = null;
      await RetroArchCores.markWorking(7);
      await launch();
      expect(AndroidEmulators.takeUntriedCoreLaunch(), isNull);
    });

    // RetroArch hangs on a core it could not load: only a start that does not
    // clear the task, with content it sees as different, gets rid of it.
    test('after an unconfirmed core, starts plainly and always differs',
        () async {
      await RetroArchCores.markWorking(7);
      await launch(); // whatever an earlier test left behind
      await RetroArchCores.choose(7, 'mesen');
      final seen = <String>[];
      for (var i = 0; i < 3; i++) {
        await launch();
        seen.add((sent!['extras'] as Map)['ROM'] as String);
      }
      expect(sent!['clearTask'], isFalse);
      expect(seen[2], isNot(seen[1]));
      await RetroArchCores.markWorking(7);
      await launch();
      expect(sent!['clearTask'], isTrue);
      expect((sent!['extras'] as Map)['ROM'], '{file.path}');
    });

    test('another emulator is never asked about, and drops an older question',
        () async {
      await launch();
      await launch(kind: 'ppsspp');
      expect(AndroidEmulators.takeUntriedCoreLaunch(), isNull);
    });
  });
}
