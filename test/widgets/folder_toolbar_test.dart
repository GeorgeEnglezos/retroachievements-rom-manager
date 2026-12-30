import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/folder_sort.dart';
import 'package:rarm/services/rom_filter.dart';
import 'package:rarm/services/filter_panel_pref.dart';
import 'package:rarm/widgets/filter_panel.dart';
import 'package:rarm/widgets/folder_toolbar.dart';
import 'package:rarm/widgets/ui/ui_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

void main() {
  Widget host({
    RomFilter filter = const RomFilter(),
    FolderSort sort = FolderSort.alphabetical,
    bool anyDuplicates = true,
    bool showViewToggle = true,
    bool gridView = false,
    bool showHot = false,
    int shown = 96,
    void Function(RomFilter)? onFilterChanged,
    void Function(FolderSort)? onSortChanged,
    void Function(bool)? onDuplicatesToggle,
    void Function(bool)? onHotToggle,
    void Function(double)? onGridSizeChanged,
    double? width,
  }) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: FolderToolbar(
            filter: filter,
            sort: sort,
            sortAscending: true,
            gridView: gridView,
            showViewToggle: showViewToggle,
            availableGenres: const ['Action'],
            showProgress: true,
            anyDuplicates: anyDuplicates,
            gridSize: FolderToolbar.gridSizeDefault,
            onGridSizeChanged: onGridSizeChanged,
            playlists: const [(id: 'fav', name: 'Favorites')],
            showHot: showHot,
            shown: shown,
            total: 96,
            onFilterChanged: onFilterChanged ?? (_) {},
            onSortChanged: onSortChanged ?? (_) {},
            onDirectionToggle: () {},
            onViewToggle: () {},
            onDuplicatesToggle: onDuplicatesToggle ?? (_) {},
            onHotToggle: onHotToggle ?? (_) {},
          ),
        ),
      ),
    ),
  );

  testWidgets('typing in search fires onFilterChanged with text', (
    tester,
  ) async {
    RomFilter? got;
    await tester.pumpWidget(host(onFilterChanged: (f) => got = f));
    await tester.enterText(find.byType(TextField), 'delta');
    expect(got?.text, 'delta');
  });

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('Sort and filter'));
    await tester.pumpAndSettle();
  }

  group('sort and filter sheet', () {
    testWidgets('Duplicates fires onDuplicatesToggle(true)', (tester) async {
      usePhoneViewport(tester);
      bool? got;
      await tester.pumpWidget(host(onDuplicatesToggle: (v) => got = v));
      expect(find.text('Duplicates'), findsNothing);
      await openSheet(tester);
      await tester.tap(find.text('Duplicates'));
      expect(got, isTrue);
    });

    testWidgets('no Duplicates row without duplicates', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(host(anyDuplicates: false));
      await openSheet(tester);
      expect(find.text('Duplicates'), findsNothing);
    });

    testWidgets('sort is locked while duplicates show', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(
        host(
          filter: const RomFilter(onlyDuplicates: true),
          onSortChanged: (_) => fail('sort should be disabled'),
        ),
      );
      await openSheet(tester);
      await tester.tap(find.text('Name'));
      await tester.pumpAndSettle();
      expect(find.text('Least played'), findsNothing); // menu did not open
    });

    testWidgets('sorting by name reads A to Z, by count Low first', (
      tester,
    ) async {
      usePhoneViewport(tester);
      FolderSort? got;
      await tester.pumpWidget(host(onSortChanged: (s) => got = s));
      await openSheet(tester);
      expect(find.text('A to Z'), findsOneWidget);
      await tester.tap(find.text('Name'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Least played'));
      expect(got, FolderSort.leastPlayed);

      // The open sheet follows the page's new sort.
      await tester.pumpWidget(host(sort: FolderSort.leastPlayed));
      await tester.pumpAndSettle();
      expect(find.text('A to Z'), findsNothing);
      expect(find.text('Low first'), findsOneWidget);
    });

    testWidgets('tile size shows for covers only and reports drags', (
      tester,
    ) async {
      usePhoneViewport(tester);
      double? got;
      await tester.pumpWidget(host(onGridSizeChanged: (v) => got = v));
      await openSheet(tester);
      expect(find.byType(Slider), findsNothing);

      await tester.pumpWidget(
        host(gridView: true, onGridSizeChanged: (v) => got = v),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tile size'), findsOneWidget);
      await tester.drag(find.byType(Slider), const Offset(-40, 0));
      expect(got, lessThan(FolderToolbar.gridSizeDefault));
    });

    for (final size in kPhoneSizes) {
      testWidgets('a filter updates the count, Clear all undoes it and Done '
          'closes, at ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        usePhoneViewport(tester, size: size);
        var filter = const RomFilter(text: 'neon');
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => host(
              filter: filter,
              showHot: true,
              gridView: true,
              onGridSizeChanged: (_) {},
              shown: filter.activeCount == 0 ? 96 : 92,
              onFilterChanged: (f) => setState(() => filter = f),
            ),
          ),
        );
        await openSheet(tester);
        expect(find.text('96 of 96 games shown'), findsOneWidget);
        if (size.height > size.width) {
          expect(tester.getRect(find.byType(UiSheet)).top, 52);
        }

        await tester.ensureVisible(find.text('Matched'));
        await tester.tap(find.text('Matched'));
        await tester.pumpAndSettle();
        expect(find.text('92 of 96 games shown'), findsOneWidget);

        await tester.tap(find.text('Clear all'));
        await tester.pumpAndSettle();
        expect(filter.activeCount, 0);
        expect(filter.text, 'neon');

        await tester.tap(find.text('Matched'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(find.byType(UiSheet), findsNothing);
        // The button carries the count and a chip names the filter.
        expect(
          find.descendant(
            of: find.byType(FilterSheetButton),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Matched'));
        await tester.pumpAndSettle();
        expect(filter.activeCount, 0);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('least-played sort adds no extra controls (pure score sort)', (
    tester,
  ) async {
    await tester.pumpWidget(host(sort: FolderSort.leastPlayed));
    // Only the search field; the scoring mode is fixed, not user-pickable.
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('active status chip removal clears that status', (tester) async {
    RomFilter? got;
    await tester.pumpWidget(
      host(
        filter: const RomFilter(statuses: {StatusChoice.matched}),
        onFilterChanged: (f) => got = f,
      ),
    );
    await tester.tap(find.byIcon(Icons.close).first);
    expect(got?.statuses.contains(StatusChoice.matched), isFalse);
  });

  testWidgets('a pinned play layout hides the list/grid toggle', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    expect(find.byIcon(Icons.grid_view), findsOneWidget);

    await tester.pumpWidget(host(showViewToggle: false));
    expect(find.byIcon(Icons.grid_view), findsNothing);
    // The rest of the toolbar is untouched.
    expect(find.text('Sort and filter'), findsOneWidget);
  });

  group('desktop row', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      filterPanelHiddenListenable.value = false;
    });
    tearDown(() => filterPanelHiddenListenable.value = false);

    testWidgets('one row with the order, layout and panel toggle as drawn', (
      tester,
    ) async {
      useDesktopViewport(tester);
      await tester.pumpWidget(host(gridView: true));
      expect(find.text('High first'), findsOneWidget);
      expect(find.text('Low first'), findsOneWidget);
      expect(find.text('List'), findsOneWidget);
      expect(find.text('Grid'), findsOneWidget);
      expect(find.text('Ctrl+Alt+B'), findsNothing);
      expect(
        find.byTooltip('Hide filter side bar (Ctrl+Alt+B)'),
        findsOneWidget,
      );
      expect(tester.getSize(find.byType(FilterPanelToggle)), const Size(36, 36));
      // The filters live in the side bar here, not behind a toolbar button.
      expect(find.text('Filters'), findsNothing);
    });

    // The narrowest desktop window: 900 less the 230px side menu.
    testWidgets('fits a 900px window with many active filters', (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        host(
          width: 670,
          gridView: true,
          onGridSizeChanged: (_) {},
          filter: const RomFilter(
            statuses: {StatusChoice.matched, StatusChoice.error},
            genres: {'Action', 'Shooter'},
            tags: {'USA', 'Japan', 'Hack'},
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Ctrl+Alt+B hides the panel and Ctrl+B leaves it alone', (
      tester,
    ) async {
      useDesktopViewport(tester);
      await tester.pumpWidget(host());

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(filterPanelHiddenListenable.value, isFalse);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(filterPanelHiddenListenable.value, isTrue);
    });

    testWidgets('the hidden panel toggle carries the active filter count', (
      tester,
    ) async {
      useDesktopViewport(tester);
      filterPanelHiddenListenable.value = true;
      await tester.pumpWidget(
        host(
          filter: const RomFilter(
            statuses: {StatusChoice.matched},
            genres: {'Action'},
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(FilterPanelToggle),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the panel toggle ends in line with the cards below', (
      tester,
    ) async {
      useDesktopViewport(tester);
      await tester.pumpWidget(host());
      expect(
        tester.getRect(find.byType(FilterPanelToggle)).right,
        tester.getRect(find.byType(FolderToolbar)).right - 20,
      );
    });
  });
}
