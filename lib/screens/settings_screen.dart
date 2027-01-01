import 'dart:async';

import '../widgets/artwork_import_section.dart';
import '../widgets/save_file_as.dart';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../theme/ui_tokens.dart';
import '../services/app_mode.dart';
import '../services/app_theme.dart';
import '../services/play_view.dart';
import '../services/backup_service.dart';
import '../services/data_wipe.dart';
import '../services/library.dart';
import '../services/log_service.dart';
import '../services/library_folders.dart';
import '../strings.dart';
import '../widgets/clear_data_dialog.dart';
import '../widgets/app_mode_toggle.dart';
import '../widgets/app_shell.dart' show kSettingsDest, shellTabBack;
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/library_folder_list.dart';
import '../widgets/restore_backup.dart';
import '../widgets/ra_account.dart';
import '../widgets/screenscraper_account.dart';
import '../widgets/settings_pages.dart';
import '../widgets/page_menu.dart';
import '../widgets/theme_picker.dart';
import '../services/scan_settings.dart';
import '../services/rom_tap.dart';
import '../widgets/game_art_list.dart';
import '../widgets/space_dialogs.dart' show mustWait;
import '../widgets/system_settings_section.dart';
import '../widgets/ui/ui_card.dart';
import '../widgets/ui/ui_segmented.dart';
import '../widgets/ui/ui_switch.dart';
import '../widgets/ui_scale_control.dart';
import 'home_screen.dart' show firstScanRequest;
import 'setup_wizard.dart';

class SettingsScreen extends StatefulWidget {
  // Injectable for tests; defaults to the shared library store.
  final Library? library;

  const SettingsScreen({super.key, this.library});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _extensionsCtrl = TextEditingController();
  final _ignoredCtrl = TextEditingController();
  final _excludedCtrl = TextEditingController();

  String _version = '';

  /// The pages opened so far. They stay mounted, so a running import, its
  /// result and the scroll are still there on the way back.
  final _opened = <SettingsPage>{};

  @override
  void initState() {
    super.initState();
    libraryFoldersListenable.addListener(_load);
    shellTabBack[kSettingsDest] = _back;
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
    libraryFoldersListenable.removeListener(_load);
    if (shellTabBack[kSettingsDest] == _back) {
      shellTabBack.remove(kSettingsDest);
    }
    _extensionsCtrl.dispose();
    _ignoredCtrl.dispose();
    _excludedCtrl.dispose();
    super.dispose();
  }

  // Android's Back: from a page to the list.
  bool _back() {
    if (!_phone || settingsPageListenable.value == null) return false;
    settingsPageListenable.value = null;
    return true;
  }

  Future<void> _load() async {
    final extensions = await ScanSettings.enabledExtensionsText();
    final ignored = await ScanSettings.ignoredFoldersText();
    final excluded = await ScanSettings.excludedFilesText();

    if (!mounted) return;
    setState(() {
      _extensionsCtrl.text = extensions;
      _ignoredCtrl.text = ignored;
      _excludedCtrl.text = excluded;
    });
  }

  Future<void> _clearData() async {
    if (mustWait(context)) return;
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
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _resetExtensions() {
    final defaults = kDefaultRomExtensions.join(', ');
    _extensionsCtrl.text = defaults;
    ScanSettings.setEnabledExtensions(defaults);
  }

  // The phone form: one column, full-width controls, thumb-sized rows.
  bool get _phone => !context.hasSideMenuLayout;

  Widget _accountSection() => const _Section(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [RaAccount(), ScreenScraperAccount()],
    ),
  );

