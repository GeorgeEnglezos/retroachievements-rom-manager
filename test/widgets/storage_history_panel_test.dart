import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/history_undo.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/space_finder.dart';
import 'package:rarm/services/space_worker.dart';
import 'package:rarm/services/storage_history.dart';
import 'package:rarm/widgets/storage_history_panel.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeWorker extends SpaceWorker {
  List<SpaceItem> asked = const [];

  @override
  Future<void> start(SpaceAdvice advice, List<SpaceItem> chosen) async =>
      asked = chosen;
}

final _now = DateTime(2026, 5, 20, 18);

HistoryEntry _entry(HistoryKind kind, String name,
        {String run = 'r', int daysAgo = 0, int before = 0, int after = 0, String? md5}) =>
    HistoryEntry(
      id: '$run-$name',
      run: run,
      at: DateTime(2026, 5, 20 - daysAgo, 9, 5),
      kind: kind,
      systemPath: p.join('roms', 'psx'),
      path: p.join('roms', 'psx', name),
      from: {p.join('roms', 'psx', name): before},
      before: before,
      after: after,
      md5: md5,
    );

void main() {
  late _FakeWorker worker;

  Future<void> pump(
    WidgetTester tester, {
    List<HistoryEntry> recorded = const [],
    List<HistoryEntry> found = const [],
    Map<String, UndoWay> ways = const {},
    String? chdman = 'chdman',
    double width = 800,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = Size(width, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    worker = _FakeWorker();
    final dir = Directory.systemTemp.createTempSync('history_panel');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'data', 'history.jsonl'));
    file.createSync(recursive: true);
    final lib = Library(baseDir: dir);
    await tester.runAsync(() async {
      // Written as they are: add() would date them now.
      for (final e in recorded) {
        file.writeAsStringSync('\n${_json(e)}', mode: FileMode.append);
      }
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StorageHistoryPanel(
            library: lib,
            nameFor: (_) => 'PlayStation',
            consoleIds: {p.join('roms', 'psx'): 12},
            worker: worker,
            look: (all) async => {
              for (final e in all) e: ?ways[p.basename(e.path)],
            },
            trimmed: (_) async => found,
            findChdman: () async => chdman,
            findDolphinTool: () async => null,
            now: () => _now,
          ),
        ),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
  }

  testWidgets('a row per change; filters and bars narrow the list', (
    tester,
  ) async {
    await pump(tester, width: 1400, recorded: [
      _entry(HistoryKind.added, 'River.iso', run: 'a', daysAgo: 3, after: 2048),
      _entry(HistoryKind.deleted, 'Sky Kart.iso',
          run: 'b', daysAgo: 1, before: 1024, md5: 'abc123'),
      _entry(HistoryKind.gone, 'Lost.iso', run: 'd', daysAgo: 1, before: 1024),
      _entry(HistoryKind.trimmed, 'Moon Quest.cci',
          run: 'c', before: 3072, after: 1024),
    ]);
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('Moon Quest'), lessThan(y('Lost')));
    expect(y('Sky Kart'), lessThan(y('River')));
    expect(find.text('3.0 KB to 1.0 KB'), findsOneWidget);
    expect(find.text('1 added'), findsOneWidget);
    expect(find.text('2 deleted'), findsOneWidget);
    expect(find.text('1 edited'), findsOneWidget);
    expect(find.text('Not by RARM'), findsOneWidget);

    await tester.tap(find.text('Deleted').first);
    await tester.pumpAndSettle();
    expect(find.text('River'), findsNothing);
    expect(find.text('abc123'), findsOneWidget);
    expect(find.text('Not known'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Yesterday: 0 added, 2 deleted, 0 edited'));
    await tester.pumpAndSettle();
    expect(find.text('River'), findsNothing);
    expect(find.text('Only Yesterday'), findsOneWidget);
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(find.text('River'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('undoing a CHD says whose limit it is, and waits for a yes', (
    tester,
  ) async {
    await pump(tester,
        recorded: [_entry(HistoryKind.toChd, 'Moon Quest.chd', before: 4096)],
        ways: {'Moon Quest.chd': UndoWay.convertBack});
    await tester.tap(find.text('Undo').first);
    await tester.pumpAndSettle();
    expect(
        find.text('This may not be an exact copy of your original file. That is '
            'a limit of chdman, the tool that makes the file, not of RARM.'),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(worker.asked, isEmpty);

    await tester.tap(find.text('Undo').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(UiButton, 'Undo').last);
    await tester.pumpAndSettle();
    expect(worker.asked.single.way, UndoWay.convertBack);

    // Another job is running: this one goes behind it.
    worker.asked = const [];
    worker.running = true;
    await tester.tap(find.text('Undo').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(UiButton, 'Undo').last);
    await tester.pumpAndSettle();
    expect(worker.asked, hasLength(1));
  });

  testWidgets('without chdman it says so', (tester) async {
    await pump(tester,
        recorded: [_entry(HistoryKind.toChd, 'Moon Quest.chd')],
        ways: {'Moon Quest.chd': UndoWay.convertBack},
        chdman: null);
    expect(find.byTooltip('Converting back needs chdman.'), findsOneWidget);
    expect(find.text('Choose chdman file'), findsOneWidget);
    expect(
        tester
            .widget<UiButton>(find.widgetWithText(UiButton, 'Undo'))
            .onPressed,
        isNull);
  });

  testWidgets('a phone fits; changes RARM only found have no date', (
    tester,
  ) async {
    await pump(tester, width: 360, recorded: [
      _entry(HistoryKind.deleted, 'Sky Kart.iso', before: 1024, md5: 'abc123'),
    ], found: [
      HistoryEntry(
          kind: HistoryKind.trimmed,
          systemPath: p.join('roms', '3ds'),
          path: p.join('roms', '3ds', 'Moon Quest.cci'),
          before: 3,
          after: 1),
    ], ways: {
      'Moon Quest.cci': UndoWay.spaceBack,
    });
    expect(find.textContaining('Trimmed, No date', findRichText: true),
        findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(UiButton, 'Undo').last);
    await tester.pumpAndSettle();
    expect(worker.asked, hasLength(1));
    await tester.tap(find.text('Deleted 1'));
    await tester.pumpAndSettle();
    expect(find.text('abc123'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

String _json(HistoryEntry e) => jsonEncode(e.toJson());
