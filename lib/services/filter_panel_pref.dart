import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'pref_keys.dart';

/// Whether the games grid's filter side bar is hidden (Ctrl+Alt+B). Shared by
/// the system and playlist views, so a toggle in one holds in the other.
final ValueNotifier<bool> filterPanelHiddenListenable = ValueNotifier(false);

/// Reads the saved flag. The screens call it as they open.
Future<void> loadFilterPanelHidden() async {
  final prefs = await SharedPreferences.getInstance();
  filterPanelHiddenListenable.value =
      prefs.getBool(PrefKeys.filterPanelHidden) ?? false;
}

/// Flips the panel and persists the new state.
Future<void> toggleFilterPanel() async {
  final hidden = !filterPanelHiddenListenable.value;
  filterPanelHiddenListenable.value = hidden;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(PrefKeys.filterPanelHidden, hidden);
}
