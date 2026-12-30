import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';

void main() {
  testWidgets('dark palette reaches the scheme and context.ui tokens', (
    tester,
  ) async {
    late UiTokens tokens;
    late Brightness brightness;
    await tester.pumpWidget(
      MaterialApp(
        theme: uiTheme(UiTokens.dark),
        home: Builder(
          builder: (context) {
            tokens = context.ui;
            brightness = Theme.of(context).colorScheme.brightness;
            return const SizedBox();
          },
        ),
      ),
    );

    expect(brightness, Brightness.dark);
    expect(tokens.background, UiTokens.dark.background);
  });

  testWidgets('context.ui falls back to the default palette', (tester) async {
    late UiTokens tokens;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          tokens = context.ui;
          return const SizedBox();
        },
      ),
    );
    expect(tokens, UiTokens.standard);
  });
}
