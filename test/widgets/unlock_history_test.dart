import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/services/ra_service.dart' show RecentUnlock;
import 'package:rarm/widgets/unlock_history.dart';

RecentUnlock _u(String title, String description) => RecentUnlock(
      title: title,
      description: description,
      gameTitle: 'The Remarkably Long Voyage Of Alpha And Beta',
      badgeName: '1',
      points: 5,
      hardcore: true,
      date: DateTime(2026, 1, 6, 23, 1),
    );

void main() {
  const long = 'A Very Long Achievement Name That Needs More Than One Line';
  final unlocks = [
    _u('Short', 'First description.'),
    _u(long, 'Second description, ${'and more ' * 12}'),
    _u('Bare', ''),
  ];

  // The row's touch area, by the title in it.
  Finder row(String title) => find
      .ancestor(of: find.text(title), matching: find.byType(GestureDetector))
      .first;

  for (final desktop in [true, false]) {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize =
          desktop ? const Size(1200, 800) : const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final list = UnlockHistory(preview: unlocks, fillHeight: desktop);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: desktop
              ? SizedBox(width: 288, height: 600, child: list)
              : SingleChildScrollView(child: list),
        ),
      ));
      await tester.pump();
    }

    group(desktop ? 'desktop' : 'phone', () {
      testWidgets('rows start equally tall, without descriptions',
          (tester) async {
        await pump(tester);
        expect({
          for (final u in unlocks) tester.getSize(row(u.title)).height,
        }, hasLength(1));
        expect(find.textContaining('description'), findsNothing);
      });

      testWidgets('a click opens one row and closes the other', (tester) async {
        await pump(tester);
        final closed = tester.getSize(row(long)).height;

        await tester.tap(row('Short'));
        await tester.pump();
        expect(find.text('First description.'), findsOneWidget);

        await tester.tap(row(long));
        await tester.pump();
        expect(find.text('First description.'), findsNothing);
        expect(find.textContaining('Second description'), findsOneWidget);
        expect(tester.getSize(row(long)).height, greaterThan(closed));
        expect(tester.takeException(), isNull);

        await tester.tap(row(long));
        await tester.pump();
        expect(find.textContaining('description'), findsNothing);
        expect(tester.getSize(row(long)).height, closed);
      });

      testWidgets('Enter opens the focused row', (tester) async {
        await pump(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(find.text('First description.'), findsOneWidget);
      });
    });
  }

  testWidgets('the badges take the room they are given', (tester) async {
    final many = [for (var i = 0; i < 60; i++) _u('Badge $i', '')];
    Future<int> shown(Size box) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox.fromSize(
              size: box,
              child: UnlockHistory(
                  preview: many,
                  badges: true,
                  showTitle: false,
                  fillHeight: true),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$box');
      return find.byType(Tooltip).evaluate().length;
    }

    // Two lines next to a list of four games.
    expect(await shown(const Size(590, 250)), 8);
    final low = await shown(const Size(600, 160));
    final tall = await shown(const Size(600, 420));
    expect(low, inInclusiveRange(1, many.length - 1));
    expect(tall, greaterThan(low * 2));

    // Every badge is inside the card, also where it is narrow or low: fewer
    // across and smaller ones before any is cut off.
    for (final box in const [
      Size(150, 300),
      Size(227, 110),
      Size(380, 110),
      Size(110, 102),
    ]) {
      expect(await shown(box), greaterThan(0));
      final card = tester.getRect(find.byType(UnlockHistory));
      for (final badge in find.byType(Tooltip).evaluate()) {
        final at = tester.getRect(find.byWidget(badge.widget));
        expect(card.expandToInclude(at), card, reason: '$at in $box');
      }
    }
  });
}
