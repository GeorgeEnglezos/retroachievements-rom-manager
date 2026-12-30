import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/screens/home_screen.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/widgets/fetch_fab.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => appModeListenable.value = AppMode.cleaning);

  // The library's update button is the round one in the corner on every width.
  // Kiosk leaves library upkeep to Cleaning. Home stays alive under the
  // shell, so the switch is made with the screen already up.
  for (final desktop in const [true, false]) {
    testWidgets('the update button follows the mode on a '
        '${desktop ? 'desktop' : 'phone'}', (tester) async {
      tester.view.physicalSize =
          desktop ? const Size(1440, 900) : const Size(380, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Finder update() => find.byType(FetchFab);

      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await tester.pump();
      expect(update(), findsOneWidget);

      appModeListenable.value = AppMode.gaming;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the FAB animates out
      expect(update(), findsNothing);

      appModeListenable.value = AppMode.cleaning;
      await tester.pump();
      expect(update(), findsOneWidget);
    });
  }
}
