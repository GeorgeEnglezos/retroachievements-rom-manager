import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/widgets/ui/ui_section_title.dart';

void main() {
  Widget host(Widget child, {double width = 600}) => MaterialApp(
    home: Scaffold(body: SizedBox(width: width, child: child)),
  );

  testWidgets('the title starts at the left edge and the rule fills the rest', (
    tester,
  ) async {
    await tester.pumpWidget(host(const UiSectionTitle('Recent unlocks')));
    expect(find.byType(Text), findsOneWidget);
    expect(tester.getTopLeft(find.text('Recent unlocks')).dx, 0);
    final rule = find.byKey(UiSectionTitle.ruleKey);
    expect(tester.getTopRight(rule).dx, 600);
  });

  testWidgets('a long title gives way and leaves the rule a sliver', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(UiSectionTitle('A very long title ' * 10), width: 200),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(UiSectionTitle.ruleKey)).width, greaterThan(0));
  });
}
