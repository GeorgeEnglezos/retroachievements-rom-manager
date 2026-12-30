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
}
