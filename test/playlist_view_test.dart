import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/screens/playlist_view.dart';
import 'package:rarm/services/filter_panel_pref.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/widgets/filter_panel.dart';
import 'package:rarm/widgets/playlist_toolbar.dart';
import 'package:rarm/widgets/side_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixtures.dart';

void main() {
  testWidgets('the Trash on a desktop window: menu, header, note and panel', (
    tester,
  ) async {
    useDesktopViewport(tester);
    SharedPreferences.setMockInitialValues({});
    filterPanelHiddenListenable.value = false;
    final dataDir = Directory.systemTemp.createTempSync('pv_desktop_data');

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: PlaylistView(
            playlistId: trashId,
            playlistName: 'Trash',
            playlistStore: PlaylistStore()..clear(),
            library: Library(baseDir: dataDir),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(SideMenu), findsOneWidget);
    expect(find.text('Library /'), findsOneWidget);
    expect(find.text('Trash'), findsWidgets);
    expect(find.byType(PlaylistToolbar), findsOneWidget);
    expect(find.text(PlaylistStrings.trashNote), findsOneWidget);
    expect(find.byType(FilterSidePanel), findsOneWidget);

    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox());
      dataDir.deleteSync(recursive: true);
    });
  });

  // Overflow stripes don't show in a profile build, so every desktop width is
  // pumped. The panel toggle ends the toolbar flush right at each one.
  for (final width in const [900.0, 1440.0, 2576.0]) {
    testWidgets('the Trash lays out at ${width.toInt()}px', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      filterPanelHiddenListenable.value = false;
      final dataDir = Directory.systemTemp.createTempSync('pv_widths_data');

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: PlaylistView(
              playlistId: trashId,
              playlistName: 'Trash',
              playlistStore: PlaylistStore()..clear(),
              library: Library(baseDir: dataDir),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();

      expect(tester.takeException(), isNull);
      // Less the toolbar's 20px end padding.
      expect(tester.getRect(find.byType(FilterPanelToggle)).right, width - 20);
      expect(tester.getRect(find.byType(FilterSidePanel)).bottom, 900);

      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox());
        dataDir.deleteSync(recursive: true);
      });
    });
  }
}
