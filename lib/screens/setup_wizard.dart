import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../services/log_service.dart';
import '../services/console_map.dart';
import '../services/credentials.dart';
import '../services/emulator_finder.dart';
import '../services/emulator_store.dart';
import '../services/library_folders.dart';
import '../services/pref_keys.dart';
import '../services/rom_file_lister.dart';
import '../services/scan_settings.dart';
import '../services/scraper/artwork_download.dart';
import '../services/scraper/frontend_import.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import '../widgets/found_artwork_list.dart';
import '../widgets/app_mode_toggle.dart';
import '../widgets/found_emulators_list.dart';
import '../widgets/phone_header.dart';
import '../widgets/pick_emulator.dart';
import '../widgets/screenscraper_account.dart';
import '../widgets/library_folder_list.dart';
import '../widgets/restore_backup.dart';
import '../widgets/theme_picker.dart';
import '../widgets/ui_scale_control.dart';
import '../widgets/ui/ui_button.dart';
import '../widgets/ui/ui_check_row.dart';
import '../widgets/ui/ui_dropdown.dart';
import '../widgets/ui/ui_progress_bar.dart';
import 'home_screen.dart';
import '../widgets/ra_account.dart';
import '../widgets/ra_image.dart';
import '../widgets/ui/ui_focusable.dart';

/// Finds what other apps on this device have for [romPaths] under [roots].
typedef ArtworkFinder = Future<List<FrontendImport>> Function(
  List<String> roots,
  Set<String> romPaths,
);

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
  final CredentialVerifier verifyCredentials;

  /// Injectable for tests: opens straight on a given step.
  final int initialStep;

  /// Injectable for tests; default to the real search and store.
  final ArtworkFinder findArtwork;
  final Future<void> Function(Iterable<FrontendImport>) storeArtwork;

  /// Injectable for tests; default to this device and the app's own downloads.
  final Future<List<EmulatorOffer>> Function() findEmulators;
  final Future<String?> Function(BuildContext) pickFolder;
  final ArtworkDownloads? downloads;

  const SetupWizard({
    super.key,
    this.verifyCredentials = verifyWithRa,
    this.initialStep = 0,
    this.findArtwork = findFrontendImports,
    this.storeArtwork = storeImports,
    this.findEmulators = installedEmulatorOffers,
    this.pickFolder = pickEmulatorFolder,
    this.downloads,
  });

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  late int _step = widget.initialStep;
  late final _downloads = widget.downloads ?? ArtworkDownloads.instance;
  bool _hasAccount = false;
  bool _finishing = false;

  /// What is ticked on the emulators step. Continue adds them.
  List<EmulatorOffer> _emulators = const [];
  bool _adding = false;

  static final _lastStep = _stepNames.length - 1;

  @override
  void initState() {
    super.initState();
    raAvatarListenable.addListener(_loadAccount); // signing in or out
    _loadAccount();
  }

  @override
  void dispose() {
    raAvatarListenable.removeListener(_loadAccount);
    super.dispose();
  }

  Future<void> _loadAccount() async {
    final saved = await savedCredentials();
    if (mounted) setState(() => _hasAccount = saved != null);
  }

  // The library needs a folder; there is nothing to scan without one.
  bool get _canContinue => switch (_step) {
    2 => libraryFoldersListenable.value.isNotEmpty,
    _ => !_adding,
  };

  bool get _withoutAccount => _step == 1 && !_hasAccount;

  String get _continueLabel => _withoutAccount
      ? WizardStrings.continueWithoutAccount
      : _step == 3 && _emulators.isNotEmpty
      ? WizardStrings.addAndContinue(_emulators.length)
      : WizardStrings.continueButton;

  Future<void> _next() async {
    if (_step >= _lastStep || _adding) return;
    if (_step == 3) {
      setState(() => _adding = true);
      // One at a time: the store rewrites its whole list on every change.
      for (final offer in _emulators) {
        await offer.accept();
      }
      // Settings would otherwise add the ones left out here by itself.
      if (Platform.isAndroid) await EmulatorStore.takeAndroidSweep();
      if (!mounted) return;
    }
    _goTo(_step + 1);
  }

  void _back() {
    if (_step > 0 && !_adding) _goTo(_step - 1);
  }

  void _goTo(int step) => setState(() {
    _step = step;
    _emulators = const [];
    _adding = false;
  });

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
    1 => _AccountsStep(
      verify: widget.verifyCredentials,
      downloads: _downloads,
    ),
    2 => _FolderStep(
      findArtwork: widget.findArtwork,
      storeArtwork: widget.storeArtwork,
      onFoldersChanged: () => setState(() {}),
    ),
    3 => _EmulatorsStep(
      find: widget.findEmulators,
      pickFolder: widget.pickFolder,
      onTicked: (ticked) => setState(() => _emulators = ticked),
    ),
    4 => const _StyleStep(),
    _ => _FirstScanStep(
      hasAccount: _hasAccount,
      canDownload: _downloads.hasSite,
    ),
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
      // Its own messenger: this page covers the app's, which would show
      // messages behind it.
      child: ScaffoldMessenger(
        child: Scaffold(
          backgroundColor: ui.background,
          body: Column(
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
            ],
          ),
          bottomNavigationBar: SafeArea(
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
                            _continueLabel,
                            _canContinue ? _next : null,
                            primary: !_withoutAccount,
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
        ),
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
                      label: _continueLabel,
                      variant: _withoutAccount
                          ? UiButtonVariant.secondary
                          : UiButtonVariant.primary,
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
  WizardStrings.stepAccounts,
  WizardStrings.stepLibrary,
  WizardStrings.stepEmulators,
  WizardStrings.stepStyle,
  WizardStrings.scan,
];

