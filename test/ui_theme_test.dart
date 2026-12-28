import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/ui/ui_button.dart';

void main() {
  // Desktop builds default to compact density, which takes 8px off every
  // themed button; the theme must hold them at the shared control height.
  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    testWidgets('themed buttons match UiButton on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      final theme = uiTheme(UiTokens.standard);
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const UiButton(label: 'Go'),
                FilledButton(onPressed: () {}, child: const Text('Go')),
                OutlinedButton(onPressed: () {}, child: const Text('Go')),
                TextButton(onPressed: () {}, child: const Text('Go')),
              ],
            ),
          ),
        ),
      );
      final want = tester.getSize(find.byType(UiButton)).height;
      for (final type in [FilledButton, OutlinedButton, TextButton]) {
        expect(tester.getSize(find.byType(type)).height, want, reason: '$type');
      }
    });
  }
}
