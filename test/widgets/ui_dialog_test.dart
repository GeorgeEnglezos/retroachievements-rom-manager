import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/widgets/ui/ui_dialog.dart';

void main() {
  testWidgets('shows title, content and actions; the X calls onClose', (
    tester,
  ) async {
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UiDialog(
            title: 'Update library',
            onClose: () => closed++,
            actions: [
              TextButton(onPressed: () {}, child: const Text('Update')),
            ],
            child: const Text('Re-reads your folders.'),
          ),
        ),
      ),
    );
    expect(find.text('Update library'), findsOneWidget);
    expect(find.text('Re-reads your folders.'), findsOneWidget);
    expect(find.text('Update'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    expect(closed, 1);
  });

  testWidgets('without onClose the X pops the dialog route', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  const UiDialog(title: 'Clear data', child: SizedBox()),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Clear data'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Clear data'), findsNothing);
  });

  testWidgets('actions sit at the right edge', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UiDialog(
            title: 'Restore from backup?',
            onClose: () {},
            actions: const [Text('Cancel'), Text('Restore')],
            child: const SizedBox(),
          ),
        ),
      ),
    );
    // Lined up under the 18px cross, not left-aligned under the title.
    final close = tester.getRect(find.byIcon(Icons.close));
    final last = tester.getRect(find.text('Restore'));
    expect(close.center.dx + 18 / 2, moreOrLessEquals(last.right));
    expect(tester.getRect(find.text('Cancel')).right, lessThan(last.left));
  });
}
