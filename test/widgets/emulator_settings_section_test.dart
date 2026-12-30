import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/emulator_finder.dart';
import 'package:rarm/services/emulator_places.dart';
import 'package:rarm/services/emulator_store.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/emulator_settings_section.dart';
import 'package:rarm/widgets/found_emulators_list.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('emu_section');
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => root.deleteSync(recursive: true));

  String touch(String folder, String name) {
    final file = File(p.join(root.path, folder, name));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('');
    return file.path;
  }

  Finder button(String label) => find.widgetWithText(UiButton, label);

  // The section looks at real files, and dart:io futures only complete on the
  // real event loop.
  Future<void> until(WidgetTester tester, bool Function() done) =>
      tester.runAsync(() async {
        for (var i = 0; i < 200 && !done(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
        expect(done(), isTrue, reason: 'timed out');
      });

  bool shows(Finder f) => f.evaluate().isNotEmpty;

  Future<void> open(WidgetTester tester, List<FoundEmulator> found) async {
    await tester.pumpWidget(MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: Scaffold(
        body: SingleChildScrollView(
          child: EmulatorSettingsSection(
            findInstalled: () async => found,
            pickFolder: (_) async => root.path,
          ),
        ),
      ),
    ));
    await until(tester, () => shows(button(SettingsStrings.detectEmulators)));
  }

  Future<void> search(WidgetTester tester, String label) async {
    await tester.tap(button(label));
    await until(tester, () => shows(find.byType(FoundEmulatorsList)));
    await until(tester, () => !shows(find.byType(CircularProgressIndicator)));
  }

  testWidgets('adds only the one picked and keeps the rest listed',
      (tester) async {
    final xemu = touch('xemu', 'xemu.exe');
    final cemu = touch('cemu', 'Cemu.exe');
    await open(tester, [
      FoundEmulator('cemu', cemu, EmulatorSource.shortcut),
      FoundEmulator('xemu', xemu),
    ]);
    await search(tester, SettingsStrings.detectEmulators);

    expect(find.text(SettingsStrings.foundEmulatorsTitle), findsOneWidget);
    expect(find.text('Shortcut: $cemu'), findsOneWidget);
    expect(await EmulatorStore.emulators(), isEmpty); // nothing without a pick

    await tester.tap(button(SettingsStrings.addFound).first);
    await until(tester,
        () => button(SettingsStrings.addFound).evaluate().length == 1);

    expect((await EmulatorStore.emulators()).single.exePath, cemu);
    expect(find.text(xemu), findsOneWidget);
  });

  testWidgets('repoints an emulator whose saved path is gone', (tester) async {
    final here = touch('new', 'xemu.exe');
    await EmulatorStore.addEmulator(Emulator(
      id: 'kept',
      name: 'My xemu',
      exePath: p.join(root.path, 'old', 'xemu.exe'),
      kindId: 'xemu',
    ));
    await open(tester, [FoundEmulator('xemu', here)]);
    await search(tester, SettingsStrings.detectEmulators);

    expect(find.text(SettingsStrings.savedPathGone(here)), findsOneWidget);
    await tester.tap(button(SettingsStrings.useThisPath));
    // The last one is dealt with, so the list goes away.
    await until(tester, () => !shows(find.byType(FoundEmulatorsList)));

    final saved = (await EmulatorStore.emulators()).single;
    expect((saved.id, saved.exePath), ('kept', here));
  });

  testWidgets('says so when nothing is found, until dismissed',
      (tester) async {
    await open(tester, []);
    await search(tester, SettingsStrings.detectEmulators);

    expect(find.text(SettingsStrings.noNewEmulatorsInstalled), findsOneWidget);
    await tester.tap(button(SettingsStrings.dismissFound));
    await tester.pump();
    expect(find.byType(FoundEmulatorsList), findsNothing);
  });

  testWidgets('the folder scan lists instead of adding', (tester) async {
    touch('deep/er/xemu', 'xemu.exe');
    await open(tester, []);
    await search(tester, SettingsStrings.scanEmulatorFolder);

    expect(find.text(SettingsStrings.foundInFolderTitle), findsOneWidget);
    expect(button(SettingsStrings.addFound), findsOneWidget);
    expect(await EmulatorStore.emulators(), isEmpty);
  });
}
