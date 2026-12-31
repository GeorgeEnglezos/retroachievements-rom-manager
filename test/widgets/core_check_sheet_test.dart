import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/android_emulators.dart';
import 'package:rarm/services/emulator_catalog.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/core_check_sheet.dart';

void main() {
  Future<List<CoreAnswer?>> open(WidgetTester tester, int console, String core,
      {Size size = const Size(360, 780)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final answers = <CoreAnswer?>[];
    await tester.pumpWidget(MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => answers.add(await showCoreCheckSheet(
              context,
              UntriedCoreLaunch(
                  package: 'com.retroarch',
                  consoleId: console,
                  romPath: '/roms/game.bin',
                  core: core))),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('It worked', (tester) async {
    final answers = await open(tester, 7, 'fceumm');
    await tester.tap(find.text('It worked'));
    await tester.pumpAndSettle();
    expect(answers.single, isA<CoreWorked>());
  });

  testWidgets('Try again suggests the core after the failed one', (
    tester,
  ) async {
    final answers = await open(tester, 7, 'mesen');
    expect(find.text('Mesen'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect((answers.single as RetryWithCore).core, 'nestopia');
  });

  testWidgets('retries with the tapped core', (tester) async {
    final answers = await open(tester, 7, 'fceumm');
    await tester.tap(find.text('QuickNES'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect((answers.single as RetryWithCore).core, 'quicknes');
  });

  testWidgets('closing it answers nothing', (tester) async {
    final answers = await open(tester, 7, 'fceumm');
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(answers, [null]);
  });

  testWidgets('a console with one core can only be retried', (tester) async {
    final only = EmulatorCatalog.androidCoresFor(40).single;
    final answers = await open(tester, 40, only);
    expect(find.text('Try another one:'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect((answers.single as RetryWithCore).core, only);
  });

  testWidgets('the longest list fits a phone held sideways', (tester) async {
    await open(tester, 3, 'snes9x', size: const Size(780, 360));
    expect(tester.takeException(), isNull);
    expect(find.text('Try again').hitTestable(), findsOneWidget);
  });
}
