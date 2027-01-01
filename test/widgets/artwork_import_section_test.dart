import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/library_folders.dart';
import 'package:rarm/services/scraper/frontend_import.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/artwork_import_section.dart';
import 'package:rarm/widgets/found_artwork_list.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

FrontendImport app(String id, String name, int games) => FrontendImport(
      frontendId: id,
      name: name,
      folders: const [],
      games: [
        for (var i = 0; i < games; i++)
          ScrapedGame(
              romPath: '$i.sfc',
              title: '',
              desc: i == 0 ? 'About it' : null,
              images: {'boxart': '$i.png'}),
      ],
      systems: const {'snes'},
    );

void main() {
  late Directory tmp;
  late Library library;
  final stored = <String>[];
  final searched = <String?>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tmp = Directory.systemTemp.createTempSync('artwork_section');
    library = Library(baseDir: tmp);
    stored.clear();
    searched.clear();
    libraryFoldersListenable.value = [tmp.path];
  });
  tearDown(() {
    libraryFoldersListenable.value = const [];
    tmp.deleteSync(recursive: true);
  });

  Finder button(String label) => find.widgetWithText(UiButton, label);
  bool enabled(WidgetTester t, String label) =>
      t.widget<UiButton>(button(label)).onPressed != null;

  // The library reads real files, which only finish on the real event loop.
  Future<void> press(WidgetTester tester, String label) => tester.runAsync(() async {
        await tester.tap(button(label));
        await tester.pump();
        for (var i = 0;
            i < 200 &&
                find.text(ArtworkStrings.searching).evaluate().isNotEmpty;
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });

  // The first search explains itself before it starts.
  Future<void> search(WidgetTester tester) async {
    await tester.tap(button(ArtworkStrings.search));
    await tester.pumpAndSettle();
    expect(searched, isEmpty);
    await press(tester, ArtworkStrings.searchStart);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    List<FrontendImport> found, {
    bool scanned = true,
  }) async {
    if (scanned) {
      await tester.runAsync(() async {
        final system = p.join(tmp.path, 'snes');
        await library.save(SystemData(
          systemId: '',
          systemPath: system,
          dismissedDuplicatePairs: <String>{},
          consoleId: 3,
          games: [GameEntry.unscanned(p.join(system, 'Racer.sfc'))],
        ));
      });
    }
    await tester.pumpWidget(MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: Scaffold(
        body: SingleChildScrollView(
          child: ArtworkImportSection(
            library: library,
            find: (root, paths, {folder}) async {
              searched.add(folder);
              return found;
            },
            pick: (_) async => 'picked',
            store: (i) async => stored.addAll(i.map((e) => e.frontendId)),
          ),
        ),
      ),
    ));
  }

  testWidgets('imports the ticked apps with one button', (tester) async {
    await open(tester, [
      app('gamelist', 'Skraper', 1007),
      app('es-de', 'ES-DE', 2),
    ]);
    await search(tester);

    expect(
        find.text('Found pictures for 1,007 games and details for 1 game, '
            'in 1 system'),
        findsOneWidget);
    expect(button('Import from 2 ticked apps'), findsOneWidget);
    expect(stored, isEmpty);

    await tester.tap(find.text('Skraper'));
    await tester.pump();
    await tester.tap(button('Import from ES-DE'));
    await tester.pumpAndSettle();
    expect(stored, ['es-de']);
    // The list stays: what was imported says so, the rest can still be.
    expect(
        find.textContaining(
            'Imported pictures for 2 games and details for 1 game'),
        findsOneWidget);
    expect(enabled(tester, ArtworkStrings.searchAgain), isTrue);
    await tester.tap(find.text('Skraper'));
    await tester.pump();
    await tester.tap(button('Import from Skraper'));
    await tester.pumpAndSettle();
    expect(stored, ['es-de', 'gamelist']);
    expect(enabled(tester, ArtworkStrings.importedAll), isFalse);
  });

  testWidgets('cancelling the explanation searches nothing', (tester) async {
    await open(tester, const []);
    await tester.tap(button(ArtworkStrings.search));
    await tester.pumpAndSettle();
    await tester.tap(button(ArtworkStrings.cancel));
    await tester.pumpAndSettle();
    expect(searched, isEmpty);
    expect(enabled(tester, ArtworkStrings.search), isTrue);
  });

  testWidgets('nothing ticked, nothing to import', (tester) async {
    await open(tester, [app('es-de', 'ES-DE', 2)]);
    await search(tester);
    await tester.tap(find.text('ES-DE'));
    await tester.pump();
    expect(enabled(tester, 'Import'), isFalse);
  });

  testWidgets('a chosen folder is the only one searched', (tester) async {
    await open(tester, const []);
    await press(tester, ArtworkStrings.chooseFolder);
    expect(searched, ['picked']);
    expect(find.text(ArtworkStrings.nothingInFolder('picked')), findsOneWidget);
    await press(tester, ArtworkStrings.searchAgain);
    expect(searched, ['picked', null]);
    expect(find.text(ArtworkStrings.nothingFound), findsOneWidget);
  });

  testWidgets('an unscanned library is told to scan first', (tester) async {
    await open(tester, const [], scanned: false);
    await search(tester);
    expect(searched, isEmpty);
    expect(find.text(ArtworkStrings.needsScan), findsOneWidget);
  });

  testWidgets('the question after a scan can be skipped', (tester) async {
    List<FrontendImport>? answer = const [];
    await tester.pumpWidget(MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: Builder(
        builder: (context) => UiButton(
          label: 'open',
          onPressed: () async => answer = await showFoundArtworkDialog(
              context, [app('es-de', 'ES-DE', 2)]),
        ),
      ),
    ));
    await tester.tap(button('open'));
    await tester.pumpAndSettle();
    expect(find.text('ES-DE'), findsOneWidget);
    await tester.tap(button(ArtworkStrings.skip));
    await tester.pumpAndSettle();
    expect(find.text('ES-DE'), findsNothing);
    expect(answer, isNull);
  });
}