/// The segmented step bar: one block per step, done and current ones filled,
/// "Step N of 6" at the right, and the step names under the blocks, done ones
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
                      UiProgressBar(
                        value: (current + 1) / total,
                        segments: total,
                      ),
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

/// Both accounts, as in Settings. Neither is needed to go on.
class _AccountsStep extends StatelessWidget {
  final CredentialVerifier verify;
  final ArtworkDownloads downloads;

  const _AccountsStep({required this.verify, required this.downloads});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _StepTitle(WizardStrings.accountsTitle),
        const _Para(WizardStrings.accountsBody),
        const SizedBox(height: 8),
        RaAccount(verify: verify),
        ScreenScraperAccount(site: downloads.screenScraper),
      ],
    ),
  );
}

/// The emulators on this device, ticked and ready for Continue to add. The
/// first copy of each kind starts ticked; the rest are there to choose.
class _EmulatorsStep extends StatefulWidget {
  final Future<List<EmulatorOffer>> Function() find;
  final Future<String?> Function(BuildContext) pickFolder;
  final ValueChanged<List<EmulatorOffer>> onTicked;

  const _EmulatorsStep({
    required this.find,
    required this.pickFolder,
    required this.onTicked,
  });

  @override
  State<_EmulatorsStep> createState() => _EmulatorsStepState();
}

class _EmulatorsStepState extends State<_EmulatorsStep> {
  List<Emulator> _added = const [];
  List<EmulatorOffer> _offers = const [];
  final _ticked = <EmulatorOffer>{};
  bool _searching = false;