  Widget _libraryFoldersSection() => _Section(
    title: SettingsStrings.libraryFoldersTitle,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Help(SettingsStrings.libraryFoldersHelp),
        const SizedBox(height: 12),
        LibraryFolderList(library: widget.library, onAdded: _offerScan),
      ],
    ),
  );

  void _offerScan(String _) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: const Text(LibraryFolderStrings.added),
      persist: false,
      duration: const Duration(seconds: 10),
      action: SnackBarAction(
        label: LibraryFolderStrings.scan,
        onPressed: () => firstScanRequest.value = true,
      ),
    ),
  );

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

  Widget _scaleSection() => const _Rows([
    _SettingRow(
      title: SettingsStrings.uiScaleTitle,
      note: SettingsStrings.uiScaleHelp,
      trailing: UiScaleControl(),
    ),
  ]);

  // Both modes side by side where they fit, else the choices of the mode in use.
  Widget _modes() => ListenableBuilder(
    listenable: Listenable.merge([
      appModeListenable,
      playViewListenable,
      cleaningViewListenable,
    ]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, c) {
        final modes = c.maxWidth >= 620
            ? AppMode.values
            : [appModeListenable.value];
        return _stack([
          _Rows([
            _SettingRow(
              title: AppearanceStrings.modeInUse,
              note: AppearanceStrings.modeInUseHelp,
              trailing: const AppModeToggle(),
            ),
          ]),
          for (final (title, rows) in _modeGroups)
            _Rows([
              _ModeRow(
                title: title,
                heading: true,
                cells: [
                  for (final m in modes)
                    modes.length == 1
                        ? const SizedBox.shrink()
                        : Text(
                            m == AppMode.cleaning
                                ? AppearanceStrings.modeCleaning
                                : AppearanceStrings.modeKiosk,
                            style: context.ui.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                ],
              ),
              for (final r in rows)
                _ModeRow(
                  title: r.title,
                  note: r.note,
                  cells: [for (final m in modes) _modeControl(r, m)],
                ),
            ]),
        ]);
      },
    ),
  );

  Widget _modeControl(_ModeChoice choice, AppMode mode) {
    final v = playViewOf(mode).value;
    void save(PlayView next) => savePlayView(next, mode);
    return switch (choice) {
      _ModeSwitch(:final get, :final set) => UiSwitch(
        value: get(v),
        onChanged: (on) => save(set(v, on)),
      ),
      _ModeTap() => UiSegmented<RomTapAction>(
        value: v.tap,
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
        onChanged: (t) => save(v.copyWith(tap: t)),
      ),
      _ModeLayout() => UiSegmented<PlayLayout>(
        value: v.layout,
        segments: const [
          (
            value: PlayLayout.follow,
            label: SettingsStrings.layoutFollow,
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
        onChanged: (l) => save(v.copyWith(layout: l)),
      ),
    };
  }

  List<(String, List<_ModeChoice>)> get _modeGroups => [
    (
      SettingsStrings.listsGroup,
      [
        _ModeTap(
          _phone
              ? SettingsStrings.romTapTitlePhone
              : SettingsStrings.romTapTitle,
          _phone ? null : SettingsStrings.romTapHelp,
        ),
        const _ModeLayout(
          SettingsStrings.layoutLabel,
          SettingsStrings.layoutHelp,
        ),
        _ModeSwitch(
          SettingsStrings.achievementCountSwitch,
          SettingsStrings.achievementCountHelp,
          (v) => v.achievementCount,
          (v, on) => v.copyWith(achievementCount: on),
        ),
        _ModeSwitch(
          SettingsStrings.hotBadgeSwitch,
          SettingsStrings.hotBadgeHelp,
          (v) => v.hot,
          (v, on) => v.copyWith(hot: on),
        ),
        _ModeSwitch(
          SettingsStrings.noAchievementsBadgeSwitch,
          SettingsStrings.noAchievementsBadgeHelp,
          (v) => v.noAchievements,
          (v, on) => v.copyWith(noAchievements: on),
        ),
        _ModeSwitch(
          SettingsStrings.fileTagsSwitch,
          SettingsStrings.fileTagsHelp,
          (v) => v.fileTags,
          (v, on) => v.copyWith(fileTags: on),
        ),
        _ModeSwitch(
          SettingsStrings.duplicatesSwitch,
          SettingsStrings.duplicatesHelp,
          (v) => v.duplicates,
          (v, on) => v.copyWith(duplicates: on),
        ),
        _ModeSwitch(
          SettingsStrings.folderDetailsSwitch,
          SettingsStrings.folderDetailsHelp,
          (v) => v.folderDetails,
          (v, on) => v.copyWith(folderDetails: on),
        ),
      ],
    ),
    (
      SettingsStrings.systemsGroup,
      [
        _ModeSwitch(
          SettingsStrings.fullSystemNamesSwitch,
          SettingsStrings.fullSystemNamesHelp,
          (v) => v.fullNames,
          (v, on) => v.copyWith(fullNames: on),
        ),
        _ModeSwitch(
          SettingsStrings.combineSystemsSwitch,
          SettingsStrings.combineSystemsHelp,
          (v) => v.combineSystems,
          (v, on) => v.copyWith(combineSystems: on),
        ),
      ],
    ),
    (
      SettingsStrings.tabsGroup,
      [
        _ModeSwitch(
          ShellStrings.navPlayNext,
          ShellStrings.playNextHelp,
          (v) => v.playNext,
          (v, on) => v.copyWith(playNext: on),
        ),
        _ModeSwitch(
          ShellStrings.navCull,
          ShellStrings.cullHelp,
          (v) => v.cull,
          (v, on) => v.copyWith(cull: on),
        ),
        _ModeSwitch(
          ShellStrings.navStorage,
          ShellStrings.storageHelp,
          (v) => v.storage,
          (v, on) => v.copyWith(storage: on),
        ),
        _ModeSwitch(
          ShellStrings.navLogs,
          ShellStrings.logsHelp,
          (v) => v.logs,
          (v, on) => v.copyWith(logs: on),
        ),
      ],
    ),
    (
      SettingsStrings.toolsGroup,
      [
        _ModeSwitch(
          SettingsStrings.scanSwitch,
          SettingsStrings.scanSwitchHelp,
          (v) => v.scan,
          (v, on) => v.copyWith(scan: on),
        ),
        _ModeSwitch(
          SettingsStrings.selectSwitch,
          SettingsStrings.selectSwitchHelp,
          (v) => v.select,
          (v, on) => v.copyWith(select: on),
        ),
        _ModeSwitch(
          SettingsStrings.deleteSwitch,
          SettingsStrings.deleteSwitchHelp,
          (v) => v.delete,
          (v, on) => v.copyWith(delete: on),
        ),
      ],
    ),
  ];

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

  Widget _dataSection() => _Rows([
    _dataRow(
      SettingsStrings.backupTitle,
      SettingsStrings.backupTooltip,
      SettingsStrings.backupButton,
      _backup,
    ),
    _dataRow(
      SettingsStrings.restoreTitle,
      SettingsStrings.restoreTooltip,
      SettingsStrings.restoreButton,
      () => restoreBackup(context),
    ),
    _dataRow(
      SettingsStrings.deleteDataTitle,
      SettingsStrings.deleteDataTooltip,
      SettingsStrings.deleteDataButton,
      _clearData,
      color: context.ui.danger,
    ),
  ]);

  Widget _dataRow(
    String title,
    String note,
    String button,
    VoidCallback onPressed, {
    Color? color,
  }) => _SettingRow(
    title: title,
    note: note,
    trailing: SizedBox(
      width: 160,
      child: UiFocusZoom(
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(foregroundColor: color),
          child: Text(button),
        ),
      ),
    ),
  );

  Widget _stack(List<Widget> cards) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < cards.length; i++) ...[
        if (i > 0) SizedBox(height: _phone ? 12 : 20),
        cards[i],
      ],
    ],
  );

  Widget _page(SettingsPage page) {
    final body = switch (page) {
      SettingsPage.accounts => _accountSection(),
      SettingsPage.library => _stack([
        _libraryFoldersSection(),
        _scanFiltersSection(),
      ]),
      SettingsPage.artwork => _stack([
        _Section(
          title: ArtworkStrings.sectionTitle,
          child: ArtworkImportSection(library: widget.library),
        ),
        const _Section(
          title: SettingsStrings.gameArtTitle,
          child: GameArtList(),
        ),
      ]),
      SettingsPage.modes => _modes(),
      SettingsPage.look => _stack([_scaleSection(), _themeSection()]),
      SettingsPage.systems => SystemSettingsSection(library: widget.library),
      SettingsPage.data => _dataSection(),
    };
    return SingleChildScrollView(
      // The scroll view spans the whole pane, so the wheel works beside the
      // content too.
      padding: _phone
          ? const EdgeInsets.all(12)
          : const EdgeInsets.fromLTRB(0, 20, 24, 40),
      child: Align(
        alignment: _phone ? Alignment.topCenter : Alignment.topLeft,
        child: ConstrainedBox(
          // The system cards fill whatever there is, as many as fit in a row.
          constraints: BoxConstraints(
            maxWidth: page == SettingsPage.systems ? double.infinity : 860,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageMenuHeading(title: page.label, about: page.intro),
              const SizedBox(height: 16),
              body,
            ],
          ),
        ),
      ),
    );
  }

  Widget _pages(SettingsPage? page) {
    if (page != null) _opened.add(page);
    return IndexedStack(
      index: page == null ? SettingsPage.values.length : page.index,
      children: [
        for (final p in SettingsPage.values)
          _opened.contains(p) ? _page(p) : const SizedBox.shrink(),
        _phone ? _phoneList() : const SizedBox.shrink(),
      ],
    );
  }

  Widget _phoneList() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    children: [
      for (final p in SettingsPage.values) PageMenuRow(_item(p), phone: true),
      PageMenuRow(_setup, phone: true),
      // The desktop side menu has the version in its corner.
      _Help(SettingsStrings.versionLine(_version), top: 14),
    ],
  );

  PageMenuItem _item(SettingsPage p, {bool selected = false}) => PageMenuItem(
    icon: p.icon,
    name: p.label,
    about: p.about,
    selected: selected,
    onTap: () => settingsPageListenable.value = p,
  );

  PageMenuItem get _setup => PageMenuItem(
    icon: Icons.refresh,
    name: SettingsStrings.setupWizardButton,
    about: SettingsStrings.setupAbout,
    onTap: () => showSetupWizard(context),
  );

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Scaffold(
      backgroundColor: ui.background,
      body: ValueListenableBuilder<SettingsPage?>(
        valueListenable: settingsPageListenable,
        builder: (context, open, _) {
          if (_phone) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                open == null
                    ? const PhoneHeader(title: SettingsStrings.title)
                    : PhoneHeader(
                        title: open.label,
                        eyebrow: SettingsStrings.title,
                        onBack: _back,
                      ),
                Expanded(child: _pages(open)),
              ],
            );
          }
          final page = open ?? SettingsPage.values.first;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(
                title: SettingsStrings.title,
                subtitle: SettingsStrings.changesSave,
              ),
              Expanded(
                child: PageMenuLayout(
                  items: [
                    for (final p in SettingsPage.values)
                      _item(p, selected: p == page),
                  ],
                  more: [_setup],
                  child: _pages(page),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One line of the Modes page: what it says, and how to change it in a mode.
sealed class _ModeChoice {
  final String title;
  final String? note;
  const _ModeChoice(this.title, this.note);
}

class _ModeTap extends _ModeChoice {
  const _ModeTap(super.title, super.note);
}

class _ModeLayout extends _ModeChoice {
  const _ModeLayout(super.title, super.note);
}

class _ModeSwitch extends _ModeChoice {
  final bool Function(PlayView) get;
  final PlayView Function(PlayView, bool) set;
  const _ModeSwitch(super.title, super.note, this.get, this.set);
}

/// Rows on one card, a hairline between them.
class _Rows extends StatelessWidget {
  final List<Widget> rows;
  const _Rows(this.rows);

  @override
  Widget build(BuildContext context) => UiCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) Container(height: 1, color: context.ui.hairline),
          row,
        ],
      ],
    ),
  );
}

