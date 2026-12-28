import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/app_theme.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/theme_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => appThemeListenable.value = AppTheme.dreamcast);

  Future<void> pump(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: const Scaffold(
          body: SingleChildScrollView(child: ThemePicker())),
    ));
  }

  // The registry is the list: a theme added to AppTheme shows up here with no
  // second list to keep in step.
  testWidgets('offers exactly one swatch per AppTheme', (tester) async {
    await pump(tester, 1100);
    for (final t in AppTheme.values) {
      expect(find.text(t.label), findsOneWidget, reason: t.name);
    }
    expect(find.byType(ThemeSwatch), findsNWidgets(AppTheme.values.length));
  });

  testWidgets('tapping a swatch applies that theme', (tester) async {
    await pump(tester, 1100);
    await tester.tap(find.text(AppTheme.slate.label));
    await tester.pump();
    expect(appThemeListenable.value, AppTheme.slate);
    expect(
        tester.widget<ThemeSwatch>(find.byKey(ValueKey(AppTheme.slate))).selected,
        isTrue);
  });

  // Five across on the wide Settings card, fewer in the narrower wizard, and
  // still two on a phone rather than one long column.
  testWidgets('columns follow the width', (tester) async {
    double cardWidth() =>
        tester.getSize(find.byKey(ValueKey(AppTheme.indigo))).width;
    await pump(tester, 1112);
    final wide = cardWidth();
    await pump(tester, 664);
    final mid = cardWidth();
    await pump(tester, 340);
    final phone = cardWidth();
    expect(1112 / wide, greaterThanOrEqualTo(4.5));
    expect(664 / mid, inInclusiveRange(2.5, 3.5));
    expect(340 / phone, inInclusiveRange(1.5, 2.5));
  });
}
