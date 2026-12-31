import 'package:material_ui/material_ui.dart';

import '../services/file_actions.dart';
import '../services/scraper/artwork_site.dart';
import '../services/scraper/screenscraper.dart';
import '../services/secret_store.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';

/// Asks for the user's ScreenScraper sign-in. True once the site took it.
Future<bool> showScreenScraperSignIn(
        BuildContext context, ScreenScraper site) async =>
    await showDialog<bool>(
        context: context, builder: (_) => _SignInDialog(site)) ??
    false;

class _SignInDialog extends StatefulWidget {
  final ScreenScraper site;
  const _SignInDialog(this.site);

  @override
  State<_SignInDialog> createState() => _SignInDialogState();
}

class _SignInDialogState extends State<_SignInDialog> {
  late final _name = TextEditingController(text: widget.site.username);
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _filled =>
      _name.text.trim().isNotEmpty && _password.text.isNotEmpty;

  Future<void> _submit() async {
    if (_busy || !_filled) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final stop = await widget.site.signIn(_name.text, _password.text);
    if (!mounted) {
      // Cancelled while the site was answering.
      if (stop == null) await widget.site.signOut();
      return;
    }
    if (stop == null) return Navigator.pop(context, true);
    setState(() {
      _busy = false;
      _error = switch (stop) {
        LookupStop.signInRefused => ArtworkStrings.wrongSignIn,
        LookupStop.keyRefused =>
          ArtworkStrings.keyRefused(ArtworkStrings.screenScraper),
        LookupStop.limitReached => ArtworkStrings.dayUsedUp,
        LookupStop.unreachable =>
          ArtworkStrings.unreachable(ArtworkStrings.screenScraper),
      };
    });
  }

  Future<void> _createAccount() async {
    if (await FileActions.openUrl(ArtworkStrings.createAccountUrl)) return;
    if (mounted) setState(() => _error = ArtworkStrings.createAccountFailed);
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    Widget field(String label, TextEditingController controller,
            {bool secret = false}) =>
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(label,
                  style: ui.body
                      .copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              UiFocusZoom(
                child: TextField(
                  key: ValueKey(label),
                  controller: controller,
                  autofocus: !secret,
                  obscureText: secret,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction:
                      secret ? TextInputAction.done : TextInputAction.next,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: secret ? (_) => _submit() : null,
                ),
              ),
            ],
          ),
        );
    return UiDialog(
      title: ArtworkStrings.signInTitle,
      actions: [
        UiButton(
          label: ArtworkStrings.cancel,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context),
        ),
        UiButton(
          label: _busy ? ArtworkStrings.signingIn : ArtworkStrings.signIn,
          onPressed: _filled && !_busy ? _submit : null,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            SecretStore.usingFallback
                ? ArtworkStrings.signInAboutPlain
                : ArtworkStrings.signInAbout,
            style: ui.body
                .copyWith(fontSize: 13, height: 18 / 13, color: ui.muted),
          ),
          const SizedBox(height: 16),
          field(ArtworkStrings.username, _name),
          const SizedBox(height: 14),
          field(ArtworkStrings.password, _password, secret: true),
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            Text(error, style: ui.body.copyWith(color: ui.danger)),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: UiFocusZoom(
              child: InkWell(
                onTap: _createAccount,
                borderRadius: ui.roundSm,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    ArtworkStrings.createAccount,
                    style: ui.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