  /// What a search that turned up nothing new has to say.
  String? _nothing;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    await _loadAdded();
    // No usual places to search on macOS, see [installedEmulatorPlaces].
    if (!mounted || Platform.isMacOS) return;
    await _search(
      widget.find,
      Platform.isAndroid
          ? SettingsStrings.noNewEmulatorApps
          : SettingsStrings.noNewEmulatorsInstalled,
    );
  }

  Future<void> _loadAdded() async {
    final added = await EmulatorStore.emulators();
    if (mounted) setState(() => _added = added);
  }

  Future<void> _search(
    Future<List<EmulatorOffer>> Function() find,
    String nothing,
  ) async {
    setState(() {
      _searching = true;
      _nothing = null;
    });
    var found = const <EmulatorOffer>[];
    try {
      found = await find();
    } catch (e) {
      LogService.error('SetupWizard/findEmulators', 'search failed', err: e);
    }
    if (!mounted) return;
    final listed = {for (final o in _offers) o.found.exePath};
    final fresh = [
      for (final o in found)
        if (!listed.contains(o.found.exePath)) o,
    ];
    // One of a kind is enough to start with, and a moved one gets one new home.
    final have = {
      for (final e in _added) e.kindId,
      for (final o in _ticked) o.moved?.id ?? o.found.kindId,
    };
    setState(() {
      _searching = false;
      _nothing = fresh.isEmpty ? nothing : null;
      _offers = [..._offers, ...fresh];
      _ticked.addAll([
        for (final o in fresh)
          if (have.add(o.moved?.id ?? o.found.kindId)) o,
      ]);
    });
    _report();
  }

  void _report() => widget.onTicked([
    for (final o in _offers)
      if (_ticked.contains(o)) o,
  ]);

  Future<void> _searchFolder() async {
    final folder = await widget.pickFolder(context);
    if (folder == null || !mounted) return;
    await _search(
      () async => offersFor(
        await findEmulators(Directory(folder)),
        await EmulatorStore.emulators(),
      ),
      SettingsStrings.noNewEmulatorsInFolder,
    );
  }

  Future<void> _addByHand() async {
    final emulator = await pickNewEmulator(context);
    if (emulator == null) return;
    await EmulatorStore.addEmulator(emulator);
    await _loadAdded();
    if (!mounted) return;
    setState(() {
      _nothing = null;
      _offers = [
        for (final o in _offers)
          if (o.found.exePath != emulator.exePath) o,
      ];
    });
    _report();
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final bold = ui.body.copyWith(fontWeight: FontWeight.w600);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Text(text, style: bold),
    );
    Widget line(Widget child) => Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: child,
    );
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepTitle(WizardStrings.emulatorsTitle),
          const _Para(WizardStrings.emulatorsBody),
          if (_offers.isNotEmpty) ...[
            heading(WizardStrings.emulatorsFound),
            const _Note(WizardStrings.emulatorsTick),
            const SizedBox(height: 8),
            for (final o in _offers)
              line(
                UiCheckRow(
                  value: _ticked.contains(o),
                  title: o.moved?.name ?? o.name,
                  titleStyle: bold,
                  subtitle: foundDetail(o),
                  onChanged: (on) {
                    setState(() => on ? _ticked.add(o) : _ticked.remove(o));
                    _report();
                  },
                ),
              ),
          ],
          if (_searching || _nothing != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                _searching ? WizardStrings.emulatorsSearching : _nothing!,
                style: ui.body.copyWith(color: ui.muted),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!Platform.isAndroid)
                UiButton(
                  icon: Icons.folder_outlined,
                  label: SettingsStrings.scanEmulatorFolder,
                  tooltip: SettingsStrings.scanEmulatorFolderHelp,
                  variant: UiButtonVariant.secondary,
                  onPressed: _searching ? null : _searchFolder,
                ),
              UiButton(
                icon: Icons.add,
                label: Platform.isAndroid
                    ? SettingsStrings.addEmulatorApp
                    : SettingsStrings.addEmulatorExe,
                tooltip: Platform.isAndroid
                    ? null
                    : SettingsStrings.addEmulatorExeHelp,
                variant: UiButtonVariant.secondary,
                onPressed: _searching ? null : _addByHand,
              ),
            ],
          ),
          if (_added.isNotEmpty) ...[
            const SizedBox(height: 10),
            heading(WizardStrings.emulatorsAdded),
            Text(
              [for (final e in _added) e.name].join(CommonStrings.listSep),
              style: ui.body,
            ),
          ],
          const SizedBox(height: 16),
          const _Note(WizardStrings.emulatorsNote),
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
  /// Called when a folder came or went, so the shell can unlock Continue.
  final VoidCallback onFoldersChanged;
  final ArtworkFinder findArtwork;
  final Future<void> Function(Iterable<FrontendImport>) storeArtwork;

  const _FolderStep({
    required this.onFoldersChanged,
    required this.findArtwork,
    required this.storeArtwork,
  });

  @override
  State<_FolderStep> createState() => _FolderStepState();
}

