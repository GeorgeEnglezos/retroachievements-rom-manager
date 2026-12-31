import 'dart:async';
import 'dart:ui' show PathMetric;

import '../widgets/artwork_import_section.dart';
import '../widgets/save_file_as.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/ui_tokens.dart';
import '../services/app_mode.dart';
import '../services/app_theme.dart';
import '../services/play_view.dart';
import '../services/backup_service.dart';
import '../services/credentials.dart';
import '../services/data_wipe.dart';
import '../services/display_name.dart';
import '../services/library.dart';
import '../services/log_service.dart';
import '../services/pref_keys.dart';
import '../services/library_folder.dart';
import '../strings.dart';
import '../widgets/clear_data_dialog.dart';
import '../widgets/app_mode_toggle.dart';
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/pick_library_folder.dart';
import '../widgets/restore_backup.dart';
import '../widgets/theme_picker.dart';
import '../services/scan_settings.dart';
import '../services/settings_bus.dart';
import '../services/rom_tap.dart';
import '../widgets/system_settings_section.dart';
import '../widgets/ui/ui_card.dart';
import '../widgets/ui/ui_segmented.dart';
import '../widgets/ui/ui_switch.dart';
import '../widgets/ui_scale_control.dart';
import 'setup_wizard.dart';

class SettingsScreen extends StatefulWidget {
  // Injectable for tests; defaults to the shared library store.
  final Library? library;

  const SettingsScreen({super.key, this.library});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _usernameCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  final _extensionsCtrl = TextEditingController();
  final _ignoredCtrl = TextEditingController();
  final _excludedCtrl = TextEditingController();

  // The key goes to encrypted platform storage, so it is committed once when
  // the field is done rather than on every keystroke. On Linux a per-keystroke
  // write can prompt for a keyring unlock each time.
  final _apiKeyFocus = FocusNode();

  String _version = '';

  /// 0 is General, 1 is Systems.
  int _tab = 0;

  /// Systems and games in the library, for the folder card. Null until
  /// loaded, and when the library cannot be read.
  ({int systems, int games})? _counts;
  Timer? _countsDebounce;
  late final _countsChanged =
      Listenable.merge([widget.library ?? Library.instance, settingsChanged]);

