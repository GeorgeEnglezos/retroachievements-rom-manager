import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/rom_filter.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/widgets/playlist_toolbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

void main() {
  Widget host({
    RomFilter filter = const RomFilter(),
    bool grouped = false,
    void Function(RomFilter)? onFilterChanged,
    VoidCallback? onGroupedToggle,
  }) => MaterialApp(
    home: Scaffold(
      body: PlaylistToolbar(
        filter: filter,
        availableGenres: const ['Action'],
        showProgress: true,
        playlists: const [(id: 'fav', name: 'Favorites')],
        grouped: grouped,
        shown: 3,
        total: 9,
        onFilterChanged: onFilterChanged ?? (_) {},
        onGroupedToggle: onGroupedToggle ?? () {},
      ),
    ),
  );

  testWidgets('typing fires onFilterChanged with text', (tester) async {
    RomFilter? got;
    await tester.pumpWidget(host(onFilterChanged: (f) => got = f));
    await tester.enterText(find.byType(TextField), 'delta');
    expect(got?.text, 'delta');
  });

  testWidgets('group toggle fires onGroupedToggle', (tester) async {
    var toggled = false;
    await tester.pumpWidget(host(onGroupedToggle: () => toggled = true));
    await tester.tap(find.text('By system'));
    expect(toggled, isTrue);
  });

  for (final size in kPhoneSizes) {
    testWidgets('Filters opens the sheet at ${size.width.toInt()}px', (
      tester,
    ) async {
      usePhoneViewport(tester, size: size);
      RomFilter? got;
      await tester.pumpWidget(
        host(
          filter: const RomFilter(tags: {'USA', 'Hack'}),
          onFilterChanged: (f) => got = f,
        ),
      );
      expect(find.text('Action'), findsNothing);
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      expect(find.text('3 of 9 games shown'), findsOneWidget);
      expect(find.text('Sort and view'), findsNothing); // no sort in a playlist
      await tester.ensureVisible(find.text('Action'));
      await tester.tap(find.text('Action'));
      expect(got?.genres, {'Action'});
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'the desktop row fits a 670px list with the trash note and chips',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 670,
                child: PlaylistToolbar(
                  filter: const RomFilter(
                    statuses: {StatusChoice.matched, StatusChoice.error},
                    genres: {'Action'},
                    tags: {'USA', 'Hack'},
                  ),
                  availableGenres: const ['Action'],
                  showProgress: true,
                  playlists: const [],
                  grouped: false,
                  shown: 3,
                  total: 9,
                  note: PlaylistStrings.trashNote,
                  onFilterChanged: (_) {},
                  onGroupedToggle: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text(PlaylistStrings.trashNote), findsOneWidget);
      expect(
        find.byTooltip('Hide filter side bar (Ctrl+Alt+B)'),
        findsOneWidget,
      );
    },
  );
}
