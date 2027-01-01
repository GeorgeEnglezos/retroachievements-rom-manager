import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/rom_filter.dart';
import 'package:rarm/widgets/filter_panel.dart';

import '../support/fixtures.dart';

void main() {
  Widget host({
    RomFilter filter = const RomFilter(),
    bool showProgress = true,
    List<String> genres = const ['Action'],
    void Function(RomFilter)? onChanged,
  }) => MaterialApp(
    home: Scaffold(
      body: FilterPanel(
        filter: filter,
        availableGenres: genres,
        showProgress: showProgress,
        playlists: const [(id: 'fav', name: 'Favorites')],
        onChanged: onChanged ?? (_) {},
      ),
    ),
  );

  testWidgets('offers the five status choices, each adding to the filter', (
    tester,
  ) async {
    useDesktopViewport(tester);
    RomFilter? got;
    await tester.pumpWidget(
      host(
        filter: const RomFilter(statuses: {StatusChoice.matched}),
        onChanged: (f) => got = f,
      ),
    );
    for (final label in const [
      'Matched',
      'Not on RetroAchievements',
      'Not looked up',
      'Error',
      'Matched, no achievements yet',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('No achievements'), findsNothing);
    await tester.tap(find.text('Matched, no achievements yet'));
    expect(got?.statuses, {StatusChoice.matched, StatusChoice.matchedNoSet});
  });

  testWidgets('shows the count beside each option', (tester) async {
    useDesktopViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FilterPanel(
            filter: const RomFilter(),
            availableGenres: const ['Action'],
            showProgress: true,
            playlists: const [(id: 'fav', name: 'Favorites')],
            counts: (
              statuses: {StatusChoice.notOnRa: 17},
              progress: {ProgressState.started: 7},
              genres: {'Action': 3},
              tags: const {},
              playlists: {'fav': 6},
            ),
            onChanged: (_) {},
          ),
        ),
      ),
    );
    for (final n in ['17', '7', '3', '6']) {
      expect(find.text(n), findsOneWidget, reason: n);
    }
  });

  testWidgets('tapping a genre chip toggles that genre', (tester) async {
    useDesktopViewport(tester);
    RomFilter? got;
    await tester.pumpWidget(host(onChanged: (f) => got = f));
    await tester.tap(find.text('Action'));
    expect(got?.genres, {'Action'});
  });

  testWidgets('progress section hidden when showProgress is false', (
    tester,
  ) async {
    useDesktopViewport(tester);
    await tester.pumpWidget(host(showProgress: false));
    expect(find.text('Not started'), findsNothing);
  });

  testWidgets('selecting playlist "only" adds an include id', (tester) async {
    useDesktopViewport(tester);
    RomFilter? got;
    await tester.pumpWidget(host(onChanged: (f) => got = f));
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Only').last);
    await tester.pumpAndSettle();
    expect(got?.includePlaylistIds, {'fav'});
  });

  testWidgets('phone rows are thumb sized and a playlist is one tap away', (
    tester,
  ) async {
    usePhoneViewport(tester, textScale: 1);
    RomFilter? got;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FilterPanel(
              filter: const RomFilter(),
              availableGenres: const ['Action'],
              showProgress: true,
              playlists: const [(id: 'fav', name: 'Favorites')],
              onChanged: (f) => got = f,
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(FilterCheckRow).first).height, 44);
    await tester.ensureVisible(find.text('Only'));
    await tester.tap(find.text('Only'));
    expect(got?.includePlaylistIds, {'fav'});
  });

  group('side panel', () {
    Widget side(RomFilter filter, ValueChanged<RomFilter> onChanged) =>
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                const Spacer(),
                FilterSidePanel(
                  filter: filter,
                  availableGenres: const ['Action', 'Puzzle'],
                  availableTags: const ['USA'],
                  showProgress: true,
                  playlists: const [(id: 'fav', name: 'Favorites')],
                  counts: noFilterCounts,
                  onChanged: onChanged,
                ),
              ],
            ),
          ),
        );

    testWidgets('Clear all drops the panel filters but keeps the search', (
      tester,
    ) async {
      RomFilter? got;
      await tester.pumpWidget(
        side(
          const RomFilter(
            text: 'block',
            statuses: {StatusChoice.error},
            genres: {'Action'},
            includePlaylistIds: {'fav'},
          ),
          (f) => got = f,
        ),
      );
      expect(find.text('All filters must match'), findsOneWidget);
      await tester.tap(find.text('Clear all'));
      expect(got?.text, 'block');
      expect(got?.activeCount, 0);
    });

    testWidgets('the rail marks a section with active filters by its count', (
      tester,
    ) async {
      await tester.pumpWidget(
        side(const RomFilter(genres: {'Action', 'Puzzle'}), (_) {}),
      );
      expect(
        find.descendant(of: find.byType(CountBadge), matching: find.text('2')),
        findsOneWidget,
      );
    });
  });
}
