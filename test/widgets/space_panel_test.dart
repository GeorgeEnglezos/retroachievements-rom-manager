import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/space_finder.dart';
import 'package:rarm/services/space_worker.dart';
import 'package:rarm/widgets/space_panel.dart';
import 'package:rarm/widgets/ui/ui_button.dart';

import '../support/fixtures.dart';

/// Hands out results as the test says, without touching a file.
class _FakeWorker extends SpaceWorker {
  Completer<void>? _run;

  @override
  Future<void> start(SpaceAdvice advice, List<SpaceItem> chosen) async {
    this.advice = advice;
    items = chosen;
    results.clear();
    running = true;
    notifyListeners();
    await (_run = Completer<void>()).future;
  }

  void finish(SpaceOutcome outcome, {int freed = 0, String? detail}) {
    results.add(SpaceResult(items[results.length], outcome,
        freed: freed, detail: detail));
    if (results.length == items.length) {
      running = false;
      _run!.complete();
    }
    notifyListeners();
  }
}

SpaceItem _item(String name, int saving) =>
    SpaceItem([p.join('roms', name)], bytes: saving * 3, saving: saving);

const _mb = 1024 * 1024;

final _advice = [
  SpaceAdvice(
    systemPath: '3ds',
    consoleId: 62,
    action: SpaceAction.trim,
    items: [_item('Moon Quest.cci', 300 * _mb), _item('Sky Kart.cci', 200 * _mb)],
    leftOut: const {LeftOut.keepsSave: 2},
  ),
  SpaceAdvice(
    systemPath: '3ds',
    consoleId: 62,
    action: SpaceAction.fixMark,
    items: [_item('Wrong Mark.cci', 0)],
  ),
  SpaceAdvice(
    systemPath: 'gc',
    consoleId: 16,
    action: SpaceAction.toRvz,
    items: [_item('Glass Canyon.iso', 700 * _mb), _item('River.iso', 600 * _mb)],
  ),
  SpaceAdvice(
    systemPath: 'psx',
    consoleId: 12,
    action: SpaceAction.toChd,
    items: [_item('Tin Parade.cue', 250 * _mb)],
  ),
];

void main() {
  Future<_FakeWorker> pump(
    WidgetTester tester, {
    List<SpaceAdvice>? advice,
    String? chdman = 'chdman',
    String? dolphin = 'DolphinTool',
  }) async {
    useDesktopViewport(tester);
    final worker = _FakeWorker();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 352,
          child: SpacePanel(
            advice: advice ?? _advice,
            nameFor: (path) => path.toUpperCase(),
            fill: true,
            worker: worker,
            findChdman: () async => chdman,
            findDolphinTool: () async => dolphin,
          ),
        ),
      ),
    ));
    await tester.pump();
    return worker;
  }

  bool enabled(WidgetTester tester, String label, [int at = 0]) =>
      tester
          .widget<UiButton>(find.widgetWithText(UiButton, label).at(at))
          .onPressed !=
      null;

  testWidgets('a line per job; games that free nothing are not counted', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('2.0 GB in 5 games', findRichText: true),
        findsOneWidget);
    expect(find.text('Trim 2 games, frees 500.0\u00A0MB'), findsOneWidget);
    expect(find.text('1 game wrongly marked as encrypted'), findsOneWidget);
    expect(find.text('2 games to RVZ, about 1.3\u00A0GB'), findsOneWidget);
    expect(enabled(tester, 'Convert', 0), isTrue);
    expect(enabled(tester, 'Convert', 1), isTrue);
    expect(find.textContaining('chdman'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each format waits for its own tool', (tester) async {
    await pump(tester, chdman: null);
    expect(find.text('CHD needs a tool called chdman'), findsOneWidget);
    expect(find.text('Go to MAME on GitHub ↗'), findsOneWidget);
    expect(find.text('Choose chdman file'), findsOneWidget);
    expect(enabled(tester, 'Convert', 0), isTrue);
    expect(enabled(tester, 'Convert', 1), isFalse);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, dolphin: null);
    expect(find.text("RVZ needs Dolphin's converter"), findsOneWidget);
    expect(enabled(tester, 'Convert', 0), isFalse);
    expect(enabled(tester, 'Convert', 1), isTrue);
  });

  testWidgets('nothing to do', (tester) async {
    await pump(tester, advice: const []);
    expect(find.text('Nothing to free up in your library.'), findsOneWidget);
    expect(find.textContaining('estimates'), findsNothing);
  });

  testWidgets('only wrongly marked games: no empty total', (tester) async {
    await pump(tester, advice: [_advice[1]]);
    expect(find.text('No space to free up, but 1 game can be fixed.'),
        findsOneWidget);
    expect(find.textContaining('0 B', findRichText: true), findsNothing);
  });

  testWidgets('only the ticked games are worked on', (tester) async {
    final worker = await pump(tester);
    await tester.tap(find.text('Trim'));
    await tester.pumpAndSettle();
    expect(find.text('Trim 3DS games'), findsOneWidget);
    expect(
        find.text('2 games are left out: the save is kept in that space.'),
        findsOneWidget);

    await tester.tap(find.text('All games'));
    await tester.pump();
    expect(enabled(tester, 'Trim 0 games'), isFalse);
    await tester.tap(find.text('Sky Kart'));
    await tester.pump();
    await tester.tap(find.text('Trim 1 game'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(worker.items.map((i) => p.basename(i.path)), ['Sky Kart.cci']);
    expect(find.text('Trimming, game 1 of 1'), findsNWidgets(2));
    worker.finish(SpaceOutcome.done, freed: 200 * _mb);
    await tester.pumpAndSettle();
    expect(find.text('1 game trimmed'), findsNWidgets(2));
    expect(find.text('200.0 MB freed.'), findsOneWidget);
  });

  testWidgets('a run goes on with its window closed, and can be shown again', (
    tester,
  ) async {
    final worker = await pump(tester);
    await tester.tap(find.text('Convert').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convert 2 games'));
    await tester.pump(const Duration(milliseconds: 400));
    worker.finish(SpaceOutcome.done, freed: 700 * _mb);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('done, 700.0 MB smaller'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    // Not settled: the bar keeps moving.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Converting, game 2 of 2'), findsOneWidget);
    expect(enabled(tester, 'Trim'), isFalse);

    worker.finish(SpaceOutcome.toolFailed, detail: 'first\ndisk full');
    await tester.pumpAndSettle();
    expect(find.text('1 game converted, 1 not changed'), findsOneWidget);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text('1 game converted'), findsOneWidget);
    expect(find.text('River was not changed'), findsOneWidget);
    expect(find.textContaining('It said: disk full'), findsOneWidget);
    expect(find.text('Open Recycle Bin'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Show'), findsNothing);
    expect(enabled(tester, 'Trim'), isTrue);
  });

}
