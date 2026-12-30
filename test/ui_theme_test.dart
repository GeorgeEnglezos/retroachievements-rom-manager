import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/phone_header.dart';
import 'package:rarm/widgets/ui/ui_button.dart';

void main() {
  // Desktop builds default to compact density, which takes 8px off every
  // themed button; the theme must hold them at the shared control height.
  // Checked at a desktop and at a phone width, whose control heights differ.
  for (final (platform, width) in [
    (TargetPlatform.windows, 1440.0),
    (TargetPlatform.windows, 700.0),
    (TargetPlatform.android, 1440.0),
    (TargetPlatform.android, 360.0),
  ]) {
    testWidgets('themed buttons match UiButton on $platform at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = platform;
      final theme = uiTheme(UiTokens.standard);
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (_, child) => PhoneFormTheme(child: child!),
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
