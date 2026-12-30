import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/ui/console_card.dart';

void main() {
  Future<UiTokens> tokensInside(WidgetTester tester, UiTokens palette) async {
    late UiTokens seen;
    await tester.pumpWidget(
      MaterialApp(
        theme: uiTheme(palette),
        home: Scaffold(
          body: ConsoleCard(
            child: Builder(
              builder: (context) {
                seen = context.ui;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    return seen;
  }

  testWidgets('a light palette keeps its own colours inside the card', (
    tester,
  ) async {
    expect(await tokensInside(tester, UiTokens.indigo), same(UiTokens.indigo));
  });

  testWidgets('a dark palette gets the light card palette', (tester) async {
    final inside = await tokensInside(tester, UiTokens.dark);
    expect(inside.brightness, Brightness.light);
  });
}
