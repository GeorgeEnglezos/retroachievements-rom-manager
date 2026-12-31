import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'emulator_catalog.dart';
import 'pref_keys.dart';

/// Which RetroArch core each console launches with on Android. RetroArch keeps
/// its cores in private storage, so RARM cannot see which are installed: the
/// user picks one, and says whether the game started.
class RetroArchCores {
  RetroArchCores._();

  static Future<Map<int, String>> _chosen() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(PrefKeys.retroArchCores);
    if (raw == null) return {};
    try {
      return {
        for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
          int.parse(e.key): e.value as String,
      };
    } catch (_) {
      return {};
    }
  }

  static Future<List<String>> _working() async =>
      (await SharedPreferences.getInstance())
          .getStringList(PrefKeys.retroArchCoresWorking) ??
      const [];

  /// The core [consoleId] launches with: the user's pick, else the default.
  /// Null when RetroArch has none for it.
  static Future<String?> coreFor(int consoleId) async {
    final cores = EmulatorCatalog.androidCoresFor(consoleId);
    final chosen = (await _chosen())[consoleId];
    return cores.contains(chosen) ? chosen : cores.firstOrNull;
  }

  /// Launches [consoleId] with [core] from now on. A different core is untried,
  /// so the next launch asks again whether the game started.
  static Future<void> choose(int consoleId, String core) async {
    if (await coreFor(consoleId) == core) return;
    final chosen = await _chosen()..[consoleId] = core;
    final working = [...await _working()]..remove('$consoleId');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefKeys.retroArchCores,
        jsonEncode(chosen.map((k, v) => MapEntry('$k', v))));
    await prefs.setStringList(PrefKeys.retroArchCoresWorking, working);
  }

  /// Whether the user said [consoleId]'s core starts its games.
  static Future<bool> isWorking(int consoleId) async =>
      (await _working()).contains('$consoleId');

  static Future<void> markWorking(int consoleId) async {
    final working = {...await _working(), '$consoleId'};
    await (await SharedPreferences.getInstance()).setStringList(
        PrefKeys.retroArchCoresWorking, working.toList());
  }
}
