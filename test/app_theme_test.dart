import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rarm/services/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => appThemeListenable.value = AppTheme.dreamcast);

  test('defaults to Dreamcast when nothing saved', () async {
    SharedPreferences.setMockInitialValues({});
    await appThemeListenable.init();
    expect(appThemeListenable.value, AppTheme.dreamcast);
  });

  test('an unrecognised stored value falls back to Dreamcast', () async {
    // Guards the persisted contract: a theme removed in a later build must not
    // crash an old pref, it degrades to the default.
    SharedPreferences.setMockInitialValues({'app_theme': 'bogus'});
    await appThemeListenable.init();
    expect(appThemeListenable.value, AppTheme.dreamcast);
  });

  test('a saved Light or Nord theme loads as the default', () async {
    // Both were removed in the redesign; users who had picked them must land
    // on the new default rather than on whatever the old default was.
    for (final removed in ['light', 'nord']) {
      SharedPreferences.setMockInitialValues({'app_theme': removed});
      appThemeListenable.value = AppTheme.dark;
      await appThemeListenable.init();
      expect(appThemeListenable.value, AppTheme.dreamcast);
    }
  });

  test('every theme round-trips through prefs by name', () async {
    // The enum .name is the on-disk key; this catches a rename that would
    // silently reset a user's saved theme.
    for (final theme in AppTheme.values) {
      SharedPreferences.setMockInitialValues({});
      await appThemeListenable.save(theme);
      expect(appThemeListenable.value, theme);
      // Forget it, then read it back off disk.
      appThemeListenable.value = AppTheme.dreamcast;
      await appThemeListenable.init();
      expect(appThemeListenable.value, theme);
    }
  });

  test('theme labels are unique', () {
    final labels = AppTheme.values.map((t) => t.label).toList();
    expect(labels.toSet(), hasLength(labels.length));
  });
}