  @override
  void initState() {
    super.initState();
    libraryFolderListenable.addListener(_load);
    _countsChanged.addListener(_scheduleCounts);
    _apiKeyFocus.addListener(_commitApiKeyOnBlur);
    _load();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(
          () => _version = SettingsStrings.version(
            info.version,
            info.buildNumber,
          ),
        );
      }
    } catch (_) {
      // No platform plugin under tests, leave the label blank.
    }
  }

  @override
  void dispose() {
    libraryFolderListenable.removeListener(_load);
    _countsChanged.removeListener(_scheduleCounts);
    _countsDebounce?.cancel();
    _apiKeyFocus.removeListener(_commitApiKeyOnBlur);
    _apiKeyFocus.dispose();
    _usernameCtrl.dispose();
    _apiKeyCtrl.dispose();
    _extensionsCtrl.dispose();
    _ignoredCtrl.dispose();
    _excludedCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final extensions = await ScanSettings.enabledExtensionsText();
    final ignored = await ScanSettings.ignoredFoldersText();
    final excluded = await ScanSettings.excludedFilesText();
    final apiKey = await readApiKey();

    if (!mounted) return;
    setState(() {
      _usernameCtrl.text = prefs.getString(PrefKeys.raUsername) ?? '';
      _apiKeyCtrl.text = apiKey;
      _extensionsCtrl.text = extensions;
      _ignoredCtrl.text = ignored;
      _excludedCtrl.text = excluded;
    });
    _loadCounts();
  }

  // The shell keeps this screen mounted, so a scan has to reach it. It saves
  // once per system in a burst; coalesce.
  void _scheduleCounts() {
    _countsDebounce?.cancel();
    _countsDebounce = Timer(const Duration(milliseconds: 300), _loadCounts);
  }

  Future<void> _loadCounts() async {
    try {
      final summaries = await (widget.library ?? Library.instance).summaries();
      if (!mounted) return;
      setState(
        () => _counts = (
          systems: summaries.length,
          games: summaries.fold(0, (sum, s) => sum + s.titles),
        ),
      );
    } catch (e) {
      // The counts are a nicety; the card reads fine without them.
      LogService.error('Settings/counts', 'library read failed', err: e);
    }
  }

  // Sections persist immediately; there is no batched Save step.
  Future<void> _setStringPref(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
    publishSettingsChange();
  }

  void _commitApiKeyOnBlur() {
    if (!_apiKeyFocus.hasFocus) {
      saveApiKey(_apiKeyCtrl.text.trim()).then((_) => publishSettingsChange());
    }
  }

  Future<void> _clearData() async {
    final targets = await showClearDataDialog(context);
    if (targets == null || targets.isEmpty || !mounted) return;
    try {
      await DataWipe(library: widget.library).clear(targets);
      _toast(
        SettingsStrings.dataDeleted(targets.length, ClearTarget.values.length),
      );
    } catch (e) {
      LogService.error('Settings/clearData', 'wipe failed', err: e);
      _toast(SettingsStrings.deleteDataFailed);
    }
  }

  Future<void> _backup() async {
    try {
      final path = await saveFileAs(
        dialogTitle: SettingsStrings.backupDialogTitle,
        fileName: SettingsStrings.backupFileName(DateTime.now()),
        write: (file) {
          _toast(SettingsStrings.backupStarted);
          return const BackupService().create(file.path);
        },
      );
      if (path == null) return; // cancelled
      _toast(SettingsStrings.backupSaved(path));
    } catch (e) {
      LogService.error('Settings/backup', 'backup failed', err: e);
      _toast(SettingsStrings.backupFailed);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _resetExtensions() {
    final defaults = kDefaultRomExtensions.join(', ');
    _extensionsCtrl.text = defaults;
    ScanSettings.setEnabledExtensions(defaults);
  }

  // The phone form: one column, full-width controls, thumb-sized rows.
  bool get _phone => !context.hasSideMenuLayout;

  Widget _accountSection() {
    final username = _Field(
      label: SettingsStrings.usernameLabel,
      child: UiFocusZoom(
        child: TextField(
          controller: _usernameCtrl,
          onChanged: (v) => _setStringPref(PrefKeys.raUsername, v.trim()),
        ),
      ),
    );
    final apiKey = _Field(
      label: SettingsStrings.apiKeyLabel,
      child: UiFocusZoom(
        child: TextField(
          key: const Key('settings-apikey'),
          controller: _apiKeyCtrl,
          focusNode: _apiKeyFocus,
          obscureText: true,
          onEditingComplete: () => saveApiKey(
            _apiKeyCtrl.text.trim(),
          ).then((_) => publishSettingsChange()),
        ),
      ),
    );
    return _Section(
      title: SettingsStrings.accountTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_phone) ...[
            username,
            const SizedBox(height: 14),
            apiKey,
            const _Help(SettingsStrings.accountHelpPhone, top: 6),
          ] else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: username),
                const SizedBox(width: 14),
                Expanded(child: apiKey),
              ],
            ),
            const _Help(SettingsStrings.accountHelp, top: 8),
          ],
        ],
      ),
    );
  }

  Widget _libraryFolderSection() {
    final ui = context.ui;
    final phone = _phone;
    return ValueListenableBuilder<String?>(
      valueListenable: libraryFolderListenable,
      builder: (context, folder, _) {
        final counts = _counts;
        // A phone shows the whole path, however many lines it takes.
        final path = Container(
          constraints: BoxConstraints(
            minHeight: context.controlHeight,
            maxHeight: phone ? double.infinity : context.controlHeight,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: phone ? 10 : 0,
          ),
          decoration: BoxDecoration(
            color: phone ? ui.surface : ui.background,
            borderRadius: ui.roundMd,
            border: Border.all(color: phone ? ui.border : ui.hairline),
          ),
          child: Row(
            children: [
              Icon(
                Icons.folder_outlined,
                size: phone ? 18 : 16,
                color: ui.muted,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  folder ?? WizardStrings.noFolderPicked,
                  maxLines: phone ? null : 1,
                  overflow: phone ? null : TextOverflow.ellipsis,
                  style: ui.body.copyWith(
                    fontWeight: phone ? FontWeight.w400 : FontWeight.w500,
                    color: folder == null ? ui.muted : ui.text,
                  ),
                ),
              ),
            ],
          ),
        );
        final change = UiFocusZoom(
          child: OutlinedButton(
            onPressed: () => pickLibraryFolder(context),
            child: Text(
              folder == null
                  ? SettingsStrings.pickFolderButton
                  : SettingsStrings.changeFolderButton,
            ),
          ),
        );
        return _Section(
          title: SettingsStrings.libraryFolderTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (phone) ...[
                path,
                const SizedBox(height: 8),
                change,
              ] else
                Row(
                  children: [
                    Expanded(child: path),
                    const SizedBox(width: 8),
                    change,
                  ],
                ),
              _Help(
                counts == null || folder == null
                    ? SettingsStrings.libraryFolderHelp
                    : SettingsStrings.libraryFolderHelpWithCounts(
                        counts.systems,
                        counts.games,
                      ),
                top: 8,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _scanFiltersSection() {
    final ui = context.ui;
    return _Section(
      title: SettingsStrings.scanFiltersTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Full width, so Reset sits at the row's end, clear of the info icon
          // (a phone wraps it under the label).
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 4,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _Label(SettingsStrings.extensionsLabel),
                    if (!_phone) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: SettingsStrings.scanFiltersHelp,
                        child: Icon(
                          Icons.info_outline,
                          size: 16,
                          color: ui.muted,
                        ),
                      ),
                    ],
                  ],
                ),
                Tooltip(
                  message: SettingsStrings.resetExtensionsTooltip,
                  child: UiFocusZoom(
                    child: InkWell(
                      onTap: _resetExtensions,
                      // Padded to a thumb's height on a phone.
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: _phone ? 13 : 0,
                        ),
                        child: Text(
                          SettingsStrings.resetExtensionsButton,
                          style: ui.body.copyWith(
                            fontSize: 13,
                            fontWeight: _phone
                                ? FontWeight.w400
                                : FontWeight.w600,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: _phone ? 0 : 6),
          UiFocusZoom(
            child: TextField(
              controller: _extensionsCtrl,
              decoration: const InputDecoration(
                hintText: SettingsStrings.extensionsHint,
              ),
              style: TextStyle(fontSize: _phone ? 14 : 13),
              minLines: 3,
              maxLines: 5,
              onChanged: (v) => ScanSettings.setEnabledExtensions(v),
            ),
          ),
          const SizedBox(height: 14),
          _Field(
            label: SettingsStrings.ignoredFoldersLabel,
            child: UiFocusZoom(
              child: TextField(
                controller: _ignoredCtrl,
                decoration: const InputDecoration(
                  hintText: SettingsStrings.ignoredFoldersHint,
                ),
                minLines: 1,
                maxLines: 2,
                onChanged: (v) => ScanSettings.setIgnoredFolders(v),
              ),
            ),
          ),
          const _Help(SettingsStrings.ignoredFoldersHelp, top: 6),
          const SizedBox(height: 14),
          _Field(
            label: SettingsStrings.excludedFilesLabel,
            child: UiFocusZoom(
              child: TextField(
                controller: _excludedCtrl,
                decoration: InputDecoration(
                  hintText: _phone
                      ? SettingsStrings.excludedFilesHintPhone
                      : SettingsStrings.excludedFilesHint,
                ),
                style: TextStyle(fontSize: _phone ? 14 : 13),
                minLines: _phone ? 2 : 3,
                maxLines: 6,
                onChanged: (v) => ScanSettings.setExcludedFilesFromText(v),
              ),
            ),
          ),
          const _Help(SettingsStrings.excludedFilesHelp, top: 6),
        ],
      ),
    );
  }

  Widget _displaySection() {
    return _Section(
      title: SettingsStrings.displayTitle,
      child: Column(
        children: [
          ValueListenableBuilder<NameMode>(
            valueListenable: nameModeListenable,
            builder: (context, mode, _) => _SettingRow(
              title: SettingsStrings.fullSystemNamesSwitch,
              subtitle: _phone
                  ? SettingsStrings.displayHelpPhone
                  : SettingsStrings.displayHelp,
              first: true,
              trailing: UiSwitch(
                value: mode == NameMode.systemName,
                onChanged: (on) => nameModeListenable.save(
                  on ? NameMode.systemName : NameMode.folderName,
                ),
              ),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: combineSystemsListenable,
            builder: (context, on, _) => _SettingRow(
              title: SettingsStrings.combineSystemsSwitch,
              subtitle: _phone
                  ? SettingsStrings.combineSystemsHelpPhone
                  : SettingsStrings.combineSystemsHelp,
              trailing: UiSwitch(value: on, onChanged: saveCombineSystems),
            ),
          ),
          _SettingRow(
            title: SettingsStrings.uiScaleTitle,
            subtitle: _phone
                ? SettingsStrings.uiScaleHelpPhone
                : SettingsStrings.uiScaleHelp,
            trailing: const UiScaleControl(),
          ),
        ],
      ),
    );
  }

  Widget _modeSection() {
    return _Section(
      title: SettingsStrings.modeTitle,
      child: ValueListenableBuilder<AppMode>(
        valueListenable: appModeListenable,
        builder: (context, mode, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppModeToggle(expand: _phone),
            _Help(
              _phone
                  ? AppearanceStrings.modeHelpPhone
                  : AppearanceStrings.modeHelp,
              top: 8,
            ),
            SizedBox(height: _phone ? 12 : 14),
            // Always on show, so Cleaning users know the options exist; the
            // switches only take effect, and only move, in Kiosk.
            SizedBox(
              width: double.infinity,
              child: _kioskListings(enabled: mode == AppMode.gaming),
            ),
          ],
        ),
      ),
    );
  }

  Widget _romTapSection() {
    return _Section(
      title: _phone
          ? SettingsStrings.romTapTitlePhone
          : SettingsStrings.romTapTitle,
      child: ValueListenableBuilder<RomTapAction>(
        valueListenable: romTapListenable,
        builder: (context, action, _) => _Beside(
          children: [
            UiSegmented<RomTapAction>(
              value: action,
              expand: _phone,
              segments: const [
                (
                  value: RomTapAction.detail,
                  label: SettingsStrings.romTapDetail,
                  icon: null,
                ),
                (
                  value: RomTapAction.play,
                  label: SettingsStrings.romTapPlay,
                  icon: null,
                ),
              ],
              onChanged: romTapListenable.save,
            ),
            _Help(
              _phone
                  ? SettingsStrings.romTapHelpPhone
                  : SettingsStrings.romTapHelp,
            ),
          ],
        ),
      ),
    );
  }

  Widget _kioskListings({required bool enabled}) {
    final ui = context.ui;
    final phone = _phone;
    return ValueListenableBuilder<PlayView>(
      valueListenable: playViewListenable,
      builder: (context, v, _) {
        // One switch bound to a single PlayView flag.
        Widget toggle(
          String title,
          bool value,
          PlayView Function(bool) update, {
          String? help,
        }) => _KioskRow(
          title: title,
          help: help,
          trailing: UiSwitch(
            value: value,
            onChanged: enabled ? (on) => savePlayView(update(on)) : null,
          ),
        );
        final layout = UiSegmented<PlayLayout>(
          value: v.layout,
          enabled: enabled,
          expand: phone,
          segments: [
            (
              value: PlayLayout.follow,
              label: phone
                  ? SettingsStrings.layoutFollowPhone
                  : SettingsStrings.layoutFollow,
              icon: null,
            ),
            (
              value: PlayLayout.list,
              label: SettingsStrings.layoutList,
              icon: null,
            ),
            (
              value: PlayLayout.grid,
              label: SettingsStrings.layoutGrid,
              icon: null,
            ),
          ],
          onChanged: (l) => savePlayView(v.copyWith(layout: l)),
        );
        // Full width, rows stretched, so every switch lines up at the right.
        return CustomPaint(
          painter: _DashedBorder(color: ui.border, radius: ui.radius),
          child: Padding(
            padding: phone
                ? const EdgeInsets.all(12)
                : const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(
                        text: SettingsStrings.kioskListingsTitle,
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const TextSpan(text: '   '),
                      TextSpan(
                        text: phone
                            ? SettingsStrings.kioskListingsHelpPhone
                            : SettingsStrings.kioskListingsHelp,
                        style: TextStyle(color: ui.muted),
                      ),
                    ],
                  ),
                  style: ui.body.copyWith(fontSize: 13, height: 18 / 13),
                ),
                const SizedBox(height: 4),
                toggle(
                  SettingsStrings.achievementCountSwitch,
                  v.achievementCount,
                  (on) => v.copyWith(achievementCount: on),
                  help: SettingsStrings.achievementCountHelp,
                ),
                toggle(
                  SettingsStrings.hotBadgeSwitch,
                  v.hot,
                  (on) => v.copyWith(hot: on),
                ),
                toggle(
                  SettingsStrings.noAchievementsBadgeSwitch,
                  v.noAchievements,
                  (on) => v.copyWith(noAchievements: on),
                ),
                toggle(
                  SettingsStrings.fileTagsSwitch,
                  v.fileTags,
                  (on) => v.copyWith(fileTags: on),
                  help: SettingsStrings.fileTagsHelp,
                ),
                if (phone) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 6),
                    child: Text(SettingsStrings.layoutLabel, style: ui.body),
                  ),
                  layout,
                ] else
                  _KioskRow(
                    title: SettingsStrings.layoutLabel,
                    trailing: layout,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _themeSection() {
    return _Section(
      title: SettingsStrings.themeTitle,
      // Dreamcast is appThemeListenable's fallback in app_theme.dart.
      note: _phone
          ? SettingsStrings.themeCount(AppTheme.values.length)
          : SettingsStrings.themeNote(
              AppTheme.values.length,
              AppTheme.dreamcast.label,
            ),
      child: const ThemePicker(),
    );
  }

  Widget _dataSection() {
    final ui = context.ui;
    final items = <Widget>[
      _DataAction(
        icon: Icons.download,
        label: SettingsStrings.backupButton,
        description: SettingsStrings.backupTooltip,
        onPressed: _backup,
      ),
      _DataAction(
        icon: Icons.upload,
        label: SettingsStrings.restoreButton,
        description: SettingsStrings.restoreTooltip,
        onPressed: () => restoreBackup(context),
      ),
      _DataAction(
        icon: Icons.delete_outline,
        label: SettingsStrings.deleteDataButton,
        description: SettingsStrings.deleteDataTooltip,
        color: ui.danger,
        onPressed: _clearData,
      ),
      _DataAction(
        icon: Icons.auto_fix_high,
        label: SettingsStrings.setupWizardButton,
        description: SettingsStrings.setupHelp,
        onPressed: () => showSetupWizard(context),
      ),
    ];
    return _Section(
      title: SettingsStrings.dataTitle,
      child: LayoutBuilder(
        builder: (context, c) {
          if (_phone) {
            // Delete last, away from the ones that are safe to tap.
            final [backup, restore, delete, wizard] = items;
            return Column(children: [backup, restore, wizard, delete]);
          }
          if (c.maxWidth < 700) return Column(children: items);
          return Column(
            children: [
              for (var i = 0; i < items.length; i += 2)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: items[i]),
                    const SizedBox(width: 28),
                    Expanded(child: items[i + 1]),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  // Version + author. Shown only on mobile; the desktop side menu already
  // carries the same label in its bottom-left corner.
  Widget _aboutSection() {
    final ui = context.ui;
    return _Section(
      title: SettingsStrings.aboutTitle,
      child: Row(
        children: [
          Expanded(
            child: Text(
              SettingsStrings.versionLabel,
              style: ui.body.copyWith(color: ui.muted),
            ),
          ),
          Text(
            _version,
            style: ui.body.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _stack(List<Widget> cards) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < cards.length; i++) ...[
        if (i > 0) SizedBox(height: _phone ? 12 : 20),
        cards[i],
      ],
    ],
  );

  // Scroll body shared by both tabs. The scroll view spans the whole pane, so
  // the wheel works over the margins too; [maxWidth] caps the centred content.
  Widget _scroll(double maxWidth, Widget child) => SingleChildScrollView(
    padding: _phone
        ? const EdgeInsets.all(12)
        : const EdgeInsets.fromLTRB(29, 24, 29, 40),
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    ),
  );

  Widget _general(bool sideMenu) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final left = [
          _accountSection(),
          _libraryFolderSection(),
          _Section(
            title: ArtworkStrings.sectionTitle,
            child: ArtworkImportSection(library: widget.library),
          ),
          _scanFiltersSection(),
        ];
        final right = [_displaySection(), _modeSection(), _romTapSection()];
        final below = [
          _themeSection(),
          _dataSection(),
          // Mobile has no side menu, so surface the version here.
          if (!sideMenu) _aboutSection(),
        ];
        if (constraints.maxWidth < 900) {
          return _scroll(720, _stack([...left, ...right, ...below]));
        }
        // Fills the pane between the 29px margins, aligned with the header.
        return _scroll(
          double.infinity,
          _stack([
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _stack(left)),
                const SizedBox(width: 20),
                Expanded(child: _stack(right)),
              ],
            ),
            ...below,
          ]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final sideMenu = context.hasSideMenuLayout;
    final tabs = UiSegmented<int>(
      value: _tab,
      height: sideMenu ? null : 36,
      segments: const [
        (value: 0, label: SettingsStrings.generalTab, icon: null),
        (value: 1, label: SettingsStrings.systems, icon: null),
      ],
      onChanged: (t) => setState(() => _tab = t),
    );
    return Scaffold(
      backgroundColor: ui.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sideMenu)
            PageHeader(
              title: SettingsStrings.title,
              subtitle: SettingsStrings.changesSave,
              titleTrailing: tabs,
            )
          else
            PhoneHeader(title: SettingsStrings.title, actions: [tabs]),
          Expanded(
            child: _tab == 0
                ? _general(sideMenu)
                // Draws its own cards, so it gets the raw scroll body and the
                // full, uncapped width.
                : _scroll(
                    double.infinity,
                    SystemSettingsSection(library: widget.library),
                  ),
          ),
        ],
      ),
    );
  }
}

/// A settings card: the 16px title with an optional grey [note] beside it,
/// then the content.
class _Section extends StatelessWidget {
  final String title;
  final String? note;
  final Widget child;

  const _Section({required this.title, required this.child, this.note});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiCard(
      padding: context.hasSideMenuLayout
          ? const EdgeInsets.fromLTRB(20, 18, 20, 20)
          : const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: title,
                  style: ui.body.copyWith(
                    fontSize: 16,
                    height: 22 / 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (note != null) ...[
                  const TextSpan(text: '   '),
                  TextSpan(
                    text: note,
                    style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// The bold 13px label over a form control.
class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: context.ui.body.copyWith(
      fontSize: 13,
      height: 18 / 13,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// A [_Label] over its control.
class _Field extends StatelessWidget {
  final String label;
  final Widget child;
  const _Field({required this.label, required this.child});

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_Label(label), const SizedBox(height: 6), child],
    ),
  );
}

/// Grey 13px help text under (or beside) a control.
class _Help extends StatelessWidget {
  final String text;
  final double top;
  const _Help(this.text, {this.top = 0});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Text(
        text,
        style: ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted),
      ),
    );
  }
}

/// A Display row: title and grey subtitle at the left, the control at the
/// right, a light rule above every row but the [first].
class _SettingRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget trailing;
  final bool first;

  const _SettingRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.first = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    // Merged, so a screen reader reads the title with its switch.
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: first ? null : Border(top: BorderSide(color: ui.hairline)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: ui.body.copyWith(fontWeight: FontWeight.w500),
                  ),
                  _Help(subtitle),
                ],
              ),
            ),
            const SizedBox(width: 16),
            trailing,
          ],
        ),
      ),
    );
  }
}

