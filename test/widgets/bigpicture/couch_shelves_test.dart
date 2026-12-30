import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/services/couch_rows.dart';
import 'package:rarm/widgets/bigpicture/couch_shelves.dart';
import 'package:rarm/widgets/ui/console_card.dart';

import '../../support/fixtures.dart';

RomResult _g(
  String path,
  String title,
  String? console,
  int players, {
  int? consoleId,
}) => RomResult(filePath: path, fileName: '$title.sfc')
  ..gameTitle = title
  ..consoleName = console
  ..consoleId = consoleId
  ..numPlayersCasual = players;

Future<List<RomResult>> _pump(
  WidgetTester tester, {
  bool desktop = true,
  double? width,
}) async {
  if (width != null) {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  } else if (desktop) {
    useDesktopViewport(tester);
  }
  final opened = <RomResult>[];
  final rows = playNextRows([
    _g('/a', 'Aster Drift', 'Console A', 1500),
    _g('/b', 'Bramble Keep', 'Console B', 2400),
    _g('/c', 'Cinder Path', null, 30),
    // A known console with a two-line name.
    _g(
      '/d',
      'Dune Relay',
      'A Console With A Rather Long Name',
      9,
      consoleId: 3,
    ),
  ]);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ConsoleBrowser(
          rows: rows.consoles,
          overall: rows.overall,
          onOpen: opened.add,
        ),
      ),
    ),
  );
  await tester.pump();
  return opened;
}

void main() {
  testWidgets('starts on All consoles, ranked by players with the console', (
    tester,
  ) async {
    await _pump(tester);

    // The tile and the panel title.
    expect(find.text('All consoles'), findsNWidgets(2));
    expect(find.text('Top 20 by players'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Bramble Keep'), findsOneWidget);
    // Its tile and the console line under the game.
    expect(find.text('Console B'), findsNWidgets(2));
    expect(find.textContaining('2,400'), findsOneWidget);
    expect(
      find.textContaining('Folders without a known console'),
      findsOneWidget,
    );
  });

  testWidgets('picking a console lists only its games', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('Other'));
    await tester.pump();

    expect(find.text('Cinder Path'), findsOneWidget);
    expect(find.text('Bramble Keep'), findsNothing);
  });

  testWidgets('tapping a game opens it', (tester) async {
    final opened = await _pump(tester);

    await tester.tap(find.text('Aster Drift'));
    expect(opened.single.filePath, '/a');
  });

  testWidgets('a phone lays out the grid and the panel without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, desktop: false);

    expect(tester.takeException(), isNull);
    expect(find.text('Bramble Keep'), findsOneWidget);
  });

  testWidgets('a phone slides the systems over a full-width list', (
    tester,
  ) async {
    await _pump(tester, width: 360);

    expect(tester.takeException(), isNull);
    // The system row sits above the first game, which spans the screen.
    final all = tester.getRect(find.text('All consoles').first);
    final game = find.ancestor(
        of: find.text('Bramble Keep'), matching: find.byType(InkWell));
    expect(tester.getRect(game.first).width, 360);
    expect(tester.getRect(game.first).top, greaterThan(all.bottom));

    await tester.tap(find.text('Console A').first);
    await tester.pump();
    expect(find.text('Aster Drift'), findsOneWidget);
    expect(find.text('Bramble Keep'), findsNothing);
  });

  // Overflow stripes don't show in profile builds, so the test is the guard.
  for (final width in [900.0, 1440.0, 2576.0]) {
    testWidgets('every tile keeps its count on the bottom line at $width wide',
        (tester) async {
      await _pump(tester, width: width);

      expect(tester.takeException(), isNull);
      // A two-line name and a one-line one leave the count the same distance
      // from the tile's bottom edge.
      double gap(Finder count) =>
          tester
              .getRect(find
                  .ancestor(of: count, matching: find.byType(ConsoleCard))
                  .first)
              .bottom -
          tester.getRect(count).bottom;
      final counts = find.text('1 game');
      expect(gap(counts.first), gap(counts.last));
    });
  }
}
