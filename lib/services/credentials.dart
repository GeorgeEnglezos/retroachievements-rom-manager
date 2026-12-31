import 'package:shared_preferences/shared_preferences.dart';
import 'pref_keys.dart';
import 'secret_store.dart';

/// The RA Web API key, or '' when unset.
///
/// Versions before secure storage kept the key as a plaintext pref. The first
/// read after upgrading moves it into [SecretStore] and clears the pref.
/// Migrating lazily here rather than at startup means there is no
/// initialization order to get wrong, and a user who skips a release still
/// migrates on their next launch.
Future<String> readApiKey() async {
  final stored = await SecretStore.read(PrefKeys.raApiKey);
  if (stored != null && stored.isNotEmpty) return stored;

  final prefs = await SharedPreferences.getInstance();
  final legacy = prefs.getString(PrefKeys.raApiKey) ?? '';
  if (legacy.isEmpty) return '';

  // In fallback the store *is* this pref, so writing and then removing would
  // delete the key we just recovered. Nothing to migrate in that case.
  if (SecretStore.usingFallback) return legacy;

  await SecretStore.write(PrefKeys.raApiKey, legacy);
  await prefs.remove(PrefKeys.raApiKey);
  return legacy;
}

/// Persists the key, or clears it when [value] is empty. Empty has always meant
/// "no credentials" to [savedCredentials], so an empty string is never stored.
Future<void> saveApiKey(String value) async {
  if (value.isEmpty) {
    await SecretStore.delete(PrefKeys.raApiKey);
    return;
  }
  await SecretStore.write(PrefKeys.raApiKey, value);
}

/// The saved RA username, or '' when unset.
Future<String> savedUsername() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(PrefKeys.raUsername) ?? '';
}

/// Saved RA credentials as (username, apiKey), or null when either is missing.
Future<(String, String)?> savedCredentials() async {
  final username = await savedUsername();
  final apiKey = await readApiKey();
  if (username.isEmpty || apiKey.isEmpty) return null;
  return (username, apiKey);
}

/// Whether RetroAchievements accepted the saved username and key. The address
/// of the profile picture is only ever saved from its answer.
Future<bool> accountConfirmed() async =>
    ((await SharedPreferences.getInstance()).getString(PrefKeys.raAvatarPath) ??
            '')
        .isNotEmpty;

/// Saves a username and key that RetroAchievements accepted.
Future<void> saveAccount(
    String username, String apiKey, String avatarPath) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(PrefKeys.raUsername, username);
  await saveApiKey(apiKey);
  await prefs.setString(PrefKeys.raAvatarPath, avatarPath);
}

/// Signs out: forgets the username, the key and the profile picture.
Future<void> clearAccount() async {
  final prefs = await SharedPreferences.getInstance();
  await saveApiKey('');
  // An older version's plaintext copy would otherwise be read back.
  for (final key in const [
    PrefKeys.raApiKey,
    PrefKeys.raUsername,
    PrefKeys.raAvatarPath,
    PrefKeys.raAvatarVersion,
  ]) {
    await prefs.remove(key);
  }
}
