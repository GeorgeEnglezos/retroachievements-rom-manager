import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rarm/services/filter_panel_pref.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    filterPanelHiddenListenable.value = false;
  });
  tearDown(() => filterPanelHiddenListenable.value = false);

  test('a fresh install shows the filter panel', () async {
    await loadFilterPanelHidden();
    expect(filterPanelHiddenListenable.value, isFalse);
  });

  // A hidden filter panel stays hidden after a restart.
  test('toggling persists across a restart', () async {
    await toggleFilterPanel();
    expect(filterPanelHiddenListenable.value, isTrue);

    filterPanelHiddenListenable.value = false; // a new run starts from defaults
    await loadFilterPanelHidden();
    expect(filterPanelHiddenListenable.value, isTrue);

    await toggleFilterPanel();
    filterPanelHiddenListenable.value = true;
    await loadFilterPanelHidden();
    expect(filterPanelHiddenListenable.value, isFalse);
  });
}
