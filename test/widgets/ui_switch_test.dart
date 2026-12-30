import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/widgets/ui/ui_switch.dart';

void main() {
  Future<List<bool>> pump(WidgetTester tester, bool value,
      {bool enabled = true}) async {
    final calls = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: UiSwitch(value: value, onChanged: enabled ? calls.add : null),
        ),
      ),
    ));
    return calls;
  }

  testWidgets('a tap asks for the opposite value', (tester) async {
    final calls = await pump(tester, true);
    await tester.tap(find.byType(UiSwitch));
    expect(calls, [false]);
  });

  testWidgets('a disabled switch ignores taps', (tester) async {
    final calls = await pump(tester, false, enabled: false);
    await tester.tap(find.byType(UiSwitch));
    expect(calls, isEmpty);
  });
}
