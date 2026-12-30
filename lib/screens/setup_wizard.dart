import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/log_service.dart';
import '../services/console_map.dart';
import '../services/credentials.dart';
import '../services/library_folder.dart';
import '../services/pref_keys.dart';
import '../services/ra_service.dart';
import '../services/rom_file_lister.dart';
import '../services/scan_settings.dart';
import '../services/scraper/frontend_import.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import '../widgets/found_artwork_list.dart';
import '../widgets/app_mode_toggle.dart';
import '../widgets/phone_header.dart';
import '../widgets/pick_library_folder.dart';
import '../widgets/restore_backup.dart';
import '../widgets/theme_picker.dart';
import '../widgets/ui_scale_control.dart';
import '../widgets/ui/ui_button.dart';
import '../widgets/ui/ui_dropdown.dart';
import '../widgets/ui/ui_progress_bar.dart';
import 'home_screen.dart';
import '../widgets/ui/ui_focusable.dart';

/// Where RA shows a user their Web API key. Their API docs still link the older
/// controlpanel.php; this is the current settings page it lands on.
const kRaApiKeyUrl = 'https://retroachievements.org/settings?tab=applications';

/// Verifies a username/key pair against RA and returns the account's canonical
/// avatar path, or throws when the pair is rejected.
typedef CredentialVerifier =
    Future<String> Function(String username, String apiKey);

/// Finds what other apps on this device have for [romPaths] under [root].
typedef ArtworkFinder =
    Future<List<FrontendImport>> Function(String root, Set<String> romPaths);

/// Opens setup as a modal. Tapping outside does not close it; a half-finished
/// setup is left by Skip, which still marks it handled.
Future<void> showSetupWizard(
  BuildContext context, [
  SetupWizard wizard = const SetupWizard(),
]) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => wizard,
);

/// First-run setup. Opened over [AppShell] until [PrefKeys.setupDone] is set,
/// and reachable again from Settings.
class SetupWizard extends StatefulWidget {
  /// Injectable for tests; defaults to a real RA profile lookup.
  final CredentialVerifier? verifyCredentials;

  /// Injectable for tests: skips the system folder picker.
  final String? initialFolder;

  /// Injectable for tests: opens straight on a given step.
  final int initialStep;

  /// Injectable for tests; default to the real search and store.
  final ArtworkFinder findArtwork;
  final Future<void> Function(Iterable<FrontendImport>) storeArtwork;

  const SetupWizard({
    super.key,
    this.verifyCredentials,
    this.initialFolder,
    this.initialStep = 0,
    this.findArtwork = findFrontendImports,
    this.storeArtwork = storeImports,
  });

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  late int _step = widget.initialStep;
  VerifiedCredentials? _verifiedCredentials;
  String? _folder;
  bool _finishing = false;

  static final _lastStep = _stepNames.length - 1;

  // Real verification hits RA's profile endpoint through RaService, which
  // already sets the User-Agent the API requires.
  CredentialVerifier get _verify =>
      widget.verifyCredentials ??
      (username, apiKey) =>
          RaService(username: username, apiKey: apiKey).getUserPicPath();

  // Step 1 (credentials) must verify before the user can move on; a wrong key
  // is the one setup mistake that fails silently everywhere else. Step 2 needs
  // a folder; there is nothing to scan without one.
  bool get _canContinue => switch (_step) {
    1 => _verifiedCredentials != null,
    2 => _folder != null,
    _ => _step < _lastStep,
  };

  void _next() {
    if (_step < _lastStep) setState(() => _step++);
  }

  void _back() {
    if (_step > 0) setState(() => _step--);
  }

