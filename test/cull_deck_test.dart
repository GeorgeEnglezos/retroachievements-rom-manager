import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/services/cull_deck_builder.dart';
import 'package:rarm/services/cull_store.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/screens/cull_deck.dart';
import 'package:rarm/widgets/cull_card.dart';
import 'package:rarm/widgets/phone_header.dart';
import 'package:rarm/widgets/side_menu_frame.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixtures.dart';

CullCardData _card(String name) {
  final rom = RomResult(filePath: 'snes/$name.sfc', fileName: '$name.sfc');
  return CullCardData(
      rom: rom, discs: [rom], memberKey: 'path:snes/$name.sfc');
}

CullCard _findCard(WidgetTester tester, CullCardData card) =>
    tester.widget<CullCard>(find.byWidgetPredicate(
        (w) => w is CullCard && w.card.memberKey == card.memberKey));

// The face-up card is the one inside the Dismissible; the peeking card behind
// it renders a second CullCard, so every top-card assertion scopes to this.
CullCardData _top(WidgetTester tester) => tester
    .widget<CullCard>(find.descendant(
        of: find.byType(Dismissible), matching: find.byType(CullCard)))
    .card;

Finder _topIcon(IconData icon) =>
    find.descendant(of: find.byType(Dismissible), matching: find.byIcon(icon));

// The header's; the finished screen has a second one.
final _startOver = find.descendant(
    of: find.byType(PhoneHeader),
    matching: find.widgetWithText(UiButton, 'Start over'));

bool _undoEnabled(WidgetTester tester) =>
    tester
        .widget<CullVerdictButton>(find.widgetWithText(CullVerdictButton, 'Undo'))
        .onPressed !=
    null;

