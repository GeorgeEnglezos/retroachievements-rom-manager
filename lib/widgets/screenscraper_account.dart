import 'package:material_ui/material_ui.dart';

import '../services/scraper/artwork_download.dart';
import '../services/scraper/artwork_site.dart';
import '../services/scraper/screenscraper.dart';
import '../services/secret_store.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'account_sign_in.dart';

/// Settings, under Accounts: signing in to ScreenScraper and out again. Shows
/// nothing in a build that can't use the site.
class ScreenScraperAccount extends StatefulWidget {
  final ScreenScraper? site;
  const ScreenScraperAccount({super.key, this.site});

  @override
  State<ScreenScraperAccount> createState() => _ScreenScraperAccountState();
}

class _ScreenScraperAccountState extends State<ScreenScraperAccount> {
  late final _site = widget.site ?? ArtworkDownloads.instance.screenScraper;

  @override
  void initState() {
    super.initState();
    _site.load();
  }

  Future<String?> _signIn(String name, String password) async =>
      switch (await _site.signIn(name, password)) {
        null => null,
        LookupStop.signInRefused => ArtworkStrings.wrongSignIn,
        LookupStop.keyRefused =>
          ArtworkStrings.keyRefused(ArtworkStrings.screenScraper),
        LookupStop.limitReached => ArtworkStrings.dayUsedUp,
        LookupStop.unreachable =>
          ArtworkStrings.unreachable(ArtworkStrings.screenScraper),
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _site,
        builder: (context, _) => !_site.available
            ? const SizedBox.shrink()
            : Container(
                margin: const EdgeInsets.only(top: 16),
                padding: const EdgeInsets.only(top: 14),
                decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: context.ui.hairline))),
                child: AccountSignIn(
                  site: ArtworkStrings.screenScraper,
                  signedIn: _site.ready,
                  note: ArtworkStrings.optional,
                  secretLabel: ArtworkStrings.password,
                  about: SecretStore.usingFallback
                      ? ArtworkStrings.signInAboutPlain
                      : ArtworkStrings.signInAbout,
                  error:
                      _site.signInRefused ? ArtworkStrings.signInAgain : null,
                  link: (
                    label: ArtworkStrings.createAccount,
                    url: ArtworkStrings.createAccountUrl,
                  ),
                  onSignIn: _signIn,
                  onSignOut: _site.signOut,
                ),
              ),
      );
}
