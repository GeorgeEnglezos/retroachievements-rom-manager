import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/services/credentials.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/services/secret_store.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/ra_account.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    SecretStore.resetForTest();
  });

  Future<void> show(WidgetTester tester, CredentialVerifier verify) async {
    await tester.pumpWidget(MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: Scaffold(
          body: SingleChildScrollView(child: RaAccount(verify: verify))),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.tap(find.text(ArtworkStrings.signIn));
    await tester.pumpAndSettle();
  }

  testWidgets('saves only a pair that works, then hides it', (tester) async {
    Object? failure = const RaHttpException(401);
    await show(tester, (_, _) async {
      if (failure case final f?) throw f;
      return '/UserPic/Player.png';
    });
    await tester.enterText(find.byType(TextField).first, ' Player ');
    await tester.enterText(find.byType(TextField).last, 'KEY1');
    await tester.pump();
    await signIn(tester);
    expect(find.text(WizardStrings.credentialsRejected), findsOneWidget);
    expect(await savedCredentials(), isNull);

    // No answer says nothing about the key.
    failure = const RaHttpException(503);
    await signIn(tester);
    expect(
        find.text(
            ArtworkStrings.unreachable(SettingsStrings.retroAchievements)),
        findsOneWidget);

    failure = null;
    await signIn(tester);
    expect(await savedCredentials(), ('Player', 'KEY1'));
    expect(find.text(ArtworkStrings.signedIn), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('Player'), findsNothing);

    await tester.tap(find.text(ArtworkStrings.signOut));
    await tester.pumpAndSettle();
    expect(await savedCredentials(), isNull);
    expect(await accountConfirmed(), isFalse);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.textContaining('Player'), findsNothing);
  });

  testWidgets('a saved pair that was never confirmed stays in the fields',
      (tester) async {
    await saveAccount('Player', 'KEY1', '');
    await show(tester, (_, _) async => '/UserPic/Player.png');
    expect(find.text(SettingsStrings.notSignedIn), findsOneWidget);
    expect(find.text('Player'), findsOneWidget);
    await signIn(tester);
    expect(find.text(ArtworkStrings.signedIn), findsOneWidget);
  });
}