  // Marks setup handled and closes the modal onto the shell underneath.
  // Whatever earlier steps saved stays saved; skipping abandons the remaining
  // steps, not the finished ones.
  Future<void> _finish({bool startScan = false}) async {
    if (_finishing) return; // a second tap during the route transition
    _finishing = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefKeys.setupDone, true);
    if (!mounted) return;
    if (startScan) firstScanRequest.value = true;
    Navigator.of(context).pop();
  }

  Widget _stepBody() => switch (_step) {
    0 => const _WelcomeStep(),
    1 => _CredentialsStep(
      verify: _verify,
      verified: _verifiedCredentials,
      onVerifiedChanged: (v) => setState(() => _verifiedCredentials = v),
    ),
    2 => _FolderStep(
      initialFolder: widget.initialFolder,
      findArtwork: widget.findArtwork,
      storeArtwork: widget.storeArtwork,
      onFolderChanged: (f) => setState(() => _folder = f),
    ),
    3 => const _StyleStep(),
    _ => _FirstScanStep(folder: _folder),
  };

  // Only the current step: a PageView needs a fixed height, which stretched
  // every step to the dialog's maximum.
  Widget _steps(double pad) => AnimatedSwitcher(
    duration: UiMotion.medium,
    // Passthrough keeps each step at the frame's full width.
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.passthrough,
      alignment: Alignment.topCenter,
      children: [...previous, ?current],
    ),
    child: Padding(
      key: ValueKey(_step),
      padding: EdgeInsets.symmetric(horizontal: pad),
      child: _stepBody(),
    ),
  );

  // Back on the device goes to the previous step before it leaves setup.
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _step == 0,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: context.hasSideMenuLayout ? _modal(context) : _phonePage(context),
  );

  // A page of its own: the header, the bar, the step, and its buttons pinned
  // at the bottom within a thumb's reach.
  Widget _phonePage(BuildContext context) {
    final ui = context.ui;
    Widget button(
      String label,
      VoidCallback? onPressed, {
      bool primary = false,
    }) => UiButton(
      label: label,
      height: 48,
      variant: primary ? UiButtonVariant.primary : UiButtonVariant.secondary,
      onPressed: onPressed,
    );
    return Dialog.fullscreen(
      backgroundColor: ui.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PhoneHeader(
            title: WizardStrings.setupTitle,
            actions: [
              UiFocusZoom(
                child: InkWell(
                  onTap: _finish,
                  borderRadius: ui.roundSm,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 13,
                    ),
                    child: Text(
                      WizardStrings.skipSetup,
                      style: ui.body.copyWith(
                        fontSize: 13,
                        height: 18 / 13,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: WizardStepBar(current: _step),
          ),
          SizedBox(height: context.isLandscapePhone ? 12 : 28),
          Expanded(child: _steps(16)),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: ui.hairline)),
              ),
              child: Row(
                children: [
                  if (_step > 0) ...[
                    button(WizardStrings.backButton, _back),
                    const SizedBox(width: 8),
                  ],
                  if (_step == _lastStep) ...[
                    button(WizardStrings.laterButton, _finish),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: _step < _lastStep
                        ? button(
                            WizardStrings.continueButton,
                            _canContinue ? _next : null,
                            primary: true,
                          )
                        : button(
                            WizardStrings.startScanButton,
                            () => _finish(startScan: true),
                            primary: true,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modal(BuildContext context) {
    final ui = context.ui;
    final size = MediaQuery.sizeOf(context);
    const pad = 28.0;
    return Dialog(
      backgroundColor: ui.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: ui.roundLg,
        side: BorderSide(color: ui.hairline, width: ui.borderWidth),
      ),
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 720,
          maxHeight: size.height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(pad, 22, pad, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      WizardStrings.setupTitle,
                      style: ui.body.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  UiFocusZoom(
                    child: InkWell(
                      onTap: _finish,
                      borderRadius: ui.roundSm,
                      child: Text(
                        WizardStrings.skipSetup,
                        style: ui.body.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(pad, 18, pad, 0),
              child: WizardStepBar(current: _step),
            ),
            const SizedBox(height: 22),
            // Flexible: the dialog hugs a short step, and a tall one (the
            // folder list) gets the rest and scrolls.
            Flexible(child: _steps(pad)),
            const SizedBox(height: 16),
            Divider(height: 1, color: ui.hairline),
            Padding(
              padding: const EdgeInsets.fromLTRB(pad, 16, pad, 16),
              child: Row(
                children: [
                  // Nothing to go back to on the first step.
                  if (_step > 0)
                    UiButton(
                      label: WizardStrings.backButton,
                      variant: UiButtonVariant.secondary,
                      onPressed: _back,
                    ),
                  const Spacer(),
                  if (_step < _lastStep)
                    UiButton(
                      label: WizardStrings.continueButton,
                      onPressed: _canContinue ? _next : null,
                    )
                  else ...[
                    UiButton(
                      label: WizardStrings.laterButton,
                      variant: UiButtonVariant.secondary,
                      onPressed: _finish,
                    ),
                    const SizedBox(width: 8),
                    UiButton(
                      label: WizardStrings.startScanButton,
                      onPressed: () => _finish(startScan: true),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Labels for [_StepBar], one per page, in order.
const _stepNames = [
  WizardStrings.stepWelcome,
  WizardStrings.stepAccount,
  WizardStrings.stepLibrary,
  WizardStrings.stepStyle,
  WizardStrings.scan,
];

/// The segmented step bar: one block per step, done and current ones filled,
/// "Step N of 5" at the right, and the step names under the blocks, done ones
/// with a check and the current one bold. A phone has no room for every name,
/// so it says the current one and the next.
class WizardStepBar extends StatelessWidget {
  final int current;

  const WizardStepBar({super.key, required this.current});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final total = _stepNames.length;
    return Semantics(
      label: WizardStrings.stepSemantics(
        current + 1,
        total,
        _stepNames[current],
      ),
      excludeSemantics: true,
      child: !context.hasSideMenuLayout
          ? Column(
              children: [
                UiProgressBar(
                  value: (current + 1) / total,
                  segments: total,
                  height: 8,
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _stepNames[current],
                      style: ui.body.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        current + 1 < total
                            ? WizardStrings.stepOfNext(
                                current + 1,
                                total,
                                _stepNames[current + 1],
                              )
                            : WizardStrings.stepOf(current + 1, total),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                      ),
                    ),
                  ],
                ),
              ],
            )
          : Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              children: [
                UiProgressBar(value: (current + 1) / total, segments: total),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (var i = 0; i < total; i++)
                      Expanded(
                        child: Row(
                          children: [
                            if (i < current) ...[
                              Icon(Icons.check, size: 13, color: ui.text),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Text(
                                _stepNames[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ui.body.copyWith(
                                  fontSize: 13,
                                  fontWeight: i == current
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color: i > current ? ui.muted : ui.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Transform.translate(
            offset: const Offset(0, -4),
            child: Text(
              WizardStrings.stepOf(current + 1, total),
              style: ui.body.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A step's 22px title.
class _StepTitle extends StatelessWidget {
  final String text;
  const _StepTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Text(
      text,
      style: context.hasSideMenuLayout
          ? context.ui.display
          : context.ui.display.copyWith(
              fontSize: 24,
              height: 30 / 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
    ),
  );
}

/// A step's body paragraph.
class _Para extends StatelessWidget {
  final String text;
  const _Para(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: context.ui.body.copyWith(fontSize: 15, height: 23 / 15),
    ),
  );
}

/// Grey 13px note beside or under a control.
class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Text(
      text,
      style: ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted),
    );
  }
}

/// The bold 13px label over a field.
class _FieldLabel extends StatelessWidget {
  final String text;
  final Widget child;
  const _FieldLabel(this.text, {required this.child});

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          text,
          style: context.ui.body.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    ),
  );
}

class _WelcomeStep extends StatelessWidget {
  const _WelcomeStep();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final phone = !context.hasSideMenuLayout;
    final hint = Text(WizardStrings.welcomeRestoreHint, style: ui.body);
    final restore = UiButton(
      icon: phone ? Icons.upload : null,
      label: WizardStrings.restoreFromBackupButton,
      variant: UiButtonVariant.secondary,
      onPressed: () => restoreBackup(context),
    );
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepTitle(WizardStrings.welcomeTitle),
          const _Para(WizardStrings.welcomeBody),
          const _Para(WizardStrings.welcomeSetupCovers),
          SizedBox(height: phone ? 18 : 40),
          Container(
            padding: phone
                ? const EdgeInsets.all(16)
                : const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: phone ? ui.surface : ui.background,
              borderRadius: ui.roundLg,
              border: Border.all(color: ui.hairline),
            ),
            child: phone
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [hint, const SizedBox(height: 12), restore],
                  )
                : Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 10,
                    children: [hint, restore],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Mode, theme and UI scale: the choices that change how every later screen
/// looks. Each writes its setting straight away, like Settings does.
class _StyleStep extends StatelessWidget {
  const _StyleStep();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final phone = !context.hasSideMenuLayout;
    final label = ui.body.copyWith(fontWeight: FontWeight.w600);
    Widget row(String name, Widget control, String note) => Padding(
      padding: EdgeInsets.only(bottom: phone ? 20 : 14),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: label),
                const SizedBox(height: 6),
                control,
                const SizedBox(height: 6),
                _Note(note),
              ],
            )
          : Row(
        children: [
          SizedBox(width: 86, child: Text(name, style: label)),
          control,
          const SizedBox(width: 16),
          Expanded(child: _Note(note)),
        ],
      ),
    );
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepTitle(WizardStrings.styleTitle),
          row(
            WizardStrings.modeLabel,
            AppModeToggle(expand: phone),
            WizardStrings.modeNote,
          ),
          row(
            WizardStrings.uiScaleLabel,
            const UiScaleControl(),
            WizardStrings.uiScaleNote,
          ),
          Text(WizardStrings.themeLabel, style: label),
          const SizedBox(height: 8),
          const ThemePicker(),
        ],
      ),
    );
  }
}

/// A username/key pair that passed the live check, plus the avatar path RA
/// returned for it.
typedef VerifiedCredentials = ({
  String username,
  String apiKey,
  String avatarPath,
});

class _CredentialsStep extends StatefulWidget {
  /// The pair that last passed. Owned by the wizard, not this step: the
  /// wizard discards this step's state when another step shows, so
  /// step-local verification would silently come back as "still verified".
  final VerifiedCredentials? verified;

  /// Fires with the new pair on success, and with null once the typed text
  /// stops matching [verified].
  final ValueChanged<VerifiedCredentials?> onVerifiedChanged;
  final CredentialVerifier verify;

  const _CredentialsStep({
    required this.verified,
    required this.onVerifiedChanged,
    required this.verify,
  });

  @override
  State<_CredentialsStep> createState() => _CredentialsStepState();
}

class _CredentialsStepState extends State<_CredentialsStep> {
  final _usernameCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();

  bool _busy = false;
  String? _error;

  // Verification is derived from the text, never stored here; that is what
  // makes it survive this step being rebuilt.
  bool get _matchesVerified {
    final v = widget.verified;
    return v != null &&
        _usernameCtrl.text.trim() == v.username &&
        _apiKeyCtrl.text.trim() == v.apiKey;
  }

  @override
  void initState() {
    super.initState();
    // Restore the verified pair *before* listening: filling the fields one at
    // a time looks like a mismatch in between, and reporting that would call
    // setState on the wizard mid-build.
    final verified = widget.verified;
    if (verified != null) {
      _usernameCtrl.text = verified.username;
      _apiKeyCtrl.text = verified.apiKey;
    }
    _usernameCtrl.addListener(_onEdited);
    _apiKeyCtrl.addListener(_onEdited);
    if (verified == null) _prefillFromSaved();
  }

  // Editing either field after a successful check means the confirmation on
  // screen no longer describes what is typed, so drop back to unverified.
  void _onEdited() {
    if (widget.verified == null) return;
    if (_matchesVerified) return;
    widget.onVerifiedChanged(null);
  }

  // First visit only: show whatever Settings already had saved. Nothing is
  // treated as verified until the live check passes.
  Future<void> _prefillFromSaved() async {
    final creds = await savedCredentials();
    if (creds == null || !mounted) return;
    setState(() {
      _usernameCtrl.text = creds.$1;
      _apiKeyCtrl.text = creds.$2;
    });
  }

  @override
  void dispose() {
    _usernameCtrl.removeListener(_onEdited);
    _apiKeyCtrl.removeListener(_onEdited);
    _usernameCtrl.dispose();
    _apiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _openKeyPage() async {
    // externalApplication: the key lives behind the user's RA login, which is
    // in their browser, not an in-app webview.
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(kRaApiKeyUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false; // no handler registered for http on this desktop
    }
    if (opened || !mounted) return;
    // Only surface the address when the browser didn't open; otherwise it is
    // noise on a step that already has two fields to fill in.
    await Clipboard.setData(const ClipboardData(text: kRaApiKeyUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ShellStrings.browserOpenFailed(kRaApiKeyUrl)),
        duration: const Duration(seconds: 8),
      ),
    );
  }

  Future<void> _verify() async {
    final username = _usernameCtrl.text.trim();
    final apiKey = _apiKeyCtrl.text.trim();
    if (username.isEmpty || apiKey.isEmpty) {
      setState(() => _error = WizardStrings.credentialsMissing);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final path = await widget.verify(username, apiKey);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(PrefKeys.raUsername, username);
      await saveApiKey(apiKey);
      await prefs.setString(PrefKeys.raAvatarPath, path);
      if (!mounted) return;
      setState(() => _busy = false);
      widget.onVerifiedChanged((
        username: username,
        apiKey: apiKey,
        avatarPath: path,
      ));
    } catch (_) {
      if (!mounted) return;
      // Nothing is saved on failure, so a bad key can't silently break every
      // later fetch.
      setState(() {
        _busy = false;
        _error = WizardStrings.credentialsRejected;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final phone = !context.hasSideMenuLayout;
    final getKey = UiButton(
      icon: Icons.open_in_new,
      label: WizardStrings.getApiKeyButton,
      variant: UiButtonVariant.secondary,
      onPressed: _openKeyPage,
    );
    final username = _FieldLabel(
      WizardStrings.usernameLabel,
      child: UiFocusZoom(
        child: TextField(
          key: const Key('setup-username'),
          controller: _usernameCtrl,
        ),
      ),
    );
    final apiKey = _FieldLabel(
      WizardStrings.apiKeyLabel,
      child: UiFocusZoom(
        child: TextField(
          key: const Key('setup-apikey'),
          controller: _apiKeyCtrl,
          obscureText: true,
        ),
      ),
    );
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepTitle(WizardStrings.accountTitle),
          const _Para(WizardStrings.accountBody),
          const SizedBox(height: 4),
          if (phone) ...[
            getKey,
            const SizedBox(height: 8),
            const _Note(WizardStrings.getApiKeyNote),
          ] else
            Row(
              children: [
                getKey,
                const SizedBox(width: 14),
                const Expanded(child: _Note(WizardStrings.getApiKeyNote)),
              ],
            ),
          const SizedBox(height: 24),
          if (phone) ...[
            username,
            const SizedBox(height: 14),
            apiKey,
          ] else
            Row(
              children: [
                Expanded(child: username),
                const SizedBox(width: 14),
                Expanded(child: apiKey),
              ],
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              UiButton(
                label: _busy
                    ? WizardStrings.checkingButton
                    : WizardStrings.verifyButton,
                variant: UiButtonVariant.secondary,
                onPressed: _busy ? null : _verify,
              ),
              const SizedBox(width: 16),
              if (_error != null)
                Expanded(
                  child: Text(
                    _error!,
                    style: ui.body.copyWith(
                      color: ui.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else if (_matchesVerified) ...[
                Icon(Icons.check, size: 16, color: ui.text),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    WizardStrings.signedInAs(widget.verified!.username),
                    style: ui.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// The artwork other apps have for this library, to tick and import. Silent
/// when there is none; a library without any should not be told so.
class _ArtworkFound extends StatelessWidget {
  final bool looking;
  final List<FrontendImport> found;
  final int? imported;
  final Future<void> Function(Iterable<FrontendImport>) store;
  final ValueChanged<List<FrontendImport>> onImported;

  const _ArtworkFound({
    required this.looking,
    required this.found,
    required this.imported,
    required this.store,
    required this.onImported,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (looking) {
      return Text(
        ArtworkStrings.searching,
        style: ui.body.copyWith(color: ui.muted),
      );
    }
    final done = imported;
    final heading = ui.body.copyWith(fontWeight: FontWeight.w600);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: ui.surfaceAlt,
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.hairline),
      ),
      child: done != null
          ? Row(
              children: [
                Icon(Icons.check, size: 16, color: ui.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(ArtworkStrings.imported(done), style: heading),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(ArtworkStrings.foundTitle, style: heading),
                const SizedBox(height: 2),
                const _Note(ArtworkStrings.explainer),
                const SizedBox(height: 10),
                FoundArtworkList(
                  key: ObjectKey(found),
                  found: found,
                  store: store,
                  onImported: onImported,
                ),
              ],
            ),
    );
  }
}

/// Width of the folder list's checkbox column, shared by the rows and the
/// header above them so the label sits over the controls it names.
const _scanColumnWidth = 40.0;

/// Auto-detect plus every hashable console, name-sorted, for the row dropdowns.
final _consoleItems = <UiDropdownItem<int?>>[
  (value: null, label: WizardStrings.autoDetect),
  ...(ConsoleMap.consoleNames.entries.toList()
        ..sort((a, b) => a.value.compareTo(b.value)))
      .map((e) => (value: e.key as int?, label: e.value)),
];

/// One subfolder row's resolved state. `romCount` is null until its walk lands,
/// and stays null for excluded folders; they are never walked.
typedef _SystemRow = ({
  String name,
  String path,
  int? consoleId,
  int? romCount,
  bool excluded,
});

class _FolderStep extends StatefulWidget {
  /// Called with the chosen root so the shell can unlock Continue.
  final ValueChanged<String?> onFolderChanged;
  final String? initialFolder;
  final ArtworkFinder findArtwork;
  final Future<void> Function(Iterable<FrontendImport>) storeArtwork;

  const _FolderStep({
    required this.onFolderChanged,
    required this.findArtwork,
    required this.storeArtwork,
    this.initialFolder,
  });

  @override
  State<_FolderStep> createState() => _FolderStepState();
}

class _FolderStepState extends State<_FolderStep> {
  String? _root;
  List<_SystemRow> _rows = [];

  // Bumped per load so a slow walk that lost the race can't publish its rows
  // over a newer pick's.
  int _loadGeneration = 0;

  // Every ROM the count walk saw, reused to match scraped data against.
  final _romPaths = <String>{};

  bool _lookingForArtwork = false;
  List<FrontendImport> _artwork = const [];

  /// Games imported from [_artwork], once they are.
  int? _imported;

  @override
  void initState() {
    super.initState();
    // Re-running setup shows the folder already in use.
    _root = widget.initialFolder ?? libraryFolderListenable.value;
    if (_root != null) _loadRows(_root!);
  }

  Future<void> _pick() async {
    final picked = await pickLibraryFolder(context);
    if (picked == null || !mounted) return;
    setState(() => _root = picked);
    await _loadRows(picked);
  }

  // Names and detected consoles land immediately; ROM counts are filled in per
  // folder afterwards so a large library never stalls the list.
  Future<void> _loadRows(String root) async {
    final generation = ++_loadGeneration;
    final ignored = (await ScanSettings.ignoredFolders())
        .map((e) => e.toLowerCase())
        .toSet();
    final dirs = <Directory>[];
    final rootDir = Directory(root);
    if (await rootDir.exists()) {
      await for (final entity in rootDir.list()) {
        if (entity is! Directory) continue;
        // Excluded folders are listed too, greyed out; otherwise excluding one
        // makes it vanish with no way to change your mind.
        dirs.add(entity);
      }
    }
    dirs.sort(
      (a, b) => p
          .basename(a.path)
          .toLowerCase()
          .compareTo(p.basename(b.path).toLowerCase()),
    );

    final rows = <_SystemRow>[];
    for (final dir in dirs) {
      final name = p.basename(dir.path);
      rows.add((
        name: name,
        path: dir.path,
        consoleId: await ScanSettings.consoleIdForFolder(dir.path),
        romCount: null,
        excluded: ignored.contains(name.toLowerCase()),
      ));
    }
    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _rows = rows;
      // A different root means different ROMs and a different scrape.
      _romPaths.clear();
      _artwork = const [];
      _imported = null;
    });
    widget.onFolderChanged(root);
    _countRoms(root, generation);
  }

  Future<void> _countRoms(String root, int generation) async {
    final rows = _rows;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].excluded) continue; // not scanned, so not worth walking
      if (!await _countFolder(i, rows)) return; // list replaced under us
    }
    await _findArtwork(root, generation);
  }

  /// Walks one folder and writes its ROM count back. Returns false when the
  /// row list was replaced mid-walk, so callers can stop.
  Future<bool> _countFolder(int index, List<_SystemRow> rows) async {
    final extensions = await ScanSettings.enabledExtensions();
    final files = await listRomFiles([rows[index].path], extensions);
    _romPaths.addAll(files.map((f) => f.path));
    if (!mounted || !identical(rows, _rows)) return false;
    // Re-read: the user may have corrected this row's console, or excluded it
    // again, while its files were being walked. Writing back the pre-await
    // snapshot would silently revert that.
    final row = _rows[index];
    if (row.excluded) return true;
    setState(() {
      _rows[index] = (
        name: row.name,
        path: row.path,
        consoleId: row.consoleId,
        romCount: files.length,
        excluded: false,
      );
    });
    return true;
  }

  // Every ROM path is known now, and matching needs no more than that, so this
  // does not have to wait for the first RA sweep. What is imported only ever
  // fills gaps RA leaves.
  Future<void> _findArtwork(String root, int generation) async {
    if (_romPaths.isEmpty) return;
    setState(() => _lookingForArtwork = true);
    var found = const <FrontendImport>[];
    try {
      found = await widget.findArtwork(root, Set.of(_romPaths));
    } catch (e) {
      // Artwork is a bonus; a bad file must not derail setup.
      LogService.error('SetupWizard/findArtwork', 'search failed', err: e);
    }
    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _lookingForArtwork = false;
      _artwork = found;
    });
  }

  // Excluding hides a folder from every scan (Settings calls the same list
  // "ignored folders"). Reversible here, so a mis-click costs nothing.
  Future<void> _setExcluded(int index, bool excluded) async {
    final rows = _rows;
    final row = rows[index];
    if (excluded) {
      await ScanSettings.addIgnoredFolder(row.name);
    } else {
      await ScanSettings.removeIgnoredFolder(row.name);
    }
    if (!mounted || !identical(rows, _rows)) return;
    final current = _rows[index];
    setState(() {
      _rows[index] = (
        name: current.name,
        path: current.path,
        consoleId: current.consoleId,
        romCount: excluded ? null : current.romCount,
        excluded: excluded,
      );
    });
    if (excluded) {
      // Drop its files so a later import cannot match against a folder the
      // user just excluded.
      _romPaths.removeWhere((f) => p.isWithin(row.path, f));
      return;
    }
    // Re-including has to walk the folder again: its count was cleared on the
    // way out, and without this the row sits on "counting..." with nothing
    // actually counting.
    await _countFolder(index, rows);
  }

  Future<void> _setConsole(int index, int? consoleId) async {
    final rows = _rows;
    await ScanSettings.setFolderConsoleOverride(rows[index].name, consoleId);
    final resolved = await ScanSettings.consoleIdForFolder(rows[index].path);
    if (!mounted || !identical(rows, _rows)) return;
    // Re-read: this row's ROM count may have landed while the override was
    // being written, and the pre-await snapshot would reset it to "counting…".
    final row = _rows[index];
    setState(() {
      _rows[index] = (
        name: row.name,
        path: row.path,
        consoleId: resolved,
        romCount: row.romCount,
        excluded: row.excluded,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final phone = !context.hasSideMenuLayout;
    final scanned = _rows.where((r) => !r.excluded).length;
    // A phone shows the whole path, however many lines it takes.
    final path = Container(
      constraints: BoxConstraints(
        minHeight: context.controlHeight,
        maxHeight: phone ? double.infinity : context.controlHeight,
      ),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: phone ? 10 : 0),
      decoration: BoxDecoration(
        color: ui.surfaceAlt,
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.hairline),
      ),
      child: Row(
        children: [
          Icon(Icons.folder_outlined, size: 16, color: ui.muted),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _root ?? WizardStrings.noFolderPicked,
              maxLines: phone ? null : 1,
              overflow: phone ? null : TextOverflow.ellipsis,
              style: ui.body.copyWith(
                color: _root == null ? ui.muted : ui.text,
              ),
            ),
          ),
        ],
      ),
    );
    final pick = UiButton(
      label: _root == null
          ? WizardStrings.pickFolderButton
          : WizardStrings.changeFolderButton,
      variant: UiButtonVariant.secondary,
      onPressed: _pick,
    );
    final folders = _rows.isEmpty
        ? Text(
            _root == null
                ? WizardStrings.noFolderPicked
                : WizardStrings.noSubfolders,
            style: ui.body.copyWith(color: ui.muted),
          )
        : _folderList(ui);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _StepTitle(WizardStrings.folderTitle),
        const _Para(WizardStrings.folderBody),
        const SizedBox(height: 4),
        if (phone) ...[
          path,
          const SizedBox(height: 8),
          pick,
        ] else
          Row(
            children: [
              Expanded(child: path),
              const SizedBox(width: 8),
              pick,
            ],
          ),
        if (_lookingForArtwork || _artwork.isNotEmpty) ...[
          const SizedBox(height: 12),
          _ArtworkFound(
            looking: _lookingForArtwork,
            found: _artwork,
            imported: _imported,
            store: widget.storeArtwork,
            onImported: (i) => setState(() => _imported = gamesIn(i)),
          ),
        ],
        const SizedBox(height: 20),
        if (_rows.isNotEmpty) ...[
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: WizardStrings.foldersHeading,
                  style: ui.body.copyWith(fontWeight: FontWeight.w600),
                ),
                const TextSpan(text: '   '),
                TextSpan(
                  text: WizardStrings.foldersSummary(_rows.length, scanned),
                  style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        _stepScrolls ? folders : Expanded(child: folders),
      ],
    );
    return _stepScrolls ? SingleChildScrollView(child: body) : body;
  }

  /// Whether the whole step scrolls: on a phone, and while there is artwork to
  /// tick. The folder list alone would get a sliver.
  bool get _stepScrolls =>
      !context.hasSideMenuLayout || (_artwork.isNotEmpty && _imported == null);

  // The column header scrolls with the rows, so a short window shrinks the
  // list instead of overflowing it.
  Widget _folderList(UiTokens ui) => LayoutBuilder(
    // A fixed console column when there is room; on a phone the dropdown
    // keeps its own width.
    builder: (context, c) => _folderTable(ui, c.maxWidth >= 560 ? 270 : null),
  );

  Widget _folderTable(UiTokens ui, double? consoleWidth) {
    final head = ui.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600);
    final rule = BoxDecoration(
      border: Border(top: BorderSide(color: ui.hairline)),
    );
    return ListView.builder(
      shrinkWrap: _stepScrolls,
      physics: _stepScrolls ? const NeverScrollableScrollPhysics() : null,
      padding: EdgeInsets.zero,
      itemCount: _rows.length + 1,
      itemBuilder: (_, item) {
        // Stated once, so the checkbox column does not have to be guessed at
        // from the control alone.
        if (item == 0) {
          return Container(
            height: 32,
            decoration: rule,
            child: Row(
              children: [
                SizedBox(
                  width: _scanColumnWidth,
                  child: Text(
                    WizardStrings.scan,
                    textAlign: TextAlign.center,
                    style: head,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(child: Text(WizardStrings.folderColumn, style: head)),
                SizedBox(
                  width: consoleWidth,
                  child: Text(WizardStrings.consoleColumn, style: head),
                ),
              ],
            ),
          );
        }
        final i = item - 1;
        final row = _rows[i];
        final count = row.romCount;
        final name = Text(
          row.name,
          style: ui.body.copyWith(
            fontWeight: FontWeight.w600,
            color: row.excluded ? ui.muted : ui.text,
            decoration: row.excluded ? TextDecoration.lineThrough : null,
          ),
          overflow: TextOverflow.ellipsis,
        );
        final status = Text(
          row.excluded
              ? WizardStrings.excludedFolder
              : count == null
              ? WizardStrings.counting
              : WizardStrings.romCount(count),
          style: ui.body.copyWith(color: ui.muted),
        );
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 3.5),
          decoration: rule,
          child: Row(
            children: [
              SizedBox(
                width: _scanColumnWidth,
                child: UiFocusZoom(
                  child: Checkbox(
                    key: Key('exclude-${row.name}'),
                    value: !row.excluded,
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(color: ui.border, width: 1.5),
                    onChanged: (v) => _setExcluded(i, v != true),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                // Name and count side by side; stacked on a phone, where the
                // dropdown leaves too little room for both on one line.
                child: consoleWidth == null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [name, status],
                      )
                    : Row(
                        children: [
                          Flexible(child: name),
                          const SizedBox(width: 9),
                          status,
                        ],
                      ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: consoleWidth,
                child: UiDropdown<int?>(
                  key: Key('console-${row.name}'),
                  value: row.consoleId,
                  items: _consoleItems,
                  enabled: !row.excluded,
                  onChanged: (v) => _setConsole(i, v),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FirstScanStep extends StatelessWidget {
  final String? folder;
  const _FirstScanStep({required this.folder});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepTitle(WizardStrings.readyTitle),
          _Para(WizardStrings.readyBody(folder)),
          _Para(
            context.hasSideMenuLayout
                ? WizardStrings.readyDuration
                : WizardStrings.readyDurationPhone,
          ),
        ],
      ),
    );
  }
}
