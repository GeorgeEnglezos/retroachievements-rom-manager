import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/widgets/ui/ui_dropdown.dart';

void main() {
  testWidgets('shows current label and fires onChanged on selection',
      (tester) async {
    int? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UiDropdown<int>(
          value: 0,
          items: const [
            (value: 0, label: 'Name'),
            (value: 1, label: 'Points'),
          ],
          onChanged: (v) => picked = v,
        ),
      ),
    ));
    expect(find.text('Name'), findsOneWidget);
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Points').last);
    await tester.pumpAndSettle();
    expect(picked, 1);
  });

  testWidgets('null can be picked and a disabled value cannot', (tester) async {
    final picked = <int?>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UiDropdown<int?>(
          value: 1,
          disabled: const {2},
          items: const [
            (value: null, label: 'Automatic'),
            (value: 1, label: 'One'),
            (value: 2, label: 'Two'),
          ],
          onChanged: picked.add,
        ),
      ),
    ));
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Two'));
    await tester.pumpAndSettle();
    expect(picked, isEmpty);
    await tester.tap(find.text('Automatic'));
    await tester.pumpAndSettle();
    expect(picked, [null]);
  });
}
