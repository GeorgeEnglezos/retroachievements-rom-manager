import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/screens/storage_screen.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/app_shell.dart';
import 'package:rarm/widgets/page_header.dart';
import 'package:rarm/widgets/phone_header.dart';
import 'package:rarm/widgets/rom_list_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

void main() {
  Future<void> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final dataDir = Directory.systemTemp.createTempSync('storage_screen');
    addTearDown(() => dataDir.deleteSync(recursive: true));
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StorageScreen(library: Library(baseDir: dataDir)),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
  }

  // Two disc systems on disk: psx (1 KB) and ps2 (4 KB) of raw .iso images.
  Future<void> pumpSeeded(WidgetTester tester, double width) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final dataDir = Directory.systemTemp.createTempSync('storage_data');
    final root = Directory.systemTemp.createTempSync('storage_root');
    addTearDown(() {
      dataDir.deleteSync(recursive: true);
      root.deleteSync(recursive: true);
    });
    // Seeded as system files rather than through Library.save(): a widget
    // test that saves and then pumps hangs (see cull_screen_test.dart).
    final systems = Directory(p.join(dataDir.path, 'data', 'systems'))
      ..createSync(recursive: true);
    for (final (name, bytes) in [('psx', 1000), ('ps2', 4000)]) {
      final dir = Directory(p.join(root.path, name))..createSync();
      final file = File(p.join(dir.path, 'Game.iso'))
        ..writeAsBytesSync(List.filled(bytes, 0));
      File(p.join(systems.path, '$name.json')).writeAsStringSync(jsonEncode(
        SystemData(
          systemId: name,
          systemPath: dir.path,
          games: [GameEntry.unscanned(file.path, fileSize: bytes)],
          dismissedDuplicatePairs: const {},
        ).toJson(),
      ));
    }
    final lib = Library(baseDir: dataDir);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: StorageScreen(library: lib))),
      );
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pump();
  }

  // Overflow stripes don't show in profile builds, so the test is the guard.
  for (final width in [900.0, 1440.0, 2576.0]) {
    testWidgets('lays out without overflow at $width wide', (tester) async {
      await pumpSeeded(tester, width);
      expect(tester.takeException(), isNull);
      expect(find.byType(RomListView), findsOneWidget);
    });
  }

  testWidgets('row bars measure against the biggest system', (tester) async {
    await pumpSeeded(tester, 1440);
    final factors = tester
        .widgetList<FractionallySizedBox>(find.descendant(
            of: find.byType(RomListView),
            matching: find.byType(FractionallySizedBox)))
        .map((b) => b.widthFactor)
        .toList();
    // ps2 is the full bar, psx a quarter of it (not a fifth of the total).
    expect(factors, [1.0, 0.25]);
  });

  testWidgets('the advisor draws its size bars at their full height',
      (tester) async {
    await pumpSeeded(tester, 1440);
    final saved = find.byWidgetPredicate((w) =>
        w is ColoredBox && w.color == UiTokens.standard.progress);
    expect(saved, findsWidgets);
    expect(tester.getSize(saved.first).height, 10);
  });

  testWidgets('a picked cover shows on a game that has no match', (
    tester,
  ) async {
    addTearDown(ScrapedStore.instance.clear);
    await pumpSeeded(tester, 1440);
    final root = tester
        .widget<StorageScreen>(find.byType(StorageScreen))
        .library!;
    await tester.runAsync(() async {
      final ps2 = (await root.summaries())
          .firstWhere((s) => p.basename(s.systemPath) == 'ps2')
          .systemPath;
      ScrapedStore.instance.seed(
        ScrapedGame.untitled(
          p.join(ps2, 'Game.iso'),
          images: const {ScrapedGame.chosen: 'picked.png'},
        ),
      );
      await tester.tap(find.text('PlayStation 2').first);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    expect(find.text('Game.iso'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is Image && '${w.image}'.contains('picked.png') ||
            w is Image &&
                w.image is ResizeImage &&
                '${(w.image as ResizeImage).imageProvider}'.contains(
                  'picked.png',
                ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('desktop: the page header sits over the empty message', (
    tester,
  ) async {
    useDesktopViewport(tester);
    await pump(tester);

    expect(find.widgetWithText(PageHeader, 'Storage'), findsOneWidget);
    expect(
      find.text('No scanned sizes yet. Scan a folder first.'),
      findsOneWidget,
    );
  });

  group('phone', () {
    testWidgets('full names, counts and the saving in one line', (
      tester,
    ) async {
      await pumpSeeded(tester, 360);

      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(PhoneHeader, 'Storage'), findsOneWidget);
      expect(find.text('2 systems, largest first'), findsOneWidget);
      expect(find.text('PlayStation 2'), findsOneWidget);
      expect(find.text('ps2, 1 game'), findsOneWidget);
      expect(find.textContaining('Compression could free'), findsOneWidget);
      expect(find.text('2 games in 2 systems'), findsOneWidget);
    });

    testWidgets('the saving opens the whole advisor', (tester) async {
      await pumpSeeded(tester, 360);

      await tester.tap(find.textContaining('Compression could free'));
      await tester.pumpAndSettle();

      expect(find.text('Compression advisor'), findsOneWidget);
      expect(find.text('Size after converting'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Back closes an open system, then has nothing to close', (
      tester,
    ) async {
      await pumpSeeded(tester, 360);
      final back = shellTabBack[kStorageDest]!;
      expect(back(), isFalse);

      await tester.runAsync(() async {
        await tester.tap(find.text('PlayStation 2'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();
      expect(find.widgetWithText(PhoneHeader, 'PlayStation 2'), findsOneWidget);
      expect(find.byType(RomListView), findsOneWidget);

      expect(back(), isTrue);
      await tester.pump();
      expect(find.widgetWithText(PhoneHeader, 'Storage'), findsOneWidget);
    });
  });

  testWidgets('phone: no page header', (tester) async {
    await pump(tester);

    expect(find.byType(PageHeader), findsNothing);
    expect(
      find.text('No scanned sizes yet. Scan a folder first.'),
      findsOneWidget,
    );
  });
}
