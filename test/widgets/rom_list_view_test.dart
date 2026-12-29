import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_group.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/rom_row.dart';
import 'package:rarm/services/member_key.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/widgets/bulk_action_bar.dart';
import 'package:rarm/widgets/folder_toolbar.dart';
import 'package:rarm/widgets/rom_grid_item.dart';
import 'package:rarm/widgets/rom_row_tile.dart';
import 'package:rarm/widgets/row_display.dart';
import 'package:rarm/widgets/rom_list_view.dart';
import 'package:rarm/widgets/ui/ui_checkbox.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

RomRow _row(String path) => RomRow(title: path, filePath: path);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('bulk favorites only adds, keeping rows already in', (
    tester,
  ) async {
    useDesktopViewport(tester);
    final store = PlaylistStore()..clear();
    // 'a' is a favorite already: a toggle would have taken it out.
    await store.addMember(
      favoritesId,
      memberKeyFor(gameId: null, filePath: 'a'),
    );
    var playlistChanged = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomListView(
            rows: [_row('a'), _row('b')],
            display: RowDisplay.roms,
            store: store,
            enableSelection: true,
            initialSelected: const {'a', 'b'},
            bulkFavorites: true,
            onPlaylistChanged: () => playlistChanged++,
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Add to favorites'));
    await tester.pumpAndSettle();

    expect(store.isFavorite(memberKeyFor(gameId: null, filePath: 'a')), isTrue);
    expect(store.isFavorite(memberKeyFor(gameId: null, filePath: 'b')), isTrue);
    expect(playlistChanged, 1);
    expect(
      find.text('Added 1 to Favorites'),
      findsOneWidget,
    ); // only 'b' was new
  });

  testWidgets('unsupported bulk actions hide their buttons', (tester) async {
    useDesktopViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomListView(
            rows: [_row('a')],
            display: RowDisplay.roms,
            store: PlaylistStore(),
            enableSelection: true,
            initialSelected: const {'a'},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Add to favorites'), findsNothing);
    expect(find.text('Add to playlist'), findsNothing);
    expect(find.text('Exclude from scans'), findsNothing);
    expect(find.text('Move to Recycle Bin'), findsOneWidget);
  });

  testWidgets("leadings render one icon per row, in the tile's art slot", (
    tester,
  ) async {
    useDesktopViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomListView(
            rows: [_row('a'), _row('b')],
            display: RowDisplay.storage,
            store: PlaylistStore(),
            // Second entry null: that row must fall back to its own art rather
            // than range-error.
            leadings: const [Icon(Icons.videogame_asset), null],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.videogame_asset), findsOneWidget);
  });

  testWidgets(
    'delete runs each selected row through onDeleteRow and reports only the gone ones',
    (tester) async {
      useDesktopViewport(tester);

      final rows = [_row('a'), _row('b'), _row('c')];
      final deleted = <String>[];
      List<RomRow>? removed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RomListView(
              rows: rows,
              display: RowDisplay.roms,
              store: PlaylistStore(),
              enableSelection: true,
              initialSelected: const {'a', 'b', 'c'},
              onDeleteRow: (r) async {
                deleted.add(r.filePath!);
                return r.filePath != 'b'; // 'b' fails
              },
              onRowsRemoved: (r) => removed = r,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Move to Recycle Bin')); // bulk bar
      await tester.pumpAndSettle();
      // The confirmation names the count and lists every file.
      expect(find.text('Move 3 files to the Recycle Bin?'), findsOneWidget);
      expect(find.text('b'), findsNWidgets(2)); // row + file list
      await tester.tap(find.text('Move to Recycle Bin').last); // confirm dialog
      await tester.pumpAndSettle();

      expect(deleted, ['a', 'b', 'c']);
      expect(removed!.map((r) => r.filePath), ['a', 'c']);
    },
  );

  testWidgets('a group header collapses and re-expands only its own rows', (
    tester,
  ) async {
    useDesktopViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomListView(
            groups: [
              RomGroup(label: 'SNES', rows: [_row('a')], summary: '1 result'),
              RomGroup(label: 'NES', rows: [_row('b')]),
            ],
            display: RowDisplay.roms,
            store: PlaylistStore(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('a'), findsOneWidget);
    // A summary of its own stands in for the games and size line.
    expect(find.text('1 result'), findsOneWidget);
    expect(find.textContaining('1 game,'), findsOneWidget);

    await tester.tap(find.text('SNES'));
    await tester.pumpAndSettle();
    expect(find.text('a'), findsNothing);
    expect(find.text('b'), findsOneWidget);

    await tester.tap(find.text('SNES'));
    await tester.pumpAndSettle();
    expect(find.text('a'), findsOneWidget);
  });

  group('gridColumns', () {
    test('caps tile width at the target, adding a column as width grows', () {
      // 4*150 + 3*10 gaps = 630 fits 4 columns exactly at the target width...
      expect(gridColumns(630, 150, 10), 4);
      // ...a hair under still gives 4 (tiles a touch narrower than target)...
      expect(gridColumns(629, 150, 10), 4);
      // ...and a hair over adds a fifth (tiles shrink below the target),
      // matching maxCrossAxisExtent's cap-the-width behaviour.
      expect(gridColumns(631, 150, 10), 5);
    });

    test('the derived tile width never exceeds the target', () {
      const width = 800.0, target = 150.0, spacing = 10.0;
      final cols = gridColumns(width, target, spacing);
      final tileW = (width - spacing * (cols - 1)) / cols;
      expect(tileW, lessThanOrEqualTo(target));
    });

    test('never drops below one column, even below one tile wide', () {
      expect(gridColumns(80, 150, 10), 1);
      expect(gridColumns(0, 150, 10), 1);
    });

    test('the default phone tile size gives three covers, its ends 4 and 2', () {
      int cols(double size, [double width = 360]) =>
          gridColumns(width - 32, phoneTileTarget(size), 12);
      expect(cols(FolderToolbar.gridSizeDefault), 3);
      expect(cols(FolderToolbar.gridSizeDefault, 430), 3);
      expect(cols(FolderToolbar.gridSizeMin), 4);
      expect(cols(FolderToolbar.gridSizeMax), 2);
    });

    test('guards against a non-positive target', () {
      expect(gridColumns(800, 0, 10), 1);
    });
  });

  for (final desktop in const [true, false]) {
    testWidgets('the selection bar sits ${desktop ? 'at the foot' : 'on top'} '
        'of a ${desktop ? 'desktop' : 'narrow'} list', (tester) async {
      if (desktop) useDesktopViewport(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RomListView(
              rows: [_row('a'), _row('b')],
              display: RowDisplay.roms,
              store: PlaylistStore(),
              enableSelection: true,
              initialSelected: const {'a'},
            ),
          ),
        ),
      );
      await tester.pump();
      final bar = tester.getRect(find.byType(BulkActionBar));
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      if (desktop) {
        expect(bar.bottom, screen.height - 14);
      } else {
        expect(bar.top, 0);
      }
      // The X clears the selection either way.
      await tester.tap(find.byTooltip('Clear selection'));
      await tester.pumpAndSettle();
      expect(find.byType(BulkActionBar), findsNothing);
    });
  }

  testWidgets('the floating bar stops short of the corner button', (
    tester,
  ) async {
    useDesktopViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomListView(
            rows: [_row('a')],
            display: RowDisplay.roms,
            store: PlaylistStore(),
            enableSelection: true,
            clearFab: true,
            initialSelected: const {'a'},
          ),
          floatingActionButton: FloatingActionButton(onPressed: () {}),
        ),
      ),
    );
    await tester.pump();

    final bar = tester.getRect(find.byType(BulkActionBar));
    final fab = tester.getRect(find.byType(FloatingActionButton));
    expect(bar.right, lessThanOrEqualTo(fab.left));
  });

  testWidgets('the last row can scroll clear of the corner button', (
    tester,
  ) async {
    useDesktopViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomListView(
            rows: [for (var i = 0; i < 40; i++) _row('row$i')],
            display: RowDisplay.roms,
            store: PlaylistStore(),
            clearFab: true,
          ),
          floatingActionButton: FloatingActionButton(onPressed: () {}),
        ),
      ),
    );
    await tester.pump();
    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, -10000),
    );
    await tester.pumpAndSettle();

    final fab = tester.getRect(find.byType(FloatingActionButton));
    expect(
      tester.getRect(find.text('row39')).bottom,
      lessThanOrEqualTo(fab.top),
    );
  });

  // Lighting the row on hover must not rebuild what is inside it: a click that
  // lands as the pointer arrives would lose the check box's tap to the row.
  testWidgets('a check box click as the mouse arrives ticks the row', (
    tester,
  ) async {
    useDesktopViewport(tester);
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomListView(
            rows: [_row('a'), _row('b')],
            display: RowDisplay.roms,
            store: PlaylistStore(),
            enableSelection: true,
          ),
        ),
      ),
    );
    await tester.pump();

    final box = tester.getCenter(find.byType(UiCheckbox).first);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    // No frame between arriving and pressing, so the hover lights mid-click.
    await mouse.moveTo(box);
    await mouse.down(box);
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();

    expect(find.byType(BulkActionBar), findsOneWidget);
  });

  // A mouse click never moves focus, and Esc is a shortcut on the list, so a
  // selection made with the mouse has to pull focus in for Esc to work.
  testWidgets('Esc clears a selection made with the mouse', (tester) async {
    useDesktopViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomListView(
            rows: [_row('a'), _row('b')],
            display: RowDisplay.roms,
            store: PlaylistStore(),
            enableSelection: true,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(UiCheckbox).first);
    await tester.pumpAndSettle();
    expect(find.byType(BulkActionBar), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(BulkActionBar), findsNothing);
  });

  group('phone', () {
    RomRow game(int i) => RomRow.fromRom(
      RomResult(
        filePath: 'psx/$i.chd',
        fileName:
            'Neon Drift and the Endless Cavern $i (Europe) (En,Fr,De) [Hack].chd',
      )
        ..status = RomStatus.supported
        ..gameTitle = 'Neon Drift and the Endless Cavern Under the Hill $i'
        ..gameId = i
        ..achievementCount = 144
        ..earnedAchievements = 101
        ..numPlayersCasual = 99999
        ..duplicateGroupId = 1,
    );

    Future<void> pushList(WidgetTester tester, {bool grid = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: RomListView(
                      rows: [for (var i = 0; i < 4; i++) game(i)],
                      display: RowDisplay.roms,
                      store: PlaylistStore(),
                      enableSelection: true,
                      bulkFavorites: true,
                      bulkPlaylist: true,
                      onRowsExcluded: (_) {},
                      gridView: grid,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisExtent: 220,
                          ),
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    for (final size in kPhoneSizes) {
      testWidgets('a long press selects, Back clears it and then leaves, at '
          '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        usePhoneViewport(tester, size: size);
        await pushList(tester);
        expect(find.byType(UiCheckbox), findsNothing);

        await tester.longPress(find.byType(RomRowTile).first);
        await tester.pumpAndSettle();
        expect(find.byType(UiCheckbox), findsWidgets);
        expect(find.text('1 selected'), findsOneWidget);
        // While selecting, a plain tap adds.
        await tester.tap(find.byType(RomRowTile).at(1));
        await tester.pumpAndSettle();
        expect(find.text('2 selected'), findsOneWidget);
        for (final label in ['Favorites', 'Playlist', 'Exclude', 'Delete']) {
          expect(find.text(label).hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(BulkActionBar), findsNothing);
        expect(find.byType(UiCheckbox), findsNothing);
        expect(find.byType(RomListView), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(RomListView), findsNothing);
      });
    }

    testWidgets("a selected cover's own menu is in the bar", (tester) async {
      usePhoneViewport(tester, textScale: 1);
      await pushList(tester, grid: true);
      await tester.longPress(find.byType(RomGridItem).first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(BulkActionBar),
          matching: find.byTooltip('Game actions'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Search Google'), findsOneWidget);
      await tester.tapAt(const Offset(2, 700));
      await tester.pumpAndSettle();

      // Two games have no single menu.
      await tester.tap(find.byType(RomGridItem).at(1));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Game actions'), findsNothing);
    });
  });

  testWidgets('a desktop long press still opens the menu', (tester) async {
    useDesktopViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomListView(
            rows: [
              RomRow.fromRom(
                RomResult(filePath: 'psx/a.chd', fileName: 'a.chd')
                  ..status = RomStatus.supported,
              ),
            ],
            display: RowDisplay.roms,
            store: PlaylistStore(),
            enableSelection: true,
          ),
        ),
      ),
    );
    expect(find.byType(UiCheckbox), findsOneWidget);
    await tester.longPress(find.byType(RomRowTile));
    await tester.pumpAndSettle();
    expect(find.byType(BulkActionBar), findsNothing);
    expect(find.text('Search Google'), findsOneWidget);
  });
}
