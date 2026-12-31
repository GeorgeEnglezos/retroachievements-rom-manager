import 'package:material_ui/material_ui.dart';

import '../services/credentials.dart';
import '../services/ra_service.dart';
import '../services/settings_bus.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'account_sign_in.dart';
import 'ra_image.dart';

/// Where RA shows a user their Web API key. Their API docs still link the older
/// controlpanel.php; this is the current settings page it lands on.
const kRaApiKeyUrl = 'https://retroachievements.org/settings?tab=applications';

/// Verifies a username/key pair against RA and returns the account's canonical
/// avatar path. Throws when they don't match.
typedef CredentialVerifier =
    Future<String> Function(String username, String apiKey);

/// Asks RA's profile endpoint through [RaService], which already sets the
/// User-Agent the API requires.
Future<String> verifyWithRa(String username, String apiKey) =>
    RaService(username: username, apiKey: apiKey).getUserPicPath();

/// Settings, under Accounts: signing in to RetroAchievements and out again.
class RaAccount extends StatefulWidget {
  final CredentialVerifier verify;
  const RaAccount({super.key, this.verify = verifyWithRa});

  @override
  State<RaAccount> createState() => _RaAccountState();
}

class _RaAccountState extends State<RaAccount> {
  /// Null until read.
  ({String name, String key, bool confirmed})? _saved;

  /// Home checks the account at every start, and setup or a restored backup can
  /// change it.
  final _changes = Listenable.merge([raAvatarListenable, otherSettingsListenable]);

  @override
  void initState() {
    super.initState();
    _changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final saved = (
      name: await savedUsername(),
      key: await readApiKey(),
      confirmed: await accountConfirmed(),
    );
    if (mounted) setState(() => _saved = saved);
  }

  void _changed() {
    raAvatarListenable.value++;
    publishSettingsChange();
  }

  Future<String?> _signIn(String name, String key) async {
    final (username, apiKey) = (name.trim(), key.trim());
    final String avatar;
    try {
      avatar = await widget.verify(username, apiKey);
    } on RaHttpException catch (e) {
      return e.status >= 500 || e.status == 429
          ? ArtworkStrings.unreachable(SettingsStrings.retroAchievements)
          : WizardStrings.credentialsRejected;
    } catch (_) {
      return ArtworkStrings.unreachable(SettingsStrings.retroAchievements);
    }
    // Only a pair that works is saved, so a typo can't break every later fetch.
    await saveAccount(username, apiKey, avatar);
    _changed();
    return null;
  }

  Future<void> _signOut() async {
    await clearAccount();
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    if (saved == null) return const SizedBox.shrink();
    return AccountSignIn(
      // New fields whenever another account is saved.
      key: ValueKey((saved.name, saved.key)),
      site: SettingsStrings.retroAchievements,
      signedIn: saved.confirmed && saved.name.isNotEmpty && saved.key.isNotEmpty,
      note: SettingsStrings.notSignedIn,
      secretLabel: SettingsStrings.apiKeyLabel,
      about: context.hasSideMenuLayout
          ? SettingsStrings.accountHelp
          : SettingsStrings.accountHelpPhone,
      link: (label: WizardStrings.getApiKeyButton, url: kRaApiKeyUrl),
      saved: (saved.name, saved.key),
      onSignIn: _signIn,
      onSignOut: _signOut,
    );
  }
}
