import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'pref_keys.dart';

/// Whether the desktop side menu is shrunk to its icons (Ctrl+B). The shell and
/// every pushed page listen, so a toggle applies everywhere at once.
final ValueNotifier<bool> sideMenuHiddenListenable = ValueNotifier(false);

/// Reads the saved flag. Call once at startup so the first build uses it.
Future<void> initSideMenu() async {
  final prefs = await SharedPreferences.getInstance();
  sideMenuHiddenListenable.value =
      prefs.getBool(PrefKeys.sideMenuHidden) ?? false;
}

/// Flips the menu and persists the new state.
Future<void> toggleSideMenu() async {
  final hidden = !sideMenuHiddenListenable.value;
  sideMenuHiddenListenable.value = hidden;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(PrefKeys.sideMenuHidden, hidden);
}
