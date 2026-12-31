import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/services/shortcut_art.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/shortcut_art_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    shortcutArtListenable.value = ShortcutArt.values;
  });

  Future<void> open(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: const Scaffold(
        body: SingleChildScrollView(child: ShortcutArtList()),
      ),
    ));
  }

  Future<void> dragUp(WidgetTester tester, Offset from,
      [PointerDeviceKind kind = PointerDeviceKind.touch]) async {
    final drag = await tester.startGesture(from, kind: kind);
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(0, -12));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await tester.pumpAndSettle();
  }

  testWidgets('a row drags up from anywhere on it', (tester) async {
    await open(tester, 1400);
    await dragUp(tester, tester.getCenter(find.text('Cover')),
        PointerDeviceKind.mouse);
    expect(shortcutArtListenable.value.first, ShortcutArt.cover);
  });

  testWidgets('on a phone only the handle drags', (tester) async {
    await open(tester, 400);
    await dragUp(tester, tester.getCenter(find.text('Cover')));
    expect(shortcutArtListenable.value, ShortcutArt.values);
    await dragUp(tester, tester.getCenter(find.byIcon(Icons.drag_handle).at(2)));
    expect(shortcutArtListenable.value.first, ShortcutArt.cover);
  });

  testWidgets('Alt and the arrows move the focused row', (tester) async {
    await open(tester, 1400);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(shortcutArtListenable.value[1], ShortcutArt.retroAchievements);
    expect(find.text(SettingsStrings.shortcutIconsHelp), findsOneWidget);
  });
}
