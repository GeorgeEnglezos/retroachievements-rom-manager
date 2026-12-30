import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/secret_store.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/widgets/require_credentials.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // Flutter keeps a snackbar with an action until it is swiped away, which a
  // mouse can't do.
  testWidgets('the missing credentials message goes away by itself', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    SecretStore.resetForTest();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => requireCredentials(context),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text(SettingsStrings.credentialsMissing), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(SettingsStrings.credentialsMissing), findsNothing);
  });
}