// Keyed by console so pumping a second console's deck builds a fresh State
// instead of reusing the first one's.
Widget _deck(List<CullCardData> cards,
        {Set<String> decided = const {}, String console = 'SNES'}) =>
    MaterialApp(
      home: CullDeck(
        key: ValueKey(console),
        consoleName: console,
        allCards: cards,
        decided: decided,
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CullStore().clear();
    PlaylistStore().clear();
    // The search button opens a browser; swallow the platform call so the tap
    // exercises the deck, not url_launcher.
    messenger.setMockMethodCallHandler(launcher, (call) async => true);
  });

  tearDown(() => messenger.setMockMethodCallHandler(launcher, null));

  group('verdicts', () {
    testWidgets('TRASH decides the top card, advances, and fills Trash',
        (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();

      await tester.tap(find.widgetWithText(CullVerdictButton, 'Trash'));
      await tester.pumpAndSettle();

      expect(_top(tester).memberKey, beta.memberKey);
      expect(find.text('1/2'), findsOneWidget);
      expect(await CullStore().decided(), {alpha.memberKey});
      expect(await PlaylistStore().playlistsContaining(alpha.memberKey),
          {trashId});
    });

    testWidgets('KEEP decides the top card and advances without a playlist',
        (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();

      await tester.tap(find.widgetWithText(CullVerdictButton, 'Keep'));
      await tester.pumpAndSettle();

      expect(_top(tester).memberKey, beta.memberKey);
      expect(await CullStore().decided(), {alpha.memberKey});
      expect(await PlaylistStore().playlistsContaining(alpha.memberKey),
          isEmpty);
    });

    testWidgets('the favorite button decides, advances, and adds to Favorites',
        (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.favorite_border));
      await tester.pumpAndSettle();

      expect(_top(tester).memberKey, beta.memberKey);
      expect(await CullStore().decided(), {alpha.memberKey});
      expect(await PlaylistStore().playlistsContaining(alpha.memberKey),
          {favoritesId});
    });

    testWidgets('the favorite button reflects the top card membership',
        (tester) async {
      final alpha = _card('alpha');
      await PlaylistStore().addMember(favoritesId, alpha.memberKey);
      await tester.pumpWidget(_deck([alpha, _card('beta')]));
      await tester.pump();

      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(find.byIcon(Icons.favorite_border), findsNothing);
    });

    testWidgets('the search button leaves the card in place', (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();

      await tester.tap(_topIcon(Icons.search));
      await tester.pumpAndSettle();

      expect(_top(tester).memberKey, alpha.memberKey);
      expect(await CullStore().decided(), isEmpty);
    });

    testWidgets('arrow left trashes and arrow right keeps', (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      final gamma = _card('gamma');
      await tester.pumpWidget(_deck([alpha, beta, gamma]));
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(_top(tester).memberKey, beta.memberKey);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(_top(tester).memberKey, gamma.memberKey);

      expect(await PlaylistStore().playlistsContaining(alpha.memberKey),
          {trashId});
      expect(await PlaylistStore().playlistsContaining(beta.memberKey),
          isEmpty);
    });
  });

  group('undo', () {
    testWidgets('is disabled with nothing to undo', (tester) async {
      await tester.pumpWidget(_deck([_card('alpha')]));
      await tester.pump();

      expect(_undoEnabled(tester), false);
    });

    testWidgets('enables on the very first decision, not one card later',
        (tester) async {
      await tester.pumpWidget(_deck([_card('alpha'), _card('beta')]));
      await tester.pump();

      await tester.tap(find.widgetWithText(CullVerdictButton, 'Keep'));
      await tester.pump();

      expect(_undoEnabled(tester), true);
    });

    testWidgets('restores the last card and its playlist membership',
        (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();

      await tester.tap(find.widgetWithText(CullVerdictButton, 'Trash'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CullVerdictButton, 'Undo'));
      await tester.pumpAndSettle();

      expect(_top(tester).memberKey, alpha.memberKey);
      expect(find.text('0/2'), findsOneWidget);
      expect(await CullStore().decided(), isEmpty);
      expect(await PlaylistStore().playlistsContaining(alpha.memberKey),
          isEmpty);
      expect(_undoEnabled(tester), false);
    });

    testWidgets('leaves a Trash membership that predates the run',
        (tester) async {
      final alpha = _card('alpha');
      // Trashed by hand before the deck ever opened.
      await PlaylistStore().addMember(trashId, alpha.memberKey);
      await tester.pumpWidget(_deck([alpha, _card('beta')]));
      await tester.pump();

      await tester.tap(find.widgetWithText(CullVerdictButton, 'Trash'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CullVerdictButton, 'Undo'));
      await tester.pumpAndSettle();

      expect(await CullStore().decided(), isEmpty);
      expect(await PlaylistStore().playlistsContaining(alpha.memberKey),
          {trashId});
    });

    testWidgets("cannot reach a verdict made in another deck's run",
        (tester) async {
      final alpha = _card('alpha');
      await tester.pumpWidget(_deck([alpha, _card('beta')]));
      await tester.pump();
      await tester.tap(find.widgetWithText(CullVerdictButton, 'Trash'));
      await tester.pumpAndSettle();

      // A second console's deck: its own history is empty, so undo must stay
      // dead rather than popping the first deck's verdict.
      await tester.pumpWidget(_deck([_card('gamma')], console: 'NES'));
      await tester.pumpAndSettle();

      expect(_undoEnabled(tester), false);
      expect(await CullStore().decided(), {alpha.memberKey});
      expect(await PlaylistStore().playlistsContaining(alpha.memberKey),
          {trashId});
    });
  });

  group('start over', () {
    testWidgets('confirmed, it restores the full deck', (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();
      await tester.tap(find.widgetWithText(CullVerdictButton, 'Keep'));
      await tester.pumpAndSettle();

      await tester.tap(_startOver);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(UiButton, 'Start over').last);
      await tester.pumpAndSettle();

      expect(_top(tester).memberKey, alpha.memberKey);
      expect(find.text('0/2'), findsOneWidget);
      expect(await CullStore().decided(), isEmpty);
      expect(_undoEnabled(tester), false);
    });

    testWidgets('cancelled, it changes nothing', (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();
      await tester.tap(find.widgetWithText(CullVerdictButton, 'Keep'));
      await tester.pumpAndSettle();

      await tester.tap(_startOver);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(UiButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(_top(tester).memberKey, beta.memberKey);
      expect(await CullStore().decided(), {alpha.memberKey});
    });
  });

  group('deleted roms', () {
    testWidgets(
        'a ROM deleted from the dialog drops out of the deck without recording a verdict',
        (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();

      expect(find.text('alpha.sfc'), findsOneWidget);

      _findCard(tester, alpha).onDeleted!();
      await tester.pump();

      expect(find.text('alpha.sfc'), findsNothing);
      expect(_top(tester).memberKey, beta.memberKey);
      expect(await CullStore().decided(), isEmpty);
    });

    testWidgets('a repeat delete for the same card leaves the next one alone',
        (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();

      // The detail dialog fires onDeleted once per disc and stays open for the
      // rest, so the same callback can arrive twice for one card.
      final drop = _findCard(tester, alpha).onDeleted!;
      drop();
      await tester.pump();
      drop();
      await tester.pump();

      expect(_top(tester).memberKey, beta.memberKey);
    });

    testWidgets('a deleted ROM leaves the total and is not resurrected',
        (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();

      _findCard(tester, alpha).onDeleted!();
      await tester.pump();

      // It never counted as decided, so the total drops instead.
      expect(find.text('0/1'), findsOneWidget);

      await tester.tap(_startOver);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(UiButton, 'Start over').last);
      await tester.pumpAndSettle();

      expect(find.text('alpha.sfc'), findsNothing);
      expect(find.text('0/1'), findsOneWidget);
    });

    testWidgets('the peeking background card has no onDeleted wired',
        (tester) async {
      final alpha = _card('alpha');
      final beta = _card('beta');
      await tester.pumpWidget(_deck([alpha, beta]));
      await tester.pump();

      expect(_findCard(tester, beta).onDeleted, isNull);
    });
  });

  group('finished console', () {
    testWidgets('offers the next console as the main action', (tester) async {
      final alpha = _card('alpha');
      var jumped = false;
      await tester.pumpWidget(MaterialApp(
        home: CullDeck(
          consoleName: 'SNES',
          allCards: [alpha],
          decided: {alpha.memberKey},
          nextConsoleName: 'NES',
          onNextConsole: () => jumped = true,
        ),
      ));
      await tester.pump();

      expect(find.text('All SNES games decided.'), findsOneWidget);
      await tester.tap(find.widgetWithText(UiButton, 'Next: NES'));
      expect(jumped, isTrue);
    });

    testWidgets('says every console is done when there is no next one',
        (tester) async {
      final alpha = _card('alpha');
      await tester.pumpWidget(_deck([alpha], decided: {alpha.memberKey}));
      await tester.pump();

      expect(find.text('Every console is done.'), findsOneWidget);
      expect(find.textContaining('Next:'), findsNothing);
      // In the header and under the message.
      expect(find.widgetWithText(UiButton, 'Start over'), findsNWidgets(2));
    });
  });

  // Portrait: one row under the card. On its side: two by two beside it, so
  // the height goes to the card.
  for (final (size, rows) in const [(Size(360, 740), 1), (Size(740, 360), 2)]) {
    testWidgets('a ${size.width} x ${size.height} phone gets four equal '
        'buttons in $rows row(s), no key hints', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final card = _card('alpha');
      card.rom
        ..achievementCount = 60
        ..earnedAchievements = 21;
      await tester.pumpWidget(_deck([card, _card('beta')]));
      await tester.pump();

      expect(tester.takeException(), isNull);
      final sizes = [
        for (final e in find.byType(CullVerdictButton).evaluate())
          (e.size!, tester.getTopLeft(find.byWidget(e.widget)).dy),
      ];
      expect(sizes, hasLength(4));
      expect({for (final s in sizes) s.$1}, hasLength(1));
      expect({for (final s in sizes) s.$2}, hasLength(rows));
      expect(
          tester
              .widgetList<CullVerdictButton>(find.byType(CullVerdictButton))
              .every((b) => b.keyHint == null),
          isTrue);
    });
  }

  testWidgets('cards already decided when the deck opens never show up',
      (tester) async {
    final alpha = _card('alpha');
    final beta = _card('beta');
    await tester.pumpWidget(_deck([alpha, beta], decided: {alpha.memberKey}));
    await tester.pump();

    expect(_top(tester).memberKey, beta.memberKey);
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('the first trash explains Trash once; later ones stay quiet',
      (tester) async {
    final hint = find.textContaining('Trash playlist');
    await tester.pumpWidget(_deck([_card('alpha'), _card('beta'), _card('gamma')]));
    await tester.pump();

    await tester.tap(find.widgetWithText(CullVerdictButton, 'Trash'));
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);

    // The banner times out on its own.
    await tester.pump(const Duration(seconds: 6));
    expect(hint, findsNothing);
    await tester.tap(find.widgetWithText(CullVerdictButton, 'Trash'));
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
  });

  group('desktop', () {
    testWidgets('header carries the crumb, the progress and Start over',
        (tester) async {
      useDesktopViewport(tester);
      final alpha = _card('alpha');
      await tester.pumpWidget(
          _deck([alpha, _card('beta')], decided: {alpha.memberKey}));
      await tester.pump();

      expect(find.byType(SideMenuFrame), findsOneWidget);
      expect(find.text('Cull /'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('decided'), findsOneWidget);
      expect(find.widgetWithText(UiButton, 'Start over'), findsOneWidget);
    });

    testWidgets('the swipe verdicts name their keys and the swipe hints show',
        (tester) async {
      useDesktopViewport(tester);
      await tester.pumpWidget(_deck([_card('alpha'), _card('beta')]));
      await tester.pump();

      // On hover only; the buttons themselves carry just their name.
      expect(find.byTooltip('Trash (Left arrow)'), findsOneWidget);
      expect(find.byTooltip('Keep (Right arrow)'), findsOneWidget);
      expect(find.text('Left arrow'), findsNothing);
      expect(find.text('Swipe left\nto trash'), findsOneWidget);
      expect(find.text('Swipe right\nto keep'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // Overflow stripes don't show in profile builds, so the test is the guard.
    for (final width in [900.0, 1440.0, 2576.0]) {
      testWidgets('a tall $width wide window caps the card and keeps the '
          'hints beside it, without overflow', (tester) async {
        tester.view.physicalSize = Size(width, 1455);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_deck([_card('alpha'), _card('beta')]));
        await tester.pump();

        expect(tester.takeException(), isNull);
        final card = tester.getRect(find.byType(Dismissible));
        expect(card.height, lessThanOrEqualTo(560));
        // The hints hug the card instead of the window edges.
        final hint = tester.getRect(find.text('Swipe left\nto trash'));
        expect(card.left - hint.center.dx, lessThan(80));
      });
    }

    testWidgets('header Start over opens the confirm', (tester) async {
      useDesktopViewport(tester);
      await tester.pumpWidget(_deck([_card('alpha')]));
      await tester.pump();

      await tester.tap(find.widgetWithText(UiButton, 'Start over').last);
      await tester.pumpAndSettle();
      expect(find.text('Start over?'), findsOneWidget);
    });
  });
}
