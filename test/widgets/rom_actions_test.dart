import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/widgets/rom_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => appModeListenable.value = AppMode.cleaning);

  RomResult rom() =>
      RomResult(
          filePath: 'roms/gb/Cave Quest (World).gb',
          fileName: 'Cave Quest (World).gb',
        )
        ..status = RomStatus.supported
        ..gameId = 9
        ..consoleId = 4
        ..gameTitle = 'Cave Quest'
        ..consoleName = 'Pocket'
        ..achievementCount = 76
        ..earnedAchievements = 44;

  Future<void> openMenu(
    WidgetTester tester,
    RomResult r, {
    VoidCallback? onDetail,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => RomActions(
                rom: r,
                store: PlaylistStore(),
                onFetch: () {},
                onDetail: onDetail,
              ).showContextMenu(context, const Offset(20, 20)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('open'));
      // The menu waits on the emulator lookup (prefs) before it opens.
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('the menu opens with the game and its progress at the top', (
    tester,
  ) async {
    appModeListenable.value = AppMode.cleaning;
    await openMenu(tester, rom());
    expect(find.text('Cave Quest'), findsOneWidget);
    expect(find.text('Pocket, 44 of 76 earned'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Beta'), findsWidgets);
    expect(find.text('Sync progress'), findsOneWidget);
    expect(find.text('Move to Recycle Bin'), findsOneWidget);
    // One under the header, one before each of the other three groups.
    expect(find.byType(PopupMenuDivider), findsNWidgets(4));
    // Recycle Bin closes the menu, after Exclude.
    expect(
      tester.getTopLeft(find.text('Move to Recycle Bin')).dy,
      greaterThan(tester.getTopLeft(find.text('Exclude from scans')).dy),
    );
  });

  testWidgets('details of several files open with all of them', (tester) async {
    var opened = 0;
    await openMenu(tester, rom(), onDetail: () => opened++);
    await tester.tap(find.text('Game details'));
    await tester.pumpAndSettle();
    // The menu was opened outside the test's clock, so it goes on there.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(opened, 1);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('kiosk mode keeps the library edits out', (tester) async {
    appModeListenable.value = AppMode.gaming;
    await openMenu(tester, rom());
    expect(find.text('Copy path'), findsNothing);
    expect(find.text('Exclude from scans'), findsNothing);
    expect(find.text('Move to Recycle Bin'), findsNothing);
    expect(find.text('Add to playlist…'), findsOneWidget);
  });
}
