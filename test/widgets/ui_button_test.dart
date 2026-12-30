import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/ui/ui_button.dart';

void main() {
  const ui = UiTokens.standard;
  Widget host(Widget child) => MaterialApp(
    theme: uiTheme(ui),
    home: Scaffold(body: Center(child: child)),
  );

  BoxDecoration fill(WidgetTester tester) =>
      tester
              .widget<AnimatedContainer>(find.byType(AnimatedContainer))
              .decoration!
          as BoxDecoration;

  testWidgets('each variant paints its own fill and ink', (tester) async {
    for (final (variant, bg, fg) in [
      (UiButtonVariant.primary, ui.primary, ui.onPrimary),
      (UiButtonVariant.secondary, ui.surface, ui.text),
      (UiButtonVariant.danger, ui.danger, ui.onDanger),
    ]) {
      await tester.pumpWidget(
        host(UiButton(label: 'Go', variant: variant, onPressed: () {})),
      );
      expect(fill(tester).color, bg, reason: '$variant');
      expect(
        tester.widget<Text>(find.text('Go')).style!.color,
        fg,
        reason: '$variant',
      );
    }
  });

  testWidgets('every variant is one control height', (tester) async {
    final heights = <double>{};
    for (final variant in UiButtonVariant.values) {
      await tester.pumpWidget(
        host(
          UiButton(
            label: 'Go',
            icon: Icons.add,
            variant: variant,
            onPressed: () {},
          ),
        ),
      );
      heights.add(tester.getSize(find.byType(UiButton)).height);
    }
    expect(heights, hasLength(1));
  });

  testWidgets('a disabled button drops the primary fill', (tester) async {
    await tester.pumpWidget(host(const UiButton(label: 'Go')));
    expect(fill(tester).color, isNot(ui.primary));
  });
}