/// A row inside the Kiosk listings box; its [help] shows as a tooltip.
class _KioskRow extends StatelessWidget {
  final String title;
  final String? help;
  final Widget trailing;

  const _KioskRow({required this.title, required this.trailing, this.help});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final label = Text(
      title,
      style: ui.body.copyWith(fontWeight: FontWeight.w500),
    );
    if (!context.hasSideMenuLayout) {
      return MergeSemantics(
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              Expanded(
                child: help == null
                    ? label
                    : Tooltip(message: help!, child: label),
              ),
              trailing,
            ],
          ),
        ),
      );
    }
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 6,
          children: [
            help == null ? label : Tooltip(message: help!, child: label),
            // Shrinks rather than overflows at a large UI scale.
            FittedBox(fit: BoxFit.scaleDown, child: trailing),
          ],
        ),
      ),
    );
  }
}

/// One Data action: a 210px outlined button and what it does beside it, on a
/// light rule. A phone gets the full-width button alone, the description on
/// long press.
class _DataAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String description;
  final VoidCallback onPressed;
  final Color? color;

  const _DataAction({
    required this.icon,
    required this.label,
    required this.description,
    required this.onPressed,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final button = UiFocusZoom(
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          foregroundColor: color,
        ),
      ),
    );
    if (!context.hasSideMenuLayout) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Tooltip(
          message: description,
          child: SizedBox(width: double.infinity, child: button),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      // Top aligned, so the buttons of a pair line up whatever their
      // descriptions' line counts.
      child: _Beside(
        top: true,
        children: [
          SizedBox(width: 210, child: button),
          _Help(description),
        ],
      ),
    );
  }
}

/// The first child with the second beside it, or under it on a phone or a
/// narrow card.
/// Centred beside each other, or [top] aligned.
class _Beside extends StatelessWidget {
  final List<Widget> children;
  final bool top;
  const _Beside({required this.children, this.top = false});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => c.maxWidth < 480 || !context.hasSideMenuLayout
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [children[0], const SizedBox(height: 8), children[1]],
          )
        : Row(
            crossAxisAlignment: top
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              children[0],
              const SizedBox(width: 16),
              Expanded(child: children[1]),
            ],
          ),
  );
}

/// The dashed outline of the Kiosk listings box.
class _DashedBorder extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedBorder({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.5),
          Radius.circular(radius),
        ),
      );
    for (final PathMetric m in outline.computeMetrics()) {
      for (double d = 0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}
