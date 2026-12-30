import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/emulator_store.dart';
import 'package:rarm/widgets/play_with_dialog.dart';

void main() {
  final a = Emulator(
    id: 'a',
    name: 'Emu One',
    exePath: 'C:/emu/one.exe',
    kindId: 'one',
  );
  final b = Emulator(
    id: 'b',
    name: 'Emu Two',
    exePath: 'C:/emu/two.exe',
    kindId: 'two',
  );

  // Opens the dialog; the returned list receives its result once it closes.
  Future<List<Emulator?>> open(WidgetTester tester) async {
    final result = <Emulator?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result.add(await showPlayWithDialog(context, [a, b], 'Pocket')),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('lists each emulator with its path and returns the tapped one', (
    tester,
  ) async {
    final result = await open(tester);
    expect(find.text('C:/emu/one.exe'), findsOneWidget);
    await tester.tap(find.text('Emu Two'));
    await tester.pumpAndSettle();
    expect(result, [b]);
  });

  testWidgets('Cancel returns nothing', (tester) async {
    final result = await open(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, [null]);
  });
}