/// A settings card: a 16px title, where the page has more than one card, with
/// an optional grey [note] beside it, then the content.
class _Section extends StatelessWidget {
  final String? title;
  final String? note;
  final Widget child;

  const _Section({this.title, required this.child, this.note});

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
          if (title != null) ...[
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
          ],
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

/// A setting: its name over a grey note, the control at the right, or under
/// them where the row is narrow.
class _SettingRow extends StatelessWidget {
  final String title;
  final String note;
  final Widget trailing;

  const _SettingRow({
    required this.title,
    required this.note,
    required this.trailing,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    // Merged, so a screen reader reads the name with its control.
    child: MergeSemantics(
      child: LayoutBuilder(
        builder: (context, c) {
          final text = _NameAndNote(title, note);
          if (c.maxWidth < 480) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [text, const SizedBox(height: 10), trailing],
            );
          }
          return Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: 24),
              trailing,
            ],
          );
        },
      ),
    ),
  );
}

class _NameAndNote extends StatelessWidget {
  final String title;
  final String? note;
  final bool heading;
  const _NameAndNote(this.title, this.note, {this.heading = false});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: context.ui.body.copyWith(
          fontWeight: heading ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      if (note != null) _Help(note!, top: 2),
    ],
  );
}

/// A line of the Modes page: name and note, then one control per mode shown,
/// each in its own column.
class _ModeRow extends StatelessWidget {
  final String title;
  final String? note;
  final bool heading;
  final List<Widget> cells;

  const _ModeRow({
    required this.title,
    required this.cells,
    this.note,
    this.heading = false,
  });

  @override
  Widget build(BuildContext context) {
    final text = _NameAndNote(title, note, heading: heading);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: LayoutBuilder(
        builder: (context, c) {
          // A narrow row puts a wide control under its text.
          if (cells.length == 1 &&
              c.maxWidth < 420 &&
              cells.first is! UiSwitch) {
            if (heading) return text;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [text, const SizedBox(height: 8), cells.first],
            );
          }
          return Row(
            children: [
              Expanded(child: text),
              for (final cell in cells)
                cells.length == 1
                    ? Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: cell,
                      )
                    : Container(
                        width: 156,
                        padding: const EdgeInsets.only(left: 12),
                        alignment: Alignment.centerLeft,
                        // Shrinks rather than overflows at a large UI scale.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: cell,
                        ),
                      ),
            ],
          );
        },
      ),
    );
  }
}
