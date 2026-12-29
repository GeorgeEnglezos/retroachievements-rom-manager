import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rarm/screens/folder_view.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/widgets/fetch_fab.dart';
import 'package:rarm/services/filter_panel_pref.dart';
import 'package:rarm/widgets/filter_panel.dart';
import 'package:rarm/widgets/folder_toolbar.dart';
import 'package:rarm/widgets/phone_header.dart';
import 'package:rarm/widgets/rom_grid_item.dart';
import 'package:rarm/widgets/rom_row_tile.dart';
import 'package:rarm/widgets/side_menu.dart';
import 'package:rarm/widgets/ui/ui_checkbox.dart';

import 'support/fixtures.dart';

void main() {
  testWidgets('lists ROM files from every folder path', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // Sync IO: an awaited async filesystem call would deadlock under the
    // testWidgets fake clock.
    final root = Directory.systemTemp.createTempSync('fv_test');
    final a = Directory('${root.path}/PS1 USA')..createSync();
    final b = Directory('${root.path}/PS1 Eur')..createSync();
    File('${a.path}/Crash (USA).bin').writeAsStringSync('x');
    File('${b.path}/Crash (Eur).bin').writeAsStringSync('x');

    // The library uses getApplicationSupportDirectory() by default, which has
    // no plugin in widget tests; back it with a temp dir instead.
    final dataDir = Directory.systemTemp.createTempSync('fv_data');

    // listRomFiles uses real async IO (Directory.list stream + file.length()).
    // The entire widget pump must happen inside runAsync so that real IO
    // futures complete in the real event loop rather than the fake-async zone.
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: FolderView(
            folderPaths: [a.path, b.path],
            title: 'PlayStation',
            consoleId: 12,
            enabledExtensions: const {'bin'},
            library: Library(baseDir: dataDir),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();

    expect(find.text('PlayStation'), findsOneWidget); // app bar title
    expect(find.text('Crash (USA).bin'), findsOneWidget);
    expect(find.text('Crash (Eur).bin'), findsOneWidget);

    root.deleteSync(recursive: true);
    dataDir.deleteSync(recursive: true);
  });

  testWidgets('showActions:false hides the fetch entry point', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync('fv_noact');
    final a = Directory('${root.path}/SNES')..createSync();
    File('${a.path}/Blahblah (USA).sfc').writeAsStringSync('x');
    final dataDir = Directory.systemTemp.createTempSync('fv_noact_data');

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: FolderView(
            folderPaths: [a.path],
            title: 'All games',
            enabledExtensions: const {'sfc'},
            library: Library(baseDir: dataDir),
            showActions: false,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();

    expect(find.text('Blahblah (USA).sfc'), findsOneWidget); // rendered
    expect(find.byType(FetchFab), findsNothing); // but no fetch entry point

    root.deleteSync(recursive: true);
    dataDir.deleteSync(recursive: true);
  });

  testWidgets(
    'a desktop window shows the side menu, header, toolbar and filter panel',
    (tester) async {
      useDesktopViewport(tester);
      SharedPreferences.setMockInitialValues({});
      filterPanelHiddenListenable.value = false;
      final root = Directory.systemTemp.createTempSync('fv_desktop');
      final a = Directory('${root.path}/SNES')..createSync();
      File('${a.path}/Block Stacker (USA).sfc').writeAsStringSync('x');
      final dataDir = Directory.systemTemp.createTempSync('fv_desktop_data');

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: FolderView(
              folderPaths: [a.path],
              title: 'SNES',
              enabledExtensions: const {'sfc'},
              library: Library(baseDir: dataDir),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();

      expect(find.byType(SideMenu), findsOneWidget);
      expect(find.text('Library /'), findsOneWidget);
      expect(find.text('SNES'), findsWidgets); // page title
      expect(find.text('1 of 1 games shown, 1 B'), findsOneWidget);
      // The toolbar is always there now; there's no button to hide it.
      expect(find.byType(FolderToolbar), findsOneWidget);
      expect(find.byKey(const Key('toolbar_toggle')), findsNothing);
      expect(find.byType(FilterSidePanel), findsOneWidget);
      expect(find.byType(FetchFab), findsOneWidget); // the round update button

      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox());
        root.deleteSync(recursive: true);
        dataDir.deleteSync(recursive: true);
      });
    },
  );

  // Overflow stripes don't show in a profile build, so every desktop width
  // is pumped here. The filter panel must run the list's full height, the
  // panel toggle must sit at the toolbar's right end, and the subtitle must
  // show whole (the RA link folds to its icon where room is short).
  for (final width in const [900.0, 1440.0, 2576.0]) {
    testWidgets('desktop layout holds at ${width.toInt()}px', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      filterPanelHiddenListenable.value = false;
      final root = Directory.systemTemp.createTempSync('fv_widths');
      final a = Directory('${root.path}/snes')..createSync();
      File('${a.path}/Block Stacker (USA).sfc').writeAsStringSync('x');
      final dataDir = Directory.systemTemp.createTempSync('fv_widths_data');

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: FolderView(
              folderPaths: [a.path],
              title: 'Super NES',
              consoleId: 3,
              enabledExtensions: const {'sfc'},
              library: Library(baseDir: dataDir),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();

      expect(tester.takeException(), isNull);
      final panel = tester.getRect(find.byType(FilterSidePanel));
      final panelBox = tester.getRect(
        find
            .descendant(
              of: find.byType(FilterSidePanel),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect(panelBox.top, panel.top);
      expect(panelBox.bottom, panel.bottom);
      expect(panel.bottom, 900);
      // Flush right, less the toolbar's 20px end padding.
      expect(tester.getRect(find.byType(FilterPanelToggle)).right, width - 20);
      final subtitle = tester.renderObject<RenderParagraph>(
        find.text('1 of 1 games shown, 1 B'),
      );
      if (width >= 1440) expect(subtitle.didExceedMaxLines, isFalse);
      expect(find.byKey(const Key('ra_system_games')), findsOneWidget);

      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox());
        root.deleteSync(recursive: true);
        dataDir.deleteSync(recursive: true);
      });
    });
  }

  // Kiosk leaves library upkeep to Cleaning. The view stays alive under
  // Settings, so the switch is made with it already up.
  for (final desktop in const [true, false]) {
    testWidgets('the update button follows the mode on a '
        '${desktop ? 'desktop' : 'phone'}', (tester) async {
      tester.view.physicalSize =
          desktop ? const Size(1440, 900) : const Size(380, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      addTearDown(() => appModeListenable.value = AppMode.cleaning);
      SharedPreferences.setMockInitialValues({});
      final root = Directory.systemTemp.createTempSync('fv_mode');
      final a = Directory('${root.path}/snes')..createSync();
      File('${a.path}/Block Stacker (USA).sfc').writeAsStringSync('x');
      final dataDir = Directory.systemTemp.createTempSync('fv_mode_data');
      Finder update() => find.byType(FetchFab);

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: FolderView(
              folderPaths: [a.path],
              title: 'Super NES',
              consoleId: 3,
              enabledExtensions: const {'sfc'},
              library: Library(baseDir: dataDir),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();
      expect(update(), findsOneWidget);

      appModeListenable.value = AppMode.gaming;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the FAB animates out
      expect(update(), findsNothing);

      appModeListenable.value = AppMode.cleaning;
      await tester.pump();
      expect(update(), findsOneWidget);

      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox());
        root.deleteSync(recursive: true);
        dataDir.deleteSync(recursive: true);
      });
    });
  }

  // Large system text and long names, covers and list, upright and sideways.
  for (final size in kPhoneSizes) {
    for (final grid in const [true, false]) {
      testWidgets('a phone shows ${grid ? 'covers' : 'the list'} at '
          '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        final upright = size.height > size.width;
        usePhoneViewport(tester, size: size);
        SharedPreferences.setMockInitialValues({PrefKeys.folderGridView: grid});
        final root = Directory.systemTemp.createTempSync('fv_phone');
        final a = Directory('${root.path}/psx')..createSync();
        for (var i = 0; i < 8; i++) {
          File(
            '${a.path}/Neon Drift and the Endless Cavern $i (Europe) '
            '(En,Fr,De) [Hack].chd',
          ).writeAsStringSync('x');
        }
        final dataDir = Directory.systemTemp.createTempSync('fv_phone_data');

        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(platform: TargetPlatform.android),
              home: FolderView(
                folderPaths: [a.path],
                title: 'PlayStation',
                consoleId: 12,
                enabledExtensions: const {'chd'},
                library: Library(baseDir: dataDir),
              ),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 500));
        });
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('ra_system_games')), findsOneWidget);
        expect(find.byType(FetchFab), findsOneWidget);
        expect(find.byType(UiCheckbox), findsNothing);
        // Sideways the rail has Back and the header would only cost height.
        expect(
          find.byType(PhoneHeader),
          upright ? findsOneWidget : findsNothing,
        );
        if (upright) expect(find.text('8 games, 8 B'), findsOneWidget);
        if (grid) {
          final tiles = find.byType(RomGridItem);
          final top = tester.getRect(tiles.first).top;
          final columns = tiles.evaluate().where(
            (e) => tester.getRect(find.byWidget(e.widget)).top == top,
          );
          expect(columns.length, upright ? 3 : 5);
        }

        await tester.tap(find.text('Sort and filter'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Matched'));
        await tester.tap(find.text('Matched'));
        await tester.pumpAndSettle();
        expect(find.text('0 of 8 games shown'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(find.byType(RomGridItem), findsNothing);
        expect(find.byType(RomRowTile), findsNothing);

        await tester.runAsync(() async {
          await tester.pumpWidget(const SizedBox());
          root.deleteSync(recursive: true);
          dataDir.deleteSync(recursive: true);
        });
      });
    }
  }
}
