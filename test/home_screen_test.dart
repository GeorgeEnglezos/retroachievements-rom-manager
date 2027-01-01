import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/screens/home_screen.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/library_folders.dart';
import 'package:rarm/services/secret_store.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/widgets/fetch_fab.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => appModeListenable.value = AppMode.cleaning);

  // Setup can be finished without an account; its scan still lists the games.
  // First in this file: Library.instance keeps the folder it starts with.
  testWidgets('the first scan lists games without an account', (tester) async {
    final temp = Directory.systemTemp.createTempSync('home_no_account');
    addTearDown(() => temp.deleteSync(recursive: true));
    final system = Directory(p.join(temp.path, 'roms', 'Game Boy'))
      ..createSync(recursive: true);
    File(p.join(system.path, 'demo.gb')).writeAsStringSync('x');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => temp.path);
    FlutterSecureStorage.setMockInitialValues({});
    SecretStore.resetForTest();
    libraryFoldersListenable.value = [p.dirname(system.path)];
    addTearDown(() => libraryFoldersListenable.value = const []);

    final said = find.text(LibraryStrings.listedWithoutAccount);
    await tester.runAsync(() async {
      firstScanRequest.value = true; // setup ends before Home has loaded
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      for (var i = 0; i < 300 && said.evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    expect(said, findsOneWidget);
    final game = (await tester
            .runAsync(() => Library.instance.load(system.path)))!
        .games
        .single;
    expect((game.fileName, game.matched), ('demo.gb', false));
  });

  // The library's update button is the round one in the corner on every width.
  // Kiosk leaves library upkeep to Cleaning. Home stays alive under the
  // shell, so the switch is made with the screen already up.
  for (final desktop in const [true, false]) {
    testWidgets('the update button follows the mode on a '
        '${desktop ? 'desktop' : 'phone'}', (tester) async {
      tester.view.physicalSize =
          desktop ? const Size(1440, 900) : const Size(380, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Finder update() => find.byType(FetchFab);

      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await tester.pump();
      expect(update(), findsOneWidget);

      appModeListenable.value = AppMode.gaming;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the FAB animates out
      expect(update(), findsNothing);

      appModeListenable.value = AppMode.cleaning;
      await tester.pump();
      expect(update(), findsOneWidget);
    });
  }
}
