import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/console_map.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/widgets/app_shell.dart';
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

// Polls until [finder] matches: a fixed delay is too short on a busy machine.
// For use inside tester.runAsync, where the shared pumpUntilFound can't nest.
// Gives up after about 10 seconds and leaves the failure to the next check.
Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 500 && finder.evaluate().isEmpty; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump();
  }
}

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
              idle: (field) => field ?? const SizedBox.shrink(),
              library: lib,
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).first, 'Blahblah');
      // pumpAndSettle is unusable here: the pending-search spinner never
      // settles.
      await _waitFor(tester, find.byType(RomListView));

      // Scoped to the results: the search field holds the same string.
      await tester.tap(
        find.descendant(
          of: find.byType(RomListView),
          matching: find.text('Blahblah'),
        ),
      );
      await _waitFor(tester, find.text('Favorite'));
      await tester.pump(const Duration(milliseconds: 300)); // dialog transition
    });

    // All three only render when the call site passes store/onPlaylistChanged/
    // onFetch, which this one used to omit.
    expect(find.text('Favorite'), findsOneWidget);
    expect(find.text('Add to playlist'), findsOneWidget);
    expect(find.text('Sync progress'), findsOneWidget);
  });

  testWidgets('a game that was converted shows its new file in the results', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final dataDir = Directory.systemTemp.createTempSync('hs_replace');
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
    await tester.runAsync(() async {
      // In here, so its write lock runs on real time too.
      final lib = Library(baseDir: dataDir);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeSearch(
              store: PlaylistStore(),
              onPlaylistChanged: () async {},
              idle: (field) => field ?? const SizedBox.shrink(),
              library: lib,
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).first, 'Blahblah');
      await _waitFor(tester, find.text('1.0 KB'));
      expect(find.text('1.0 KB'), findsOneWidget);

      final old = '${dataDir.path}/SNES/Blahblah (USA).sfc';
      await lib.replaceFile(old, old, 2048);
      await _waitFor(tester, find.text('2.0 KB'));
    });
    expect(find.text('2.0 KB'), findsOneWidget);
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
              idle: (field) => field ?? const SizedBox.shrink(),
              library: lib,
              header: (s) {
                summary = s;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(summary, isNull);
      await tester.enterText(find.byType(TextField).first, 'Blahblah');
      await _waitFor(tester, find.byType(RomListView));
      expect(summary, '1 result for "Blahblah": 0 systems, 1 game');

      await tester.enterText(find.byType(TextField).at(1), 'beta');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _waitFor(tester, find.text('Not "beta"'));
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
                idle: (field) => field ?? const SizedBox.shrink(),
                idleTrailing: const [
                  SizedBox(key: tool, width: 300, height: 36),
                ],
                library: Library(baseDir: dataDir),
                header: (_) => const SizedBox.shrink(),
                ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField).first, 'Blahblah');
        await _waitFor(tester, find.byType(RomListView));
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

  testWidgets('phone: one field, then the exclude box, options and Back', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final dataDir = Directory.systemTemp.createTempSync('hs_phone');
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

    Future<void> settle() async {
      await Future<void>.delayed(Duration.zero);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeSearch(
              store: PlaylistStore(),
              onPlaylistChanged: () async {},
              library: Library(baseDir: dataDir),
              idle: (field) =>
                  ListView(children: [const Text('idle page'), field!]),
            ),
          ),
        ),
      );
      final back = shellTabBack[kLibraryDest]!;
      expect(back(), isFalse);

      await tester.tap(find.byType(TextField));
      await tester.pump();
      tester.testTextInput.enterText('Blahblah');
      await _waitFor(tester, find.text('1 game found'));
      await settle();
      // The field moved to the top bar and kept the keyboard.
      expect(find.text('idle page'), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(find.text('1 game found'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Exclude words'));
      await settle();
      expect(find.byType(TextField), findsNWidgets(2));
      await tester.enterText(find.byType(TextField).at(1), 'usa');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _waitFor(tester, find.text('Nothing found for "Blahblah"'));
      await settle();
      expect(find.text('Not "usa"'), findsOneWidget);
      expect(find.text('Nothing found for "Blahblah"'), findsOneWidget);

      await tester.tap(find.byTooltip('Search options'));
      await settle();
      expect(find.text('Grouped list'), findsOneWidget);
      await tester.tap(find.text('Flat list'));
      await settle();
      expect(find.text('Flat list'), findsNothing);

      expect(back(), isTrue);
      await settle();
      expect(find.text('idle page'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });
  });
}