class _FolderStepState extends State<_FolderStep> {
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
    // Re-running setup shows the folders already in use.
    libraryFoldersListenable.addListener(_onFolders);
    _loadRows();
  }

  @override
  void dispose() {
    libraryFoldersListenable.removeListener(_onFolders);
    super.dispose();
  }

  void _onFolders() {
    widget.onFoldersChanged();
    _loadRows();
  }

  // Names and detected consoles land immediately; ROM counts are filled in per
  // folder afterwards so a large library never stalls the list.
  Future<void> _loadRows() async {
    final generation = ++_loadGeneration;
    final ignored = (await ScanSettings.ignoredFolders())
        .map((e) => e.toLowerCase())
        .toSet();
    final dirs = <Directory>[];
    final roots = libraryFoldersListenable.value;
    for (final root in roots) {
      try {
        await for (final entity in Directory(root).list()) {
          if (entity is! Directory) continue;
          // Excluded folders are listed too, greyed out; otherwise excluding
          // one makes it vanish with no way to change your mind.
          dirs.add(entity);
        }
      } on FileSystemException {
        // The list above the rows says it can't be found.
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
    _countRoms(roots, generation);
  }

  Future<void> _countRoms(List<String> roots, int generation) async {
    final rows = _rows;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].excluded) continue; // not scanned, so not worth walking
      if (!await _countFolder(i, rows)) return; // list replaced under us
    }
    await _findArtwork(roots, generation);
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
  Future<void> _findArtwork(List<String> roots, int generation) async {
    if (_romPaths.isEmpty) return;
    setState(() => _lookingForArtwork = true);
    var found = const <FrontendImport>[];
    try {
      found = await widget.findArtwork(roots, Set.of(_romPaths));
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

  // Both settings go by folder name, so they take in the folders of that name
  // in every library folder.
  List<int> _sameName(_SystemRow row) => [
    for (var i = 0; i < _rows.length; i++)
      if (_rows[i].name.toLowerCase() == row.name.toLowerCase()) i,
  ];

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
    final same = _sameName(row);
    setState(() {
      for (final i in same) {
        final current = rows[i];
        rows[i] = (
          name: current.name,
          path: current.path,
          consoleId: current.consoleId,
          romCount: excluded ? null : current.romCount,
          excluded: excluded,
        );
      }
    });
    for (final i in same) {
      if (excluded) {
        // Drop its files so a later import cannot match against a folder the
        // user just excluded.
        _romPaths.removeWhere((f) => p.isWithin(rows[i].path, f));
      } else if (!await _countFolder(i, rows)) {
        // Re-including has to walk the folder again: its count was cleared on
        // the way out, and without this the row sits on "counting..." with
        // nothing actually counting.
        return;
      }
    }
  }

  Future<void> _setConsole(int index, int? consoleId) async {
    final rows = _rows;
    await ScanSettings.setFolderConsoleOverride(rows[index].name, consoleId);
    final resolved = await ScanSettings.consoleIdForFolder(rows[index].path);
    if (!mounted || !identical(rows, _rows)) return;
    // Re-read: a row's ROM count may have landed while the override was being
    // written, and the pre-await snapshot would reset it to "counting…".
    setState(() {
      for (final i in _sameName(rows[index])) {
        final row = rows[i];
        rows[i] = (
          name: row.name,
          path: row.path,
          consoleId: resolved,
          romCount: row.romCount,
          excluded: row.excluded,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final scanned = _rows.where((r) => !r.excluded).length;
    final folders = _rows.isEmpty
        ? Text(
            // The list above already says there is no folder.
            libraryFoldersListenable.value.isEmpty
                ? ''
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
        const LibraryFolderList(),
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

  /// Whether the whole step scrolls: on a phone, with several library folders,
  /// and while there is artwork to tick. The system list would get a sliver.
  bool get _stepScrolls =>
      !context.hasSideMenuLayout ||
      libraryFoldersListenable.value.length > 1 ||
      (_artwork.isNotEmpty && _imported == null);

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
        // Two systems of one name: say where each is, in full.
        final twin = _sameName(row).length > 1;
        final name = Text(
          twin
              ? WizardStrings.folderIn(row.name, p.dirname(row.path))
              : row.name,
          style: ui.body.copyWith(
            fontWeight: FontWeight.w600,
            color: row.excluded ? ui.muted : ui.text,
            decoration: row.excluded ? TextDecoration.lineThrough : null,
          ),
          overflow: twin ? null : TextOverflow.ellipsis,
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
  final bool hasAccount;

  /// Whether RARM has a site to look covers up on.
  final bool canDownload;

  const _FirstScanStep({required this.hasAccount, required this.canDownload});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepTitle(WizardStrings.readyTitle),
          _Para(
            hasAccount
                ? WizardStrings.readyBody(libraryFoldersListenable.value)
                : WizardStrings.readyWithoutAccount(
                    libraryFoldersListenable.value,
                  ),
          ),
          _Para(
            context.hasSideMenuLayout
                ? WizardStrings.readyDuration
                : WizardStrings.readyDurationPhone,
          ),
          if (canDownload) const _Para(WizardStrings.readyCovers),
        ],
      ),
    );
  }
}
