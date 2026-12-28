import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/console_map.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/widgets/home_search.dart';
import 'package:rarm/widgets/rom_list_view.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

GameEntry _matched(String dir) => GameEntry(
  filePath: '$dir/Blahblah (USA).sfc',
  fileName: 'Blahblah (USA).sfc',
  fileSize: 1024,
  md5: 'abc',
  gameId: 77,
  matched: true,
  noMatch: false,
  lastScanned: DateTime(2026),
  gameInfo: GameInfo(
    gameId: 77,
    title: 'Blahblah',
    consoleName: 'SNES',
    achievementCount: 10,
  ),
  progress: null,
);

void main() {
  testWidgets('the dialog opened from a search hit carries the row actions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    PlaylistStore().clear();
    final dataDir = Directory.systemTemp.createTempSync('hs_data');
    addTearDown(() => dataDir.deleteSync(recursive: true));
    // Seeded as a system file rather than through Library.save(): a widget test
    // that saves and then pumps hangs (see cull_screen_test.dart).
    Directory('${dataDir.path}/data/systems').createSync(recursive: true);
    File('${dataDir.path}/data/systems/snes.json').writeAsStringSync(
      jsonEncode(
        SystemData(
          systemId: 'snes',
          systemPath: '${dataDir.path}/SNES',
          games: [_matched('${dataDir.path}/SNES')],
          dismissedDuplicatePairs: const {},
          consoleId: 3,
        ).toJson(),
      ),
    );
    final lib = Library(baseDir: dataDir);

    // Real disk IO throughout (library reads, prefs), so the whole pump runs in
    // the real event loop instead of the fake-async zone.
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeSearch(
              store: PlaylistStore(),
              onPlaylistChanged: () async {},
              idleActions: const [],
              library: lib,
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).first, 'Blahblah');
      // Past the 300ms search debounce. pumpAndSettle is unusable here: the
      // pending-search spinner never settles.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await tester.pump();

      // Scoped to the results: the search field holds the same string.
      await tester.tap(
        find.descendant(
          of: find.byType(RomListView),
          matching: find.text('Blahblah'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300)); // dialog transition
    });

    // All three only render when the call site passes store/onPlaylistChanged/
    // onFetch, which this one used to omit.
    expect(find.text('Favorite'), findsOneWidget);
    expect(find.text('Add to playlist'), findsOneWidget);
    expect(find.text('Sync progress'), findsOneWidget);
  });

  testWidgets('desktop: the header gets the search summary and excludes '
      'become removable tags', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dataDir = Directory.systemTemp.createTempSync('hs_desk');
    addTearDown(() => dataDir.deleteSync(recursive: true));
    Directory('${dataDir.path}/data/systems').createSync(recursive: true);
    File('${dataDir.path}/data/systems/snes.json').writeAsStringSync(
      jsonEncode(
        SystemData(
          systemId: 'snes',
          systemPath: '${dataDir.path}/SNES',
          games: [_matched('${dataDir.path}/SNES')],
          dismissedDuplicatePairs: const {},
          consoleId: 3,
        ).toJson(),
      ),
    );
    final lib = Library(baseDir: dataDir);
    String? summary = 'idle';

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeSearch(
              store: PlaylistStore(),
              onPlaylistChanged: () async {},
              idleActions: const [],
              library: lib,
              header: (s) {
                summary = s;
                return const SizedBox.shrink();
              },
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      expect(summary, isNull);
      await tester.enterText(find.byType(TextField).first, 'Blahblah');
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await tester.pump();
      expect(summary, '1 result for "Blahblah": 0 systems, 1 game');

      await tester.enterText(find.byType(TextField).at(1), 'beta');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
    });
    expect(find.text('Not "beta"'), findsOneWidget);
    expect(find.text('Grouped list'), findsOneWidget);
    expect(find.text('Refresh results'), findsOneWidget);
  });

  // The desktop toolbar: tools flush right and the grouped results named by
  // the system's full name, with no overflow from the narrowest desktop to a
  // maximized window (overflow stripes don't show in profile builds).
  for (final width in [900.0, 1440.0, 2576.0]) {
    testWidgets('desktop toolbar at $width wide', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final dataDir = Directory.systemTemp.createTempSync('hs_bar');
      addTearDown(() => dataDir.deleteSync(recursive: true));
      Directory('${dataDir.path}/data/systems').createSync(recursive: true);
      File('${dataDir.path}/data/systems/snes.json').writeAsStringSync(
        jsonEncode(
          SystemData(
            systemId: 'snes',
            systemPath: '${dataDir.path}/SNES',
            games: [_matched('${dataDir.path}/SNES')],
            dismissedDuplicatePairs: const {},
            consoleId: 3,
          ).toJson(),
        ),
      );
      const tool = Key('tool');

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: HomeSearch(
                store: PlaylistStore(),
                onPlaylistChanged: () async {},
                idleActions: const [],
                idleTrailing: const [
                  SizedBox(key: tool, width: 300, height: 36),
                ],
                library: Library(baseDir: dataDir),
                header: (_) => const SizedBox.shrink(),
                child: const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField).first, 'Blahblah');
        await Future<void>.delayed(const Duration(milliseconds: 600));
        await tester.pump();
      });

      expect(tester.takeException(), isNull);
      expect(tester.getTopRight(find.byKey(tool)).dx, width - 29);
      expect(
        tester.getTopRight(find.widgetWithText(UiButton, 'Refresh results')).dx,
        moreOrLessEquals(width - 29, epsilon: 0.5),
      );
      expect(find.textContaining(ConsoleMap.nameFor(3)!), findsOneWidget);
    });
  }
}
