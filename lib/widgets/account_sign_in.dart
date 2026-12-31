import 'package:material_ui/material_ui.dart';

import '../services/file_actions.dart';
import '../services/scan_progress.dart';
import '../services/scan_run.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_focusable.dart';

/// One site under Accounts in Settings: the fields to sign in with, or just
/// "Signed in" and a way out. Never shows the username once signed in: it would
/// end up in people's screenshots.
class AccountSignIn extends StatefulWidget {
  final String site;
  final bool signedIn;

  /// Under the site's name while signed out.
  final String note;
  final String secretLabel;
  final String about;

  /// Shown until the user tries to sign in.
  final String? error;
  final ({String label, String url}) link;

  /// What the fields start with.
  final (String, String) saved;

  /// Answers with what went wrong, or null.
  final Future<String?> Function(String name, String secret) onSignIn;
  final VoidCallback onSignOut;

  const AccountSignIn({
    super.key,
    required this.site,
    required this.signedIn,
    required this.note,
    required this.secretLabel,
    required this.about,
    this.error,
    required this.link,
    this.saved = const ('', ''),
    required this.onSignIn,
    required this.onSignOut,
  });

  @override
  State<AccountSignIn> createState() => _AccountSignInState();
}

class _AccountSignInState extends State<AccountSignIn> {
  late final _name = TextEditingController(text: widget.saved.$1);
  late final _secret = TextEditingController(text: widget.saved.$2);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _secret.dispose();
    super.dispose();
  }

  bool get _filled => _name.text.trim().isNotEmpty && _secret.text.isNotEmpty;

  Future<void> _signIn() async {
    if (_busy || !_filled) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onSignIn(_name.text, _secret.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      if (error == null) {
        _name.clear();
        _secret.clear();
      }
    });
  }

  Future<void> _openLink() async {
    if (await FileActions.openUrl(widget.link.url)) return;
    if (mounted) setState(() => _error = ArtworkStrings.createAccountFailed);
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final bold = ui.body
        .copyWith(fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w600);
    final muted = bold.copyWith(fontWeight: FontWeight.w400, color: ui.muted);
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.site, style: bold),
        Text(widget.signedIn ? ArtworkStrings.signedIn : widget.note,
            style: muted),
      ],
    );
    if (!widget.signedIn) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [heading, const SizedBox(height: 10), ..._form(bold, muted)],
      );
    }
    return Row(
      children: [
        Expanded(child: heading),
        const SizedBox(width: 12),
        ListenableBuilder(
          listenable: ScanProgress.instance,
          builder: (context, _) => UiButton(
            label: ArtworkStrings.signOut,
            variant: UiButtonVariant.secondary,
            // A running scan or download is using the sign-in.
            onPressed: ScanRun.busy ? null : widget.onSignOut,
          ),
        ),
      ],
    );
  }

  List<Widget> _form(TextStyle bold, TextStyle muted) {
    final ui = context.ui;
    Widget field(String label, TextEditingController controller,
            {bool secret = false}) =>
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(label, style: bold),
              const SizedBox(height: 6),
              UiFocusZoom(
                child: TextField(
                  controller: controller,
                  obscureText: secret,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction:
                      secret ? TextInputAction.done : TextInputAction.next,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: secret ? (_) => _signIn() : null,
                ),
              ),
            ],
          ),
        );
    final name = field(ArtworkStrings.username, _name);
    final secret = field(widget.secretLabel, _secret, secret: true);
    final error = _error ?? widget.error;
    return [
      if (context.hasSideMenuLayout)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: name),
            const SizedBox(width: 14),
            Expanded(child: secret),
          ],
        )
      else ...[name, const SizedBox(height: 14), secret],
      const SizedBox(height: 8),
      Text(widget.about, style: muted),
      if (error != null) ...[
        const SizedBox(height: 8),
        Text(error, style: ui.body.copyWith(color: ui.danger)),
      ],
      const SizedBox(height: 10),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: UiFocusZoom(
              child: InkWell(
                onTap: _openLink,
                borderRadius: ui.roundSm,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    widget.link.label,
                    style: bold.copyWith(decoration: TextDecoration.underline),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          UiButton(
            label: _busy ? ArtworkStrings.signingIn : ArtworkStrings.signIn,
            variant: UiButtonVariant.secondary,
            onPressed: _filled && !_busy ? _signIn : null,
          ),
        ],
      ),
    ];
  }
}
