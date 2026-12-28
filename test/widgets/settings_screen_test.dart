import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/screens/settings_screen.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/system_settings_section.dart';
import 'package:rarm/widgets/ui/ui_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget host(Widget child) =>
      MaterialApp(theme: uiTheme(UiTokens.standard), home: child);

  Future<void> pumpWide(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(const SettingsScreen()));
    await tester.pump();
  }

  // The Data buttons say what they do but not what it costs, so each one
  // carries its description on the same row. Written as a sweep so an action
  // that loses its line turns this red.
  testWidgets('every Data action has its description beside it', (
    tester,
  ) async {
    await pumpWide(tester);

    const pairs = {
      SettingsStrings.backupButton: SettingsStrings.backupTooltip,
      SettingsStrings.restoreButton: SettingsStrings.restoreTooltip,
      SettingsStrings.deleteDataButton: SettingsStrings.deleteDataTooltip,
      SettingsStrings.setupWizardButton: SettingsStrings.setupHelp,
    };
    for (final MapEntry(key: label, value: description) in pairs.entries) {
      final row = find
          .ancestor(of: find.text(description), matching: find.byType(Row))
          .first;
      expect(
        find.descendant(of: row, matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }
    expect(find.textContaining('Import scraped'), findsNothing);
    expect(find.text('Remove missing systems'), findsNothing);
  });

  // The listing options only mean something in Kiosk: always on show, but
  // the switches only move once Kiosk is chosen.
  testWidgets('kiosk listings are inert until Kiosk mode', (tester) async {
    addTearDown(() => appModeListenable.save(AppMode.cleaning));
    await pumpWide(tester);

    UiSwitch countSwitch() => tester.widget<UiSwitch>(find.descendant(
          of: find
              .ancestor(
                  of: find.text(SettingsStrings.achievementCountSwitch),
                  matching: find.byType(Wrap))
              .first,
          matching: find.byType(UiSwitch),
        ));

    expect(
        find.textContaining(SettingsStrings.kioskListingsTitle,
            findRichText: true),
        findsOneWidget);
    expect(countSwitch().onChanged, isNull);

    await tester.tap(find.text('Kiosk'));
    await tester.pump();
    expect(countSwitch().onChanged, isNotNull);
  });

  testWidgets('the header switch flips between General and Systems', (
    tester,
  ) async {
    await pumpWide(tester);
    expect(find.text(SettingsStrings.changesSave), findsOneWidget);
    expect(find.byType(SystemSettingsSection), findsNothing);

    await tester.tap(find.text(SettingsStrings.systems));
    await tester.pump();
    expect(find.byType(SystemSettingsSection), findsOneWidget);
    expect(find.text(SettingsStrings.accountTitle), findsNothing);
  });

  // Overflow stripes don't show in a profile build, so each desktop width is
  // pumped. The scroll view spans the whole pane (the wheel works over the
  // margins), Reset sits at the end of its row, the Kiosk switches share one
  // right edge with the Layout control, and paired Data buttons line up.
  for (final width in const [900.0, 1440.0, 2576.0]) {
    testWidgets('General lays out at ${width.toInt()}px', (tester) async {
      tester.view.physicalSize = Size(width, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(const SettingsScreen()));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(SingleChildScrollView).first).width,
        width,
      );

      // The test font is wide enough to wrap Reset under its label at 900.
      if (width > 900) {
        final extensions = tester.getRect(
          find.ancestor(
            of: find.text(SettingsStrings.resetExtensionsButton),
            matching: find.byType(Wrap),
          ),
        );
        expect(
          tester
              .getRect(find.text(SettingsStrings.resetExtensionsButton))
              .right,
          extensions.right,
        );
      }

      final layoutRight = tester
          .getRect(find.text(SettingsStrings.layoutGrid).last)
          .right;
      for (final label in [
        SettingsStrings.achievementCountSwitch,
        SettingsStrings.fileTagsSwitch,
      ]) {
        final row = find.ancestor(
          of: find.text(label),
          matching: find.byType(Wrap),
        );
        final switchRect = tester.getRect(
          find.descendant(of: row.first, matching: find.byType(UiSwitch)),
        );
        expect(switchRect.right, closeTo(layoutRight, 16), reason: label);
      }

      // Below 900 the cards stack and the Data actions take one column.
      if (width > 900) {
        expect(
          tester.getTopLeft(find.text(SettingsStrings.backupButton)).dy,
          tester.getTopLeft(find.text(SettingsStrings.restoreButton)).dy,
        );
      }
    });
  }

  // A phone keeps one column and no desktop header, and must not overflow.
  testWidgets('a phone gets one column without the page header', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(380, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(const SettingsScreen()));
    await tester.pump();

    expect(find.text(SettingsStrings.changesSave), findsNothing);
    expect(find.text(SettingsStrings.generalTab), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
