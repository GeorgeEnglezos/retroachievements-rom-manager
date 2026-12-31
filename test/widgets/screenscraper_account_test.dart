import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/services/scan_run.dart';
import 'package:rarm/services/scraper/artwork_site.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/screenscraper_account.dart';
import 'package:rarm/widgets/ui/ui_button.dart';

import '../support/fake_screenscraper.dart';

void main() {
  Finder button(String label) => find.widgetWithText(UiButton, label);
  bool enabled(WidgetTester t, String label) =>
      t.widget<UiButton>(button(label)).onPressed != null;

  Future<void> show(WidgetTester tester, FakeScreenScraper site) =>
      tester.pumpWidget(MaterialApp(
        theme: uiTheme(UiTokens.standard),
        home: Scaffold(
            body: SingleChildScrollView(
                child: ScreenScraperAccount(key: UniqueKey(), site: site))),
      ));

  testWidgets('a wrong password, the right one, then out again',
      (tester) async {
    final site = FakeScreenScraper()..refusal = LookupStop.signInRefused;
    await show(tester, site);
    expect(enabled(tester, ArtworkStrings.signIn), isFalse);

    final fields = find.byType(TextField);
    await tester.enterText(fields.first, 'Player');
    await tester.enterText(fields.last, 'wrong');
    await tester.pump();
    expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
    await tester.tap(button(ArtworkStrings.signIn));
    await tester.pumpAndSettle();
    expect(find.text(ArtworkStrings.wrongSignIn), findsOneWidget);

    site.refusal = null;
    await tester.tap(button(ArtworkStrings.signIn));
    await tester.pumpAndSettle();
    expect(find.text(ArtworkStrings.signedIn), findsOneWidget);
    expect(find.textContaining('Player'), findsNothing);

    // Nobody pulls the sign-in from under a running download.
    final run = ScanRun()..start(total: 3);
    await tester.pump();
    expect(enabled(tester, ArtworkStrings.signOut), isFalse);
    run.stop();
    await tester.pumpAndSettle();

    await tester.tap(button(ArtworkStrings.signOut));
    await tester.pumpAndSettle();
    expect(find.text(ArtworkStrings.optional), findsOneWidget);
    // Nothing typed before is left behind.
    expect(find.textContaining('Player'), findsNothing);
  });

  testWidgets('asks again when the site refuses the saved sign-in',
      (tester) async {
    await show(tester, FakeScreenScraper(user: 'Player')..refused = true);
    expect(find.text(ArtworkStrings.signInAgain), findsOneWidget);
    expect(button(ArtworkStrings.signIn), findsOneWidget);
  });

  testWidgets('a build that cannot use the site shows nothing',
      (tester) async {
    await show(tester, FakeScreenScraper(devId: ''));
    expect(find.text(ArtworkStrings.screenScraper), findsNothing);
  });
}
