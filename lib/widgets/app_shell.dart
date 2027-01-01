import 'dart:io';
import 'dart:ui' show AppExitResponse;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../services/android_emulators.dart';
import '../services/app_mode.dart';
import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/play_view.dart';
import '../services/retroarch_cores.dart';
import '../services/settings_bus.dart';
import '../services/side_menu.dart';
import '../services/space_worker.dart';
import '../screens/cull_screen.dart';
import '../screens/dashboard_screen.dart';
import '../screens/home_screen.dart';
import '../screens/logs_screen.dart';
import '../screens/recommendations_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/setup_wizard.dart';
import '../screens/storage_screen.dart';
import '../services/update_check.dart';
import '../theme/ui_tokens.dart';
import 'core_check_sheet.dart';
import 'side_menu.dart';
import 'update_banner.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_sheet.dart';
import '../strings.dart';

/// The shell's nav destinations (label, icon), indexed by the ints in
/// [kGamingNav] / [kCleaningNav]. Public so a route pushed over the shell (a
/// FolderView's landscape rail) can render the same set.
const List<(String, IconData)> kShellDests = <(String, IconData)>[
  (ShellStrings.navHome, Icons.home_outlined),
  (ShellStrings.navLibrary, Icons.grid_view),
  (ShellStrings.navPlayNext, Icons.play_circle_outline),
  (ShellStrings.navCull, Icons.style_outlined),
  (ShellStrings.navStorage, Icons.pie_chart_outline),
  (ShellStrings.navLogs, Icons.article_outlined),
  (ShellStrings.navSettings, Icons.settings_outlined),
];

// Which _dests the two modes offer. Gaming keeps browsing and playing; culling,
// storage and logs are maintenance.
const List<int> kCleaningNav = [0, 1, 2, 3, 4, 5, 6];
const List<int> kGamingNav = [0, 1, 2, 6];

/// The dest indices the shell shows for [mode].
List<int> shellNavFor(AppMode mode) =>
    mode == AppMode.gaming ? kGamingNav : kCleaningNav;

/// Registered by the live [AppShell]. A route pushed over the shell (e.g. a
/// FolderView's landscape rail) calls this to pop back to the shell and switch
/// to [destIndex]. Null when no shell is mounted (isolated widget tests).
void Function(int destIndex)? shellNavigate;

/// A tab's own answer to Android's Back, by dest index: close whatever is open
/// inside the tab and return true, or false when there is nothing to close.
/// Tabs live in an IndexedStack, not on the navigator, so a PopScope of their
/// own would fire for hidden tabs too. Screens register in initState and remove
/// themselves in dispose.
final Map<int, bool Function()> shellTabBack = {};

/// The dest indices of the tabs that register in [shellTabBack].
const int kLibraryDest = 1;
const int kStorageDest = 4;
const int kSettingsDest = 6;

/// Top-level responsive navigation shell. Holds the destinations in an
/// IndexedStack so each keeps its state across nav switches.
class AppShell extends StatefulWidget {
  /// First run: opens the setup modal over the shell once it is on screen.
  final bool showSetup;

  const AppShell({super.key, this.showSetup = false});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = 0;
  String _version = '';
  ReleaseUpdate? _update;

