import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/models/user_progress.dart';
import 'package:rarm/screens/folder_view.dart';
import 'package:rarm/services/game_lookup.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/widgets/fetch_fab.dart';
import 'package:shared_preferences/shared_preferences.dart';

Achievement _ach(int id) => Achievement(
      id: id,
      title: 'Goal $id',
      description: 'Do thing $id',
      points: 5,
      badgeName: '000$id',
      displayOrder: id,
      numAwarded: 10,
      dateEarned: DateTime.utc(2026, 2, id),
    );

void main() {
  // Any save from the folder view (here: the refresh that picks up a newly
  // added file) rewrote every game from its row, which has no achievement list
  // or set dates, and so erased what a scan and the detail dialog had stored.
  testWidgets('saving the folder keeps stored achievements and set dates',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync('fv_save');
    final dir = Directory(p.join(root.path, 'Genesis'))..createSync();
    final romPath = p.join(dir.path, 'Skyline Runner.md');
    File(romPath).writeAsStringSync('x');
    final dataDir = Directory.systemTemp.createTempSync('fv_save_data');
    addTearDown(() {
      // Best effort: Windows refuses while a failed run still holds a file.
      for (final d in [root, dataDir]) {
        try {
          d.deleteSync(recursive: true);
        } on FileSystemException {
          // Left in the temp folder for the OS to clear.
        }
      }
    });
    late final Library library;
    final setCreated = DateTime.utc(2020, 5, 6);
    final setUpdated = DateTime.utc(2021, 7, 8);
    final scanned = DateTime.utc(2026, 1, 2, 3);

    GameInfo info() => GameInfo(
          gameId: 7001,
          title: 'Skyline Runner',
          consoleName: 'Genesis/Mega Drive',
          consoleId: 1,
          achievementCount: 2,
          setCreated: setCreated,
          setUpdated: setUpdated,
          points: 30,
        );

    await tester.runAsync(() async {
      // Built here, not above: Library's write lock is a Future created at
      // construction, and one made in the test's fake-async zone never
      // completes while real IO is being awaited.
      library = Library(baseDir: dataDir);
      await library.save(SystemData(
        systemId: '',
        systemPath: dir.path,
        consoleId: 1,
        dismissedDuplicatePairs: <String>{},
        games: [
          GameEntry(
            filePath: romPath,
            fileName: 'Skyline Runner.md',
            fileSize: 1,
            md5: 'abc123',
            gameId: 7001,
            matched: true,
            noMatch: false,
            lastScanned: scanned,
            hashConsoleId: 1,
            gameInfo: info(),
            progress: UserProgress(
                gameId: 7001, earnedAchievements: 1, earnedHardcore: 0),
          ),
        ],
      ));

      await tester.pumpWidget(MaterialApp(
        home: FolderView(
          folderPaths: [dir.path],
          title: 'Genesis',
          consoleId: 1,
          enabledExtensions: const {'md'},
          library: library,
        ),
      ));
    });
    // The view's awaits mix real IO and fake-zone microtasks, so wait by
    // alternating a short real delay with a pump, until the row has loaded.
    for (var i = 0; i < 100; i++) {
      if (find.text('Skyline Runner').evaluate().isNotEmpty) break;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.text('Skyline Runner'), findsOneWidget);

    await tester.runAsync(() async {
      // The detail dialog stores the achievement list straight in the library,
      // behind the view's back, after the view has loaded its own copy.
      await saveGameDetail(
        romPath,
        info: info(),
        progress: UserProgress(
          gameId: 7001,
          earnedAchievements: 1,
          earnedHardcore: 0,
          achievements: [_ach(1), _ach(2)],
        ),
        library: library,
      );

      // A new file on disk makes the "Update" refresh save the folder.
      File(p.join(dir.path, 'Another Game.md')).writeAsStringSync('x');
    });
    await tester.pump();

    await tester.tap(find.byType(FetchFab));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Update'));
    // Poll until the refresh has saved the new file; a bounded wait, so a
    // regression fails the expect below instead of hanging.
    late SystemData saved;
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.runAsync(() async => saved = await library.load(dir.path));
      if (saved.games.length == 2) break;
    }
    expect(saved.games, hasLength(2)); // the refresh really did save
    final kept = saved.games.firstWhere((g) => g.filePath == romPath);
    expect(kept.progress!.achievements.map((a) => a.id), [1, 2]);
    expect(kept.gameInfo!.setCreated, setCreated);
    expect(kept.gameInfo!.setUpdated, setUpdated);
    expect(kept.lastScanned, scanned);
  });
}
