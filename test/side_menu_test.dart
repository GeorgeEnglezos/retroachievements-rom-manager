import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rarm/services/side_menu.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sideMenuHiddenListenable.value = false;
  });
  tearDown(() => sideMenuHiddenListenable.value = false);

  test('a fresh install shows the menu', () async {
    await initSideMenu();
    expect(sideMenuHiddenListenable.value, isFalse);
  });

  // A hidden menu stays hidden after a restart.
  test('toggling persists across a restart', () async {
    await toggleSideMenu();
    expect(sideMenuHiddenListenable.value, isTrue);

    sideMenuHiddenListenable.value = false; // a new run starts from defaults
    await initSideMenu();
    expect(sideMenuHiddenListenable.value, isTrue);

    await toggleSideMenu();
    sideMenuHiddenListenable.value = true;
    await initSideMenu();
    expect(sideMenuHiddenListenable.value, isFalse);
  });
}
