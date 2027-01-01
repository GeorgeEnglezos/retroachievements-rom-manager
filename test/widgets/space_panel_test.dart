import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/space_finder.dart';
import 'package:rarm/services/space_worker.dart';
import 'package:rarm/widgets/space_panel.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:rarm/services/switch_grouping.dart';
import 'package:rarm/services/switch_sets.dart';
import 'package:rarm/widgets/switch_files_section.dart';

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
    int? free,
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
            findFreeSpace: (_) async => free,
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
    expect(ScanProgress.instance.title, 'Trimming, game 1 of 1');
    expect(ScanProgress.instance.label, 'Sky Kart');
    worker.finish(SpaceOutcome.done, freed: 200 * _mb);
    await tester.pumpAndSettle();
    expect(ScanProgress.instance.running, isFalse);
    // The message, and the line that stays on the page.
    expect(find.text('1 game trimmed'), findsNWidgets(2));
    await tester.tap(find.text('Details').first);
    await tester.pumpAndSettle();
    expect(find.text('200.0 MB freed.'), findsOneWidget);
  });

  testWidgets('a run leaves the app free, and its details wait to be seen', (
    tester,
  ) async {
    final worker = await pump(tester);
    await tester.tap(find.text('Convert').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convert 2 games'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(enabled(tester, 'Trim'), isFalse);
    worker.finish(SpaceOutcome.done, freed: 700 * _mb);
    await tester.pump();
    expect(ScanProgress.instance.title, 'Converting, game 2 of 2');
    ScanProgress.instance.requestCancel();
    expect(ScanProgress.instance.cancelLabel, 'Stopping…');

    worker.finish(SpaceOutcome.toolFailed, detail: 'first\ndisk full');
    await tester.pumpAndSettle();
    expect(find.text('1 game converted, 1 not changed'), findsNWidgets(2));
    await tester.tap(find.widgetWithText(SnackBarAction, 'Details'));
    await tester.pumpAndSettle();
    expect(find.text('1 game converted'), findsOneWidget);
    expect(find.text('River was not changed'), findsOneWidget);
    expect(find.textContaining('It said: disk full'), findsOneWidget);
    expect(find.text('Open Recycle Bin'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsNothing);
    expect(enabled(tester, 'Trim'), isTrue);
  });

  // A game of [mb] with an update, and one old update more when [old].
  SpaceItem set(String name, int mb, {bool old = false}) {
    final paths = [
      for (final n in [
        '$name.nsp',
        '$name [v131072].nsp',
        if (old) '$name [v65536].nsp',
      ])
        p.join('roms', n),
    ];
    return SpaceItem(
      paths,
      bytes: mb * _mb + (old ? 10 * _mb : 0),
      saving: old ? 10 * _mb : 0,
      oldBytes: old ? 10 * _mb : 0,
      parts: [
        (path: paths[0], content: (part: TitlePart.base, version: 0), keepUpdate: true),
        (path: paths[1], content: (part: TitlePart.update, version: 65536), keepUpdate: true),
      ],
    );
  }

  SpaceAdvice combining(List<SpaceItem> items) => SpaceAdvice(
      systemPath: 'switch', consoleId: -1, action: SpaceAction.combine, items: items);

  testWidgets('one file per game stands apart from the space to free', (tester) async {
    await pump(tester, advice: [combining([set('Moon Quest', 900, old: true)])]);
    expect(find.text('Nothing to free up in your library.'), findsOneWidget);
    expect(find.text('1 game is in 3 files'), findsOneWidget);
    expect(find.text('1 game also keeps old updates, 10.0 MB.'), findsOneWidget);
  });

  testWidgets('ticks as many games as the drive has room for', (tester) async {
    final worker = await pump(tester,
        advice: [combining([set('Big', 5000), set('Mid', 900), set('Small', 500)])],
        free: 1100 * _mb);
    await tester.tap(find.text('Combine'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'Combine 1 game'), isTrue);
    expect(find.text('Game, update, needs 4.9 GB free'), findsOneWidget);

    await tester.tap(find.text('Big'));
    await tester.pump();
    expect(find.text('Combine 1 game'), findsOneWidget, reason: 'it never fits');
    await tester.tap(find.text('Mid'));
    await tester.pump();
    expect(enabled(tester, 'Combine 2 games'), isFalse);
    await tester.tap(find.text('Small'));
    await tester.pump();
    await tester.tap(find.text('Combine 1 game'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(worker.items.single.path, p.join('roms', 'Mid.nsp'));
    worker.finish(SpaceOutcome.done);
    await tester.pumpAndSettle();
    expect(find.text('1 game combined'), findsNWidgets(2));
    await tester.tap(find.text('Details').first);
    await tester.pumpAndSettle();
    expect(find.text('Using Ryujinx?'), findsOneWidget);
  });

  testWidgets("a game's page lists its files, combines and splits them", (tester) async {
    useDesktopViewport(tester);
    final worker = _FakeWorker();
    final item = set('Moon Quest', 900, old: true);
    SwitchOverview overview(List<String> paths) => paths.length == 1
        ? (
            item: null,
            why: null,
            inside: [for (final s in item.parts) s.content],
            insideUpdate: 'Moon Quest [v131072].nsp',
            originalsSize: 900 * _mb,
            pieces: [(path: paths[0], part: TitlePart.base, version: 0, size: 900 * _mb)],
          )
        : (
            item: item,
            why: null,
            inside: null,
            insideUpdate: null,
            originalsSize: 0,
            pieces: [
              (path: item.files[0], part: TitlePart.base, version: 0, size: 800 * _mb),
              (path: item.files[2], part: TitlePart.update, version: 65536, size: 10 * _mb),
              (path: item.files[1], part: TitlePart.update, version: 131072, size: 100 * _mb),
            ],
          );
    final changes = <List<String>>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SwitchFilesSection(
          paths: item.files,
          onChanged: changes.add,
          worker: worker,
          look: (paths) async => overview(paths),
          findFreeSpace: (_) async => null,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('v1, old'), findsOneWidget);
    expect(find.text('v2, newest'), findsOneWidget);

    await tester.tap(find.text('Combine into one file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combine 1 game'));
    await tester.pumpAndSettle();
    expect(find.text('Combining, game 1 of 1. You can close this page.'), findsOneWidget);
    expect(enabled(tester, 'Combine into one file'), isFalse);
    worker.finish(SpaceOutcome.done);
    await tester.pumpAndSettle();
    expect(changes.single, [item.path]);
    expect(find.text('Game, update v2'), findsOneWidget);
    expect(find.text('Combine into one file'), findsNothing);

    await tester.tap(find.text('Split into separate files'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(worker.advice!.action, SpaceAction.split);
    worker.finish(SpaceOutcome.nameTaken);
    await tester.pumpAndSettle();
    expect(find.text('Nothing was changed.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await tester.tap(find.widgetWithText(UiButton, 'Details'));
    await tester.pumpAndSettle();
    expect(find.text('A file with the new name is in the folder already.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(changes, hasLength(1));
  });
}
