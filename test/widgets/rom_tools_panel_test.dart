import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/disc_decompressor.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/space_finder.dart';
import 'package:rarm/services/space_worker.dart';
import 'package:rarm/widgets/rom_tools_panel.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:rarm/services/switch_grouping.dart';
import 'package:rarm/services/switch_sets.dart';
import 'package:rarm/widgets/switch_files_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

/// Hands out results as the test says, without touching a file.
class _FakeWorker extends SpaceWorker {
  var _now = Completer<SpaceResult?>();

  @override
  Future<SpaceResult?> work(SpaceTask task) =>
      (_now = Completer<SpaceResult?>()).future;

  void finish(SpaceOutcome outcome, {int freed = 0, String? detail}) =>
      _now.complete(SpaceResult(current!.item, outcome,
          freed: freed, detail: detail));

  /// As when a stop ends a game halfway.
  void finishStopped() => _now.complete(null);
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
    SpaceAction? open,
    String? chdman = 'chdman',
    String? dolphin = 'DolphinTool',
    int? free,
    Size size = const Size(1400, 900),
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final worker = _FakeWorker();
    final library = Library(baseDir: Directory.systemTemp);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, setState) => RomToolsPanel(
            library: library,
            advice: advice ?? _advice,
            nameFor: (path) => path.toUpperCase(),
            open: open,
            onOpen: (tool) => setState(() => open = tool),
            onKeysChanged: () {},
            worker: worker,
            findChdman: () async => chdman,
            findDolphinTool: () async => dolphin,
            findFreeSpace: (_) async => free,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return worker;
  }

  bool enabled(WidgetTester tester, String label) =>
      tester.widget<UiButton>(find.widgetWithText(UiButton, label)).onPressed !=
      null;

  testWidgets('opens the first tool with games, with all its games in one list', (
    tester,
  ) async {
    await pump(tester, advice: [
      ..._advice,
      SpaceAdvice(
          systemPath: 'ps2',
          consoleId: 21,
          action: SpaceAction.toChd,
          items: [_item('Big Parade.iso', 900 * _mb)]),
    ]);
    // Nothing to combine, so it is the next one.
    expect(find.text('Convert to CHD'), findsNWidgets(2));
    expect(find.text('Tin Parade'), findsOneWidget);
    expect(find.text('PS2, ISO'), findsOneWidget);
    expect(find.text('900.0 MB'), findsOneWidget, reason: 'what it saves');
    expect(find.text('Nothing selected'), findsOneWidget);
    expect(enabled(tester, 'Convert 0 games'), isFalse);

    await tester.tap(find.bySemanticsLabel('All games'));
    await tester.pump();
    expect(find.text('2 games selected, saves about 1.1 GB'), findsOneWidget);
    expect(enabled(tester, 'Convert 2 games'), isTrue);
    expect(tester.takeException(), isNull);
  }, skip: !DiscDecompressor.isSupportedPlatform);

  testWidgets('each format waits for its own tool', (tester) async {
    await pump(tester, chdman: null, open: SpaceAction.toChd);
    expect(find.text('CHD needs a tool called chdman'), findsOneWidget);
    expect(find.text('Go to MAME on GitHub ↗'), findsOneWidget);
    await tester.tap(find.text('Tin Parade'));
    await tester.pump();
    expect(enabled(tester, 'Convert 1 game'), isFalse);

    await tester.tap(find.text('Convert to RVZ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('River'));
    await tester.pump();
    expect(enabled(tester, 'Convert 1 game'), isTrue);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, dolphin: null, open: SpaceAction.toRvz);
    expect(find.text("RVZ needs Dolphin's converter"), findsOneWidget);
  });

  testWidgets('a tool without games says so', (tester) async {
    await pump(tester, advice: const []);
    expect(find.text('Nothing to do here right now.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only the ticked games are worked on', (tester) async {
    final worker = await pump(tester, open: SpaceAction.trim);
    expect(
        find.text('2 games are left out: the save is kept in that space.'),
        findsOneWidget);
    await tester.tap(find.text('Sky Kart'));
    await tester.pump();
    await tester.tap(find.text('Trim 1 game'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(Dialog), findsNothing);
    expect(worker.total, 1);
    expect(ScanProgress.instance.label, 'Trimming: Sky Kart');
    expect(find.text('Sky Kart'), findsNothing, reason: 'it is in the queue');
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
    final worker = await pump(tester, open: SpaceAction.toRvz);
    await tester.tap(find.bySemanticsLabel('All games'));
    await tester.pump();
    await tester.tap(find.text('Convert 2 games'));
    await tester.pumpAndSettle();
    worker.finish(SpaceOutcome.done, freed: 700 * _mb);
    await tester.pump();
    expect(ScanProgress.instance.title, 'Action 2 of 2');
    ScanProgress.instance.requestCancel();
    expect(ScanProgress.instance.cancelLabel, 'Stopping…');

    worker.finish(SpaceOutcome.toolFailed, detail: 'first\ndisk full');
    await tester.pumpAndSettle();
    expect(find.text('1 game converted, 1 not changed'), findsNWidgets(2));
    await tester.tap(find.widgetWithText(SnackBarAction, 'Details'));
    await tester.pumpAndSettle();
    expect(find.text('River was not changed'), findsOneWidget);
    expect(find.textContaining('It said: disk full'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsNothing);
  });

  testWidgets('jobs queue up, and the list takes them out', (tester) async {
    final worker = await pump(tester, open: SpaceAction.trim);
    Future<void> press(String label) async {
      await tester.tap(find.widgetWithText(UiButton, label).first);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.bySemanticsLabel('All games'));
    await tester.pump();
    await press('Trim 2 games');
    await tester.tap(find.text('Convert to RVZ'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('All games'));
    await tester.pump();
    await press('Convert 2 games');
    expect(find.text('2 games added to the queue'), findsOneWidget);
    expect(ScanProgress.instance.title, 'Action 1 of 4');
    expect(ScanProgress.instance.label, 'Trimming: Moon Quest');
    expect(ScanProgress.instance.cancelLabel, 'Stop all');
    expect(worker.total, 4);

    ScanProgress.instance.onOpen!();
    await tester.pumpAndSettle();
    expect(ScanProgress.instance.listOpen, isTrue);
    expect(find.text('Trim, 1 game waiting'), findsOneWidget);
    expect(find.text('Convert to RVZ, 2 games waiting'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove River from the queue'));
    await tester.pumpAndSettle();
    expect(find.text('Action 1 of 3'), findsOneWidget);

    await press('Stop this job');
    worker.finishStopped();
    await tester.pumpAndSettle();
    expect(worker.current!.action, SpaceAction.toRvz);
    expect(find.text('Stop this job'), findsNothing);
    worker.finish(SpaceOutcome.done, freed: 700 * _mb);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing, reason: 'nothing left to list');
    expect(ScanProgress.instance.listOpen, isFalse);
    expect(find.text('1 game converted'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone lists the tools, then the games of one', (tester) async {
    await pump(tester, size: kPhoneSizes.first);
    expect(find.text('Moon Quest'), findsNothing);
    expect(find.byType(UiButton), findsNothing);
    await tester.tap(find.text('Trim'));
    await tester.pumpAndSettle();
    expect(find.text('Repair 3DS files'), findsNothing);
    expect(find.byType(UiButton), findsNothing, reason: 'nothing is ticked');
    await tester.tap(find.text('Moon Quest'));
    await tester.pump();
    expect(enabled(tester, 'Trim 1 game'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a run of several actions tells how each went', (tester) async {
    final worker = await pump(tester, open: SpaceAction.trim);
    unawaited(worker.start(_advice[0], _advice[0].items));
    unawaited(worker.start(_advice[2], [_advice[2].items.first]));
    unawaited(worker.start(_advice[3], _advice[3].items));
    worker.finish(SpaceOutcome.done, freed: 300 * _mb);
    await tester.pump();
    worker.finish(SpaceOutcome.nothingToDo);
    await tester.pump();
    worker.finish(SpaceOutcome.done, freed: 700 * _mb);
    await tester.pump();
    worker.finish(SpaceOutcome.changed);
    await tester.pumpAndSettle();
    expect(find.text('2 actions done, 2 not changed'), findsOneWidget);
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('1 game trimmed'), findsOneWidget);
    expect(find.text('300.0 MB freed.'), findsOneWidget);
    expect(find.text('1 game converted'), findsOneWidget);
    expect(find.textContaining('700.0 MB smaller.'), findsOneWidget);
    expect(find.text('Sky Kart was not changed'), findsOneWidget);
    expect(find.text('There is data in that space, so it stays.'), findsOneWidget);
    expect(find.textContaining('since it was added'), findsOneWidget);
  });

  testWidgets('a library update still holds new jobs back', (tester) async {
    final worker = await pump(tester, open: SpaceAction.trim);
    ScanProgress.instance.publish(running: true);
    addTearDown(ScanProgress.instance.stop);
    await tester.tap(find.text('Moon Quest'));
    await tester.pump();
    await tester.tap(find.text('Trim 1 game'));
    await tester.pumpAndSettle();
    expect(worker.running, isFalse);
    expect(find.text('Wait until the library update is finished.'), findsOneWidget);
  });

  // A game of [mb] with an update.
  SpaceItem set(String name, int mb) {
    final paths = [
      for (final n in ['$name.nsp', '$name [v131072].nsp']) p.join('roms', n),
    ];
    return SpaceItem(
      paths,
      bytes: mb * _mb,
      saving: 0,
      parts: [
        (path: paths[0], content: (part: TitlePart.base, version: 0, id: null), keepUpdate: true),
        (path: paths[1], content: (part: TitlePart.update, version: 131072, id: null), keepUpdate: true),
      ],
    );
  }

  SpaceItem oldOf(String name) => SpaceItem.oldUpdates([
        (path: p.join('roms', '$name [v65536].nsp'), version: 65536, size: 10 * _mb, newer: 'v2'),
        (path: p.join('roms', '$name [v32768].nsp'), version: 32768, size: 5 * _mb, newer: 'v2'),
      ]);

  SpaceAdvice combining(List<SpaceItem> items) => SpaceAdvice(
      systemPath: 'switch', consoleId: -1, action: SpaceAction.combine, items: items);

  testWidgets('old updates are deleted one by one', (tester) async {
    final worker = await pump(tester, open: SpaceAction.oldUpdates, advice: [
      SpaceAdvice(
          systemPath: 'switch',
          consoleId: -1,
          action: SpaceAction.oldUpdates,
          items: [oldOf('Moon Quest')]),
    ]);
    expect(find.text('Moon Quest'), findsNWidgets(2));
    await tester.tap(find.text('Version v1, newer one is v2'));
    await tester.pump();
    expect(find.text('1 update selected, 10.0 MB'), findsOneWidget);
    await tester.tap(find.text('Delete 1 update'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(worker.current!.item.files, [p.join('roms', 'Moon Quest [v65536].nsp')]);
    worker.finish(SpaceOutcome.done, freed: 10 * _mb);
    await tester.pumpAndSettle();
    expect(find.text('1 update deleted'), findsNWidgets(2));
  });

  testWidgets('ticks as many games as the drive has room for', (tester) async {
    final worker = await pump(tester,
        open: SpaceAction.combine,
        advice: [combining([set('Big', 5000), set('Mid', 900), set('Small', 500)])],
        free: 1100 * _mb);
    expect(find.text('Game, update, needs 4.9 GB free'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('All games'));
    await tester.pump();
    expect(enabled(tester, 'Combine 1 game'), isTrue);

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
    expect(worker.current!.item.path, p.join('roms', 'Mid.nsp'));
    worker.finish(SpaceOutcome.done);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Details').first);
    await tester.pumpAndSettle();
    expect(find.text('Using Ryujinx?'), findsOneWidget);
  });

  testWidgets("a game's page follows its own game through the queue", (tester) async {
    useDesktopViewport(tester);
    final worker = _FakeWorker();
    final item = set('Moon Quest', 900);
    final changes = <List<String>>[];
    unawaited(worker.start(_advice[1], _advice[1].items));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SwitchFilesSection(
          paths: item.files,
          onChanged: changes.add,
          worker: worker,
          look: (paths) async => (
            item: item,
            why: null,
            old: null,
            inside: null,
            insideUpdate: null,
            originalsSize: 0,
            pieces: [
              (path: item.files[0], part: TitlePart.base, version: 0, size: 800 * _mb),
              (path: item.files[1], part: TitlePart.update, version: 131072, size: 100 * _mb),
            ],
          ),
          findFreeSpace: (_) async => null,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combine into one file'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(UiButton, 'Combine'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for its turn. You can close this page.'), findsOneWidget);
    expect(enabled(tester, 'Combine into one file'), isFalse);

    unawaited(worker.start(_advice[3], _advice[3].items));
    worker.finish(SpaceOutcome.done);
    await tester.pumpAndSettle();
    expect(find.text('Combining. You can close this page.'), findsOneWidget);
    expect(changes, isEmpty);
    worker.finish(SpaceOutcome.done);
    await tester.pumpAndSettle();
    expect(changes.single, [item.path], reason: 'the rest of the queue goes on');
    expect(worker.running, isTrue);
    expect(find.text('1 game combined'), findsOneWidget);
    worker.finish(SpaceOutcome.done);
    await tester.pumpAndSettle();
    expect(changes, hasLength(1));
  });

  testWidgets("a game's page lists its files, combines and splits them", (tester) async {
    useDesktopViewport(tester);
    final worker = _FakeWorker();
    final item = set('Moon Quest', 900), old = oldOf('Moon Quest');
    SwitchOverview overview(List<String> paths) => !paths.contains(item.files[1])
        ? (
            item: null,
            why: null,
            old: old,
            inside: [for (final s in item.parts) s.content],
            insideUpdate: 'Moon Quest [v131072].nsp',
            originalsSize: 900 * _mb,
            pieces: [
              (path: paths[0], part: TitlePart.base, version: 0, size: 900 * _mb),
              (path: old.path, part: TitlePart.update, version: 65536, size: 10 * _mb),
            ],
          )
        : (
            item: item,
            why: null,
            old: old,
            inside: null,
            insideUpdate: null,
            originalsSize: 0,
            pieces: [
              (path: item.files[0], part: TitlePart.base, version: 0, size: 800 * _mb),
              (path: old.path, part: TitlePart.update, version: 65536, size: 10 * _mb),
              (path: item.files[1], part: TitlePart.update, version: 131072, size: 100 * _mb),
            ],
          );
    final changes = <List<String>>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SwitchFilesSection(
          paths: [...item.files, old.path],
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
    await tester.tap(find.widgetWithText(UiButton, 'Combine'));
    await tester.pumpAndSettle();
    expect(find.text('Combining. You can close this page.'), findsOneWidget);
    expect(enabled(tester, 'Combine into one file'), isFalse);
    worker.finish(SpaceOutcome.done);
    await tester.pumpAndSettle();
    expect(changes.single, [item.path, old.path]);
    expect(find.text('Game, update v2'), findsOneWidget);
    expect(find.text('Combine into one file'), findsNothing);

    await tester.tap(find.text('Split into separate files'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use tidy file names'));
    await tester.pump();
    await tester.tap(find.widgetWithText(UiButton, 'Split'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(worker.current!.item.tidyNames, isTrue);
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
