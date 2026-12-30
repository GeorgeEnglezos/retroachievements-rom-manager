import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/widgets/hide_while_typing.dart';

void main() {
  testWidgets('the button leaves while the keyboard is up and comes back', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    // Nested like the shell: the outer Scaffold takes the keyboard's space.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Scaffold(
            floatingActionButton: HideWhileTyping(child: Text('sync')),
          ),
        ),
      ),
    );
    expect(find.text('sync'), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(find.text('sync'), findsNothing);

    tester.view.resetViewInsets();
    await tester.pump();
    expect(find.text('sync'), findsOneWidget);
  });
}
