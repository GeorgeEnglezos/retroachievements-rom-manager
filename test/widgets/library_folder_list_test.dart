import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/home_index.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/library_folders.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/scraper/rom_path_key.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/library_folder_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _here = p.join('drive', 'here');
final _away = p.join('drive', 'away');

class _Library extends Library {
  @override
  Future<void> refreshMissingSystems() async {}

  @override
  Future<List<SystemSummary>> summaries() async => [
    for (final (folder, name) in [
      (_here, 'gb'),
      (_here, 'snes'),
      (_away, 'gb'),
    ])
      SystemSummary(
        systemPath: p.join(folder, name),
        systemId: '$folder$name',
        name: name,
        consoleId: null,
        totalGames: 3,
        gamesScanned: 0,
        gamesWithAchievements: 0,
        totalSizeBytes: 0,
        lastScanned: null,
      ),
  ];
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await saveLibraryFolders([_here, _away]);
    offlineFoldersListenable.value = {romPathKey(_away)};
  });
  tearDown(() {
    libraryFoldersListenable.value = const [];
    offlineFoldersListenable.value = const {};
    ScanProgress.instance.stop();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: uiTheme(UiTokens.standard),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LibraryFolderList(library: _Library()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inRow(String folder, Finder what) => find.descendant(
    of: find.byKey(ValueKey('library-folder-$folder')),
    matching: what,
  );

  for (final size in const [Size(360, 740), Size(1200, 800)]) {
    testWidgets('each folder says what is in it at ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await open(tester);

      expect(inRow(_here, find.text('2 systems, 6 games')), findsOneWidget);
      expect(
        inRow(_here, find.text(LibraryFolderStrings.find)),
        findsNothing,
      );
      expect(
        inRow(
          _away,
          find.text('Folder not found. Its 3 games stay in the library.',
              findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        inRow(_away, find.text(LibraryFolderStrings.find)),
        findsOneWidget,
      );
    });
  }

  testWidgets('removing asks first, and only a yes removes', (tester) async {
    await open(tester);
    for (final (button, left) in [
      (LibraryStrings.cancelButton, [_here, _away]),
      (LibraryStrings.removeButton, [_away]),
    ]) {
      await tester.tap(inRow(_here, find.byType(IconButton)));
      await tester.pumpAndSettle();
      expect(find.textContaining('No file is deleted'), findsOneWidget);
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(libraryFoldersListenable.value, left);
    }
  });

  testWidgets('the folders stay put while a job runs', (tester) async {
    await open(tester);
    ScanProgress.instance.publish(running: true, title: 'Scanning');
    await tester.tap(inRow(_here, find.byType(IconButton)));
    await tester.pumpAndSettle();
    expect(find.text(StorageStrings.waitForOther), findsOneWidget);
    expect(find.text(LibraryFolderStrings.removeTitle), findsNothing);
  });
}