  late final _lifecycle = AppLifecycleListener(
    // Drives come and go while the app is open.
    onResume: Library.instance.refreshMissingSystems,
    onExitRequested: () async {
      await SpaceWorker.instance.stopForExit();
      return AppExitResponse.exit;
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
    shellNavigate = _navigateFromPushed;
    HardwareKeyboard.instance.addHandler(_onKey);
    _loadVersion();
    if (widget.showSetup) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => showSetupWizard(context));
    }
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addObserver(this);
      _drainPendingShortcut(); // cold start via a home-screen shortcut
    }
  }

  // Called by a route pushed over the shell (a FolderView's nav rail). Pop back
  // to the shell, then switch tabs — the pushed route is gone, the tab shows.
  void _navigateFromPushed(int destIndex) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    _select(destIndex);
  }

  Future<void> _loadVersion() async {
    final PackageInfo info;
    try {
      info = await PackageInfo.fromPlatform();
    } catch (_) {
      // PackageInfo has no platform plugin under tests, leave the label blank.
      // The update check hangs off it deliberately: no version, no request, so
      // the suite stays offline. Mocking PackageInfo in a test would let this
      // reach api.github.com — inject the check instead if that day comes.
      return;
    }
    if (!mounted) return;
    setState(() =>
        _version = SettingsStrings.version(info.version, info.buildNumber));

    final update = await UpdateCheck.check(currentVersion: info.version);
    if (mounted && update != null) setState(() => _update = update);
  }

  // Ctrl+B shrinks or expands the side menu. A keyboard handler rather than a
  // Shortcuts widget, so it works with nothing focused. Exactly Ctrl: Ctrl+Alt+B
  // belongs to the games grid's filter panel.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.keyB) {
      return false;
    }
    final k = HardwareKeyboard.instance;
    if (!k.isControlPressed ||
        k.isAltPressed ||
        k.isShiftPressed ||
        k.isMetaPressed ||
        !mounted ||
        !context.hasSideMenuLayout) {
      return false;
    }
    toggleSideMenu();
    return true;
  }

  void _dismissUpdate() {
    UpdateCheck.skip(_update!.version);
    setState(() => _update = null);
  }

  @override
  void dispose() {
    if (shellNavigate == _navigateFromPushed) shellNavigate = null;
    _lifecycle.dispose();
    HardwareKeyboard.instance.removeHandler(_onKey);
    if (Platform.isAndroid) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Tapping a shortcut brings the (singleTop) app to the foreground → resumed.
    if (state == AppLifecycleState.resumed) _onResumed();
  }

  Future<void> _onResumed() async {
    if (await _drainPendingShortcut()) return;
    final launch = AndroidEmulators.takeUntriedCoreLaunch();
    if (launch == null || !mounted) return;
    final answer = await showCoreCheckSheet(context, launch);
    switch (answer) {
      case CoreWorked():
        await RetroArchCores.markWorking(launch.consoleId);
      case RetryWithCore(:final core):
        await RetroArchCores.choose(launch.consoleId, core);
        publishSettingsChange();
        await _launch(
          package: launch.package,
          kindId: 'retroarch',
          consoleId: launch.consoleId,
          romPath: launch.romPath,
          subject: launch.romPath,
          logContext: 'AppShell/retryCore',
          failed: ShellStrings.retryFailed,
        );
      case null:
        break;
    }
  }

  // Fires a ROM launch parked by a home-screen shortcut, reusing the normal
  // per-emulator launch path. No-op when nothing is pending.
  // Returns whether there was one.
  Future<bool> _drainPendingShortcut() async {
    final pending = await AndroidEmulators.takePendingShortcut();
    if (pending == null) return false;
    await _launch(
      package: pending.package,
      kindId: pending.kindId,
      consoleId: pending.consoleId,
      romPath: pending.romPath,
      subject: 'shortcut ${pending.romPath}',
      logContext: 'AppShell/shortcut',
      failed: ShellStrings.shortcutLaunchFailed,
    );
    return true;
  }

  // Launches a game from the shell itself, with a snackbar when it fails.
  Future<void> _launch({
    required String package,
    required String kindId,
    required int consoleId,
    required String romPath,
    required String subject,
    required String logContext,
    required String Function(String err) failed,
  }) async {
    final err = !await Library.instance.isReachable(romPath)
        ? LibraryFolderStrings.needsFile(libraryFolderAround(romPath))
        : await AndroidEmulators.launchRomLogged(
      package: package,
      kindId: kindId,
      consoleId: consoleId,
      romPath: romPath,
      subject: subject,
      logContext: logContext,
    );
    if (err != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failed(err))));
    }
  }

  // HOME is the cover-art dashboard; the folder/system grid and scanning moved
  // to its own LIBRARY tab. Both stay mounted in the IndexedStack, so the
  // library screen's boot refresh and setup-wizard first-scan handoff still run.
  // Deliberately not const: a const child is canonicalized to the same
  // instance every build, and Element.updateChild skips a subtree whose widget
  // is identical. That silently swallowed every mode/play-view change, since
  // the IndexedStack keeps these mounted rather than rebuilding them on nav.
  List<Widget> get _bodies => [
        DashboardScreen(onOpenLibrary: () => _select(1)),
        HomeScreen(),
        RecommendationsScreen(),
        CullScreen(),
        StorageScreen(),
        LogsScreen(),
        SettingsScreen(),
      ];

  // Back on a phone: close what is open inside the tab, then go to Home; only
  // Home leaves the app.
  void _onBack(int active) {
    if (shellTabBack[active]?.call() ?? false) return;
    _select(0);
  }

  // The destinations the bottom bar has no room for, in a sheet.
  Future<void> _openMore(List<int> rest, int active) async {
    final picked = await showUiSheet<int>(
      context,
      (context) => UiSheet(
        child: Column(
          children: [
            for (final i in rest)
              UiActionRow(
                icon: kShellDests[i].$2,
                label: kShellDests[i].$1,
                selected: i == active,
                onTap: () => Navigator.of(context).pop(i),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked != null && mounted) _select(picked);
  }

  void _select(int i) {
    setState(() => _index = i);
    // A folder can be deleted while the app runs, and every tab counts systems.
    // Re-checking on each switch keeps the tab you land on honest; it notifies
    // only when something actually changed.
    Library.instance.refreshMissingSystems();
  }

  @override
  // Mode and play view rebuild the whole shell: the screens below live in an
  // IndexedStack and are never popped, so a Settings change would otherwise not
  // reach the listing they're about. The menu flag only resizes the menu.
  Widget build(BuildContext context) => ValueListenableBuilder<AppMode>(
        valueListenable: appModeListenable,
        builder: (context, mode, _) => ValueListenableBuilder<PlayView>(
          valueListenable: playViewListenable,
          builder: (context, _, _) => ValueListenableBuilder<bool>(
            valueListenable: sideMenuHiddenListenable,
            builder: (context, menuIconsOnly, _) => _withBack(
              context,
              mode,
              _buildShell(context, mode, menuIconsOnly),
            ),
          ),
        ),
      );

  // Switching to gaming while sitting on a maintenance tab would otherwise
  // strand _index on a destination the nav no longer draws. Derive the shown
  // one instead of writing state during build; _index survives, so flipping
  // back lands you where you were.
  int _active(AppMode mode) {
    final nav = shellNavFor(mode);
    return nav.contains(_index) ? _index : nav.first;
  }

  Widget _withBack(BuildContext context, AppMode mode, Widget child) {
    final active = _active(mode);
    return PopScope(
      canPop: context.hasSideMenuLayout || active == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack(active);
      },
      child: child,
    );
  }

  Widget _buildShell(BuildContext context, AppMode mode, bool menuIconsOnly) {
    final ui = context.ui;
    final nav = shellNavFor(mode);
    final active = _active(mode);
    // Deliberately MediaQuery, not a LayoutBuilder: the shell's body is the
    // whole window, so the two widths agree, but a LayoutBuilder would build
    // every screen inside its layout callback. Anything that then landed a
    // setState mid-layout (a playlist refresh on the way back from a pushed
    // route) rebuilt in the wrong build scope and tore a subtree down while its
    // controllers were still attached.
    final wide = context.hasSideMenuLayout;
    // A phone held sideways: short-and-wide, on Android (desktop/tablet keep
    // their layouts). Landscape gets its own shell: nav stood up on a left
    // rail, and the portrait layout's page headers dropped.
    final landscapePhone = context.isLandscapePhone;
    final stack = IndexedStack(index: active, children: _bodies);
    final update = _update;
    final banner = update == null
        ? null
        : UpdateBanner(update: update, onDismiss: _dismissUpdate);
    if (landscapePhone) {
      return Scaffold(
        backgroundColor: ui.background,
        body: SafeArea(
          child: Row(
            children: [
              LandscapeRail(
                key: const Key('landscape_rail'),
                nav: nav,
                active: active,
                onSelect: _select,
              ),
              Expanded(
                child: Column(
                  children: [
                    ?banner,
                    Expanded(child: stack),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: ui.background,
      body: wide
          // The update notice lives in the side menu here, not in a banner.
          ? Row(
              children: [
                SideMenu(
                  dests: kShellDests,
                  nav: nav,
                  active: active,
                  onSelect: _select,
                  version: _version,
                  update: update,
                  onDismissUpdate: _dismissUpdate,
                  iconsOnly: menuIconsOnly,
                ),
                Expanded(child: stack),
              ],
            )
          // Mobile: each screen draws its own PhoneHeader under the notice.
          : SafeArea(
              bottom: false,
              child: Column(
                children: [
                  ?banner,
                  Expanded(child: stack),
                  // Typing needs the room more than the bar does.
                  if (MediaQuery.viewInsetsOf(context).bottom == 0)
                    _BottomNav(
                      nav: nav,
                      active: active,
                      onSelect: _select,
                      onMore: (rest) => _openMore(rest, active),
                    ),
                ],
              ),
            ),
    );
  }
}

/// Shared surface for the shell's two phone nav bars (bottom nav, landscape
/// rail): a border on one edge, no background fill, so the bar
/// blends with the body behind it instead of sitting on a solid panel.
class _NavSurface extends StatelessWidget {
  final Border border;
  final double? width;
  final Widget child;
  const _NavSurface({required this.border, this.width, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        decoration: BoxDecoration(border: border),
        child: child,
      );
}

/// The phone's bottom bar: every destination by icon and name while they fit
/// (Kiosk's four), else the first four and More for the rest.
class _BottomNav extends StatelessWidget {
  final List<int> nav;
  final int active;
  final ValueChanged<int> onSelect;
  final void Function(List<int> rest) onMore;
  const _BottomNav({
    required this.nav,
    required this.active,
    required this.onSelect,
    required this.onMore,
  });

  static const _slots = 5;

  @override
  Widget build(BuildContext context) {
    final fits = nav.length <= _slots;
    final shown = fits ? nav : nav.sublist(0, _slots - 1);
    final rest = fits ? const <int>[] : nav.sublist(_slots - 1);
    return _NavSurface(
      border: Border(top: BorderSide(color: context.ui.hairline)),
      // Keep the bar's border but inset the tappable icons above the system
      // navigation bar (gesture pill / 3-button nav) on Android/iOS.
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              for (final i in shown)
                Expanded(
                  child: _BottomNavItem(
                    label: kShellDests[i].$1,
                    icon: kShellDests[i].$2,
                    selected: i == active,
                    onTap: () => onSelect(i),
                  ),
                ),
              if (rest.isNotEmpty)
                Expanded(
                  child: _BottomNavItem(
                    label: ShellStrings.navMore,
                    icon: Icons.menu,
                    selected: rest.contains(active),
                    onTap: () => onMore(rest),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _BottomNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: UiFocusZoom(
        child: InkWell(
          onTap: onTap,
          borderRadius: ui.roundMd,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 48,
                  height: 28,
                  decoration: BoxDecoration(
                    color: selected ? ui.navSelectedBg : null,
                    borderRadius: ui.roundMd,
                  ),
                  child: Icon(icon,
                      size: 22, color: selected ? ui.navSelectedFg : ui.muted),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.body.copyWith(
                    fontSize: 12,
                    height: 16 / 12,
                    fontWeight: selected ? FontWeight.w600 : null,
                    color: selected ? ui.text : ui.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The landscape-phone navigation rail: a slim icon-only column down the left,
/// replacing both the portrait bottom bar and its top title strip. A pushed
/// route (a FolderView) puts its own [leading] buttons above the tabs.
class LandscapeRail extends StatelessWidget {
  final List<int> nav;

  /// The open tab, or null on a pushed route.
  final int? active;
  final ValueChanged<int> onSelect;
  final List<Widget> leading;
  const LandscapeRail({
    super.key,
    required this.nav,
    this.active,
    required this.onSelect,
    this.leading = const [],
  });

  // The buttons share the height so every tab shows on a short phone; below
  // the smallest slot a thumb can hit the rail scrolls instead.
  static const _minSlot = 36.0;
  static const _maxSlot = 50.0;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final rule = leading.isEmpty ? 0.0 : 1.0;
    return _NavSurface(
      width: 64,
      border: Border(right: BorderSide(color: ui.border, width: ui.borderWidth)),
      child: LayoutBuilder(
        builder: (context, c) {
          final slot = ((c.maxHeight - rule) / (nav.length + leading.length))
              .clamp(_minSlot, _maxSlot);
          return SingleChildScrollView(
            child: Column(
              children: [
                for (final w in leading) SizedBox(height: slot, child: w),
                if (leading.isNotEmpty) Container(height: 1, color: ui.border),
                for (final i in nav)
                  SizedBox(
                    height: slot,
                    child: _RailTile(
                      label: kShellDests[i].$1,
                      icon: kShellDests[i].$2,
                      selected: i == active,
                      onTap: () => onSelect(i),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A single icon-only tile in the landscape rail.
class _RailTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _RailTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final fg = selected ? ui.navSelectedFg : ui.muted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      // Icon-only, so the name lives in a tooltip (mouse/long-press) and in the
      // semantics (screen readers), the way the bottom bar carries it.
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Tooltip(
          message: label,
          child: UiFocusZoom(
            child: InkWell(
              onTap: onTap,
              borderRadius: ui.roundMd,
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? ui.navSelectedBg : Colors.transparent,
                  borderRadius: ui.roundMd,
                ),
                child: Icon(icon, size: 22, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

