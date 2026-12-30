import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/widgets/playlist_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PlaylistStore().clear();
  });

  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('Played and Want to Play checkboxes are disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(PlaylistPicker(store: PlaylistStore(), memberKeys: const ['ra:1'])),
    );
    await tester.pumpAndSettle();

    final played = tester.widget<PlaylistCheckRow>(
      find.ancestor(
        of: find.text('Played'),
        matching: find.byType(PlaylistCheckRow),
      ),
    );
    expect(played.onChanged, isNull);

    final wantToPlay = tester.widget<PlaylistCheckRow>(
      find.ancestor(
        of: find.text('Want to Play'),
        matching: find.byType(PlaylistCheckRow),
      ),
    );
    expect(wantToPlay.onChanged, isNull);
  });

  testWidgets('Favorites checkbox stays enabled', (tester) async {
    await tester.pumpWidget(
      host(PlaylistPicker(store: PlaylistStore(), memberKeys: const ['ra:1'])),
    );
    await tester.pumpAndSettle();

    final favorites = tester.widget<PlaylistCheckRow>(
      find.ancestor(
        of: find.text('Favorites'),
        matching: find.byType(PlaylistCheckRow),
      ),
    );
    expect(favorites.onChanged, isNotNull);
  });

  testWidgets('bulk picker disables Played and Want to Play tiles', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) {
            return ElevatedButton(
              onPressed: () =>
                  PlaylistPicker.showBulk(context, PlaylistStore(), ['ra:1']),
              child: const Text('open'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    PlaylistCheckRow row(String label) => tester.widget<PlaylistCheckRow>(
      find.ancestor(
        of: find.text(label),
        matching: find.byType(PlaylistCheckRow),
      ),
    );
    expect(row('Played').onChanged, isNull);
    expect(row('Want to Play').onChanged, isNull);
    expect(row('Favorites').onChanged, isNotNull);
  });

  testWidgets(
    'a selection ticks a playlist only when all are in, and adds all',
    (tester) async {
      final store = PlaylistStore();
      await store.addMember(favoritesId, 'ra:1'); // one of the two already in
      await tester.pumpWidget(
        host(PlaylistPicker(store: store, memberKeys: const ['ra:1', 'ra:2'])),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add 2 ROMs to playlist'), findsOneWidget);
      PlaylistCheckRow fav() => tester.widget<PlaylistCheckRow>(
        find.ancestor(
          of: find.text('Favorites'),
          matching: find.byType(PlaylistCheckRow),
        ),
      );
      expect(fav().checked, isFalse);

      await tester.tap(find.text('Favorites'));
      await tester.pumpAndSettle();
      expect(store.isFavorite('ra:1') && store.isFavorite('ra:2'), isTrue);
      expect(fav().checked, isTrue);
    },
  );
}
