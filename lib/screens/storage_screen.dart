import 'dart:async' show Timer;
import 'dart:io' show File;

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import '../models/folder_stats.dart' show formatBytes;
import '../models/rom_result.dart';
import '../models/rom_row.dart';
import '../services/file_actions.dart';
import '../services/display_name.dart';
import '../services/game_lookup.dart';
import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/playlist_store.dart';
import '../services/scan_settings.dart';
import '../services/settings_bus.dart';
import '../services/scraper/scraped_store.dart';
import '../services/space_finder.dart';
import '../services/space_worker.dart';
import '../services/storage_scanner.dart';
import '../services/storage_treemap.dart' show TreemapItem;
import '../theme/ui_tokens.dart';
import '../widgets/app_shell.dart' show kStorageDest, shellTabBack;
import '../widgets/folder_card.dart' show ConsoleLogoPlate;
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/game_detail_dialog.dart';
import '../widgets/ui/ui_button.dart';
import '../widgets/ui/ui_card.dart';
import '../widgets/ui/ui_sheet.dart';
import '../widgets/ra_image.dart';
import '../widgets/rom_list_view.dart';
import '../widgets/row_display.dart';
import '../widgets/space_panel.dart';
import '../strings.dart';

/// One level of the storage drill-down: a title plus the folders/files shown at
/// it, kept sorted by size (largest first).
class _Level {
  final String title;
  final List<TreemapItem> items;

  _Level(this.title, List<TreemapItem> items)
      : items = [...items]..sort((a, b) => b.bytes - a.bytes);

  int get total => items.fold(0, (s, i) => s + i.bytes);
}

/// Storage Analysis: a size-sorted list of per-system folder sizes built from
/// cached [FolderStats]. Tapping a row walks that folder one level down and
/// pushes a new list level.
class StorageScreen extends StatefulWidget {
  // Injected by tests; the app uses the shared instance.
  final Library? library;

  const StorageScreen({super.key, this.library});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  late final Library _lib = widget.library ?? Library.instance;
  final _playlists = PlaylistStore();
  final List<_Level> _stack = [];
  // Console id per root-level system path → its bundled logo (left gutter).
  Map<String, int?> _consoleIds = {};
  // Root-level system path → how many games its Library card counts.
  Map<String, int> _gameCounts = {};
  // What can free up space, per system and job.
  final _adviceNow = ValueNotifier<List<SpaceAdvice>>(const []);
  List<SpaceAdvice> get _advice => _adviceNow.value;
  // Resolved game per file path → its RA icon in the left gutter. Null value =
  // looked up, no match.
  final Map<String, RomResult?> _fileRoms = {};
  bool _loading = true;
  bool _drilling = false;

  @override
  void initState() {
    super.initState();
    // Re-read after a scan writes new summaries, or a filter changes.
    _lib.addListener(_onIndexChanged);
    SpaceWorker.instance.addListener(_onWorkerChanged);
    settingsChanged.addListener(_onFiltersChanged);
    nameModeListenable.addListener(_onNameModeChanged);
    shellTabBack[kStorageDest] = _back;
    _load();
  }

  @override
  void dispose() {
    _lib.removeListener(_onIndexChanged);
    SpaceWorker.instance.removeListener(_onWorkerChanged);
    settingsChanged.removeListener(_onFiltersChanged);
    nameModeListenable.removeListener(_onNameModeChanged);
    if (shellTabBack[kStorageDest] == _back) shellTabBack.remove(kStorageDest);
    _filterDebounce?.cancel();
    _adviceNow.dispose();
    super.dispose();
  }

  // A scan wrote new summaries; re-read. Only refresh at the root level so an
  // active drill-down isn't reset.
  void _onIndexChanged() {
    if (!mounted) return;
    if (_stack.length > 1) {
      _filtersDirty = true;
      return;
    }
    // It saves after every game; read again once it is through.
    if (SpaceWorker.instance.running) return;
    _load();
  }

  bool _working = SpaceWorker.instance.running;

  void _onWorkerChanged() {
    final was = _working;
    _working = SpaceWorker.instance.running;
    if (!was || _working) return;
    _onIndexChanged();
  }

  // System rows show the display name, which the Settings tab can switch.
  void _onNameModeChanged() => setState(() {});

  // A system folder's label, matching its Library tile.
  String _systemName(String path) => withPlace(
      displayNameFor(
          mode: nameModeListenable.value,
          consoleId: _consoleIds[path],
          folderPaths: [path]),
      path);

  Timer? _filterDebounce;
  bool _filtersDirty = false;

  // Settings saves on every keystroke and a reload walks every system folder,
  // so filter edits are coalesced into one pass.
  void _onFiltersChanged() {
    _filterDebounce?.cancel();
    _filterDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      // Mid-drill-down the reload would reset the level, so hold it until the
      // breadcrumb comes back to the root.
      if (_stack.length > 1) {
        _filtersDirty = true;
        return;
      }
      _load();
    });
  }

  // Applies a filter edit that arrived while the user was drilled down.
  void _reloadIfFiltersChanged() {
    if (_stack.length > 1 || !_filtersDirty) return;
    _filtersDirty = false;
    _load();
  }

  // Current scan filters, so Storage hides exactly what the rest of the app
  // hides (ignored folders, excluded files, non-ROM extensions). Rebuilt each
  // scan so live settings changes take effect.
  Future<StorageFilter> _filter() async => StorageFilter(
        (await ScanSettings.ignoredFolders())
            .map((e) => e.toLowerCase())
            .toSet(),
        (await ScanSettings.excludedFiles())
            .map((e) => e.toLowerCase())
            .toSet(),
        await ScanSettings.enabledExtensions(),
      );

  int _loads = 0;

  Future<void> _load() async {
    final load = ++_loads;
    final summaries = [
      for (final s in await _lib.summaries())
        // There is nothing to measure on a drive that isn't there.
        if (!isOffline(s.systemPath)) s,
    ];
    final filter = await _filter();
    final consoleIds = <String, int?>{
      for (final s in summaries)
        s.systemPath: await ScanSettings.consoleIdForFolder(s.systemPath),
    };
    // Measure filtered on-disk size per system (off the UI isolate) so totals
    // match the drill-down, not just the matched-ROM bytes in each summary.
    // The search for space to free walks in a second isolate at the same time.
    final (sizes, advice) = await (
      compute<(List<String>, StorageFilter), Map<String, int>>(
          systemSizes, ([for (final s in summaries) s.systemPath], filter)),
      compute<(Map<String, int?>, StorageFilter, {bool cleanUp}),
              List<SpaceAdvice>>(
          findSpace,
          // Only before there is anything to press, so nothing can be running.
          (consoleIds, filter, cleanUp: _loading && !SpaceWorker.instance.running)),
    ).wait;
    final items = [
      for (final s in summaries)
        TreemapItem(p.basename(s.systemPath), sizes[s.systemPath] ?? 0,
            path: s.systemPath),
    ];
    // A later one has newer numbers.
    if (!mounted || load != _loads) return;
    setState(() {
      _consoleIds = consoleIds;
      _gameCounts = {for (final s in summaries) s.systemPath: s.titles};
      _adviceNow.value = advice;
      _stack
        ..clear()
        ..add(_Level(StorageStrings.allSystems, items));
      _loading = false;
    });
  }

  void _openSpace() => showUiSheet<void>(
    context,
    (_) => UiSheet(
      title: StorageStrings.freeUpSpace,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        // Follows the run that is started from here.
        child: ValueListenableBuilder(
          valueListenable: _adviceNow,
          builder: (_, advice, _) => SpacePanel(
            advice: advice,
            nameFor: _systemName,
            titled: false,
          ),
        ),
      ),
    ),
  );

  Future<void> _drill(TreemapItem item) async {
    if (item.path == null || _drilling) return;
    setState(() => _drilling = true);
    final kids = await compute<(String, StorageFilter), List<TreemapItem>>(
        childSizes, (item.path!, await _filter()));
    if (!mounted) return;
    if (kids.isNotEmpty) {
      // Resolve each file's game (cheap in-memory lookup) so its icon is ready
      // before the level appears; the drilling overlay covers the wait.
      for (final k in kids) {
        if (k.path != null && k.isFile && !_fileRoms.containsKey(k.path)) {
          _fileRoms[k.path!] = await resolveRom(k.path!, library: _lib);
        }
      }
      if (!mounted) return;
      setState(() {
        _drilling = false;
        final title = _stack.length == 1 ? _systemName(item.path!) : item.label;
        _stack.add(_Level(title, kids));
      });
    } else {
      setState(() => _drilling = false);
      // A leaf with no children is a file: open the game popup if it maps to a
      // scanned game, otherwise just reveal it in Explorer.
      await _openFile(item.path!);
    }
  }

  Future<void> _openFile(String path) async {
    final rom = await resolveRom(path, library: _lib);
    if (!mounted) return;
    if (rom == null) {
      await FileActions.revealInExplorer(path);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => GameDetailDialog(
        rom: rom,
        store: _playlists,
        onDeleted: _load,
        scraped: ScrapedStore.instance.get(rom.filePath),
      ),
    );
    // The cover may have been changed in there.
    if (mounted) setState(() {});
  }

  // Up one level; false at the root, where there is nothing to close.
  bool _back() {
    if (_stack.length <= 1) return false;
    setState(() => _stack.removeLast());
    _reloadIfFiltersChanged();
    return true;
  }

  // Jumps back to breadcrumb level [i], dropping everything below it.
  void _jumpTo(int i) {
    if (i >= _stack.length - 1) return;
    setState(() => _stack.removeRange(i + 1, _stack.length));
    _reloadIfFiltersChanged();
  }

  // The row over the list: Back once drilled in, the tappable breadcrumb
  // path, the root's hint and the current level's total size. Every crumb but
  // the last jumps back to that level; the size reflects the live item list,
  // so it drops as rows are deleted.
  Widget _breadcrumb(_Level level) {
    final ui = context.ui;
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          if (_stack.length > 1) ...[
            UiButton(
              label: StorageStrings.back,
              icon: Icons.arrow_back,
              variant: UiButtonVariant.secondary,
              onPressed: _back,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < _stack.length; i++) ...[
                    if (i > 0)
                      Text(CommonStrings.pathSep,
                          style: ui.body.copyWith(color: ui.muted)),
                    _crumb(i),
                  ],
                  if (_stack.length == 1) ...[
                    const SizedBox(width: 12),
                    Text(
                        offlineFoldersListenable.value.isEmpty
                            ? StorageStrings.largestFirst
                            : StorageStrings.offlineSkipped,
                        style: ui.body.copyWith(color: ui.muted)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(formatBytes(level.total),
              style: ui.mono.copyWith(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _crumb(int i) {
    final ui = context.ui;
    final isLast = i == _stack.length - 1;
    final text = Text(
      _stack[i].title,
      style: ui.body.copyWith(
        fontWeight: isLast ? FontWeight.w600 : FontWeight.w400,
        decoration: isLast ? null : TextDecoration.underline,
      ),
    );
    if (isLast) return text;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: UiFocusZoom(
        child: GestureDetector(onTap: () => _jumpTo(i), child: text),
      ),
    );
  }

  // The row's thumbnail: console logo for a root system folder, the matched
  // game's RA icon for a file, and a plain glyph for everything else, so every
  // row keeps the same slot filled and the titles stay on one line.
  Widget _leadingFor(TreemapItem it,
      {required bool isRoot, required bool isFile}) {
    if (isRoot && it.path != null) {
      return ConsoleLogoPlate(
          consoleId: _consoleIds[it.path], width: 56, height: 32, outlined: true);
    }
    if (isFile) {
      // By file, not by game: one that isn't on RetroAchievements can have a
      // picked cover too.
      final picked = ScrapedStore.instance.get(it.path!)?.chosenCover;
      if (picked != null) {
        return Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Image.file(
              File(picked),
              width: 32,
              height: 32,
              cacheWidth: 64,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const _Glyph(Icons.videogame_asset_outlined),
            ),
          ),
        );
      }
      final rom = _fileRoms[it.path];
      if (rom != null &&
          rom.status == RomStatus.supported &&
          rom.imageIcon != null) {
        return Center(
          child: SizedBox.square(
            dimension: 32,
            child: RaImage(
              url: raImageUrl(rom.imageIcon!),
              fit: BoxFit.cover,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        );
      }
      return const _Glyph(Icons.videogame_asset_outlined);
    }
    return const _Glyph(Icons.folder_outlined);
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_stack.last.items.every((i) => i.bytes == 0)) {
      body = Center(
        child: Text(StorageStrings.noScannedSizes,
            style: ui.body.copyWith(color: ui.muted)),
      );
    } else {
      body = _levelView(_stack.last);
    }
    if (!context.hasSideMenuLayout) {
      final open = _stack.length > 1;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PhoneHeader(
            title: open ? _stack.last.title : ShellStrings.navStorage,
            // The folders above this one.
            eyebrow: open
                ? [
                    ShellStrings.navStorage,
                    for (final l in _stack.sublist(1, _stack.length - 1))
                      l.title,
                  ].join(CommonStrings.pathSep)
                : null,
            onBack: open ? _back : null,
          ),
          Expanded(child: body),
        ],
      );
    }
    final root = _stack.isEmpty ? null : _stack.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: ShellStrings.navStorage,
          subtitle: root == null || root.total == 0
              ? null
              : StorageStrings.headerSummary(
                  formatBytes(root.total), root.items.length),
        ),
        Expanded(child: body),
      ],
    );
  }

  Widget _levelView(_Level level) {
    final ui = context.ui;
    final isRoot = _stack.length == 1;
    final phone = !context.hasSideMenuLayout;
    // Bars measure against the biggest row (board Y-11: the first one is
    // full), not the level total, so the largest systems' bars stay readable.
    final biggest = level.items.fold(0, (m, it) => it.bytes > m ? it.bytes : m);
    final denom = biggest == 0 ? 1 : biggest;
    final rows = <RomRow>[];
    final leadings = <Widget>[];
    for (final it in level.items) {
      final isFile = it.isFile;
      final system = isRoot && it.path != null ? _systemName(it.path!) : null;
      // A renamed system names its folder beside the display name.
      final folder = system == null ? null : p.basename(it.path!);
      rows.add(RomRow.fromTreemap(it,
          fraction: it.bytes / denom,
          isFolder: !isFile,
          title: system,
          subtitle: folder != null &&
                  withPlace(folder, it.path!).toLowerCase() !=
                      system!.toLowerCase()
              ? folder
              : null,
          onTap: it.path == null
              ? null
              : (isFile ? () => _openFile(it.path!) : () => _drill(it))));
      leadings.add(_leadingFor(it, isRoot: isRoot, isFile: isFile));
    }
    final list = RomListView(
      rows: rows,
      leadings: leadings,
      display: RowDisplay.storage,
      store: _playlists,
      enableSelection: true,
      onDeleteRow: (r) => _lib.deleteRom(r.filePath!),
      onRowsRemoved: (removed) => setState(() {
        final paths = removed.map((r) => r.filePath).toSet();
        level.items.removeWhere((it) => paths.contains(it.path));
      }),
    );
    if (phone) {
      return Stack(
        children: [
          Positioned.fill(
            child: isRoot
                ? _PhoneSystems(
                    items: level.items,
                    total: level.total,
                    biggest: denom,
                    nameFor: _systemName,
                    consoleIds: _consoleIds,
                    gameCounts: _gameCounts,
                    advice: _advice,
                    onOpen: _drill,
                    onAdvice: _openSpace,
                  )
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                        child: _PhoneTotal(
                          label: StorageStrings.items(level.items.length),
                          bytes: level.total,
                        ),
                      ),
                      Expanded(child: list),
                    ],
                  ),
          ),
          if (_drilling) const Positioned.fill(child: _Drilling()),
        ],
      );
    }

    return LayoutBuilder(builder: (context, box) {
      // The advisor stands beside the list when the window has room for both;
      // otherwise one line above it opens it, as on a phone.
      final aside = isRoot && box.maxWidth >= 900;
      final main = Padding(
        padding: const EdgeInsets.fromLTRB(29, 16, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 10, 0),
              child: _breadcrumb(level),
            ),
            if (isRoot && !aside) ...[
              const SizedBox(height: 12),
              _AdviceCard(advice: _advice, onTap: _openSpace),
            ],
            const SizedBox(height: 6),
            Expanded(
              child: Stack(
                children: [
                  list,
                  if (_drilling) const Positioned.fill(child: _Drilling()),
                ],
              ),
            ),
          ],
        ),
      );
      if (!aside) return main;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: main),
          Container(
            width: 448,
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
            decoration: BoxDecoration(
              color: ui.surface,
              border: Border(left: BorderSide(color: ui.hairline)),
            ),
            child: SpacePanel(
              advice: _advice,
              nameFor: _systemName,
              fill: true,
            ),
          ),
        ],
      );
    });
  }
}

/// Dims a level while the next one loads.
class _Drilling extends StatelessWidget {
  const _Drilling();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.ui.background.withValues(alpha: 0.7),
    child: const Center(child: CircularProgressIndicator()),
  );
}

/// A phone level's first line: what it lists, and the total size.
class _PhoneTotal extends StatelessWidget {
  final String label;
  final int bytes;
  const _PhoneTotal({required this.label, required this.bytes});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Row(
      children: [
        Expanded(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
        ),
        const SizedBox(width: 8),
        Text(formatBytes(bytes),
            style: ui.mono.copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

/// The phone's root level: the total, the space to free in one line, then
/// a tall row per system with its full name, game count and size bar.
class _PhoneSystems extends StatelessWidget {
  final List<TreemapItem> items;
  final int total;
  final int biggest;
  final String Function(String path) nameFor;
  final Map<String, int?> consoleIds;
  final Map<String, int> gameCounts;
  final List<SpaceAdvice> advice;
  final void Function(TreemapItem item) onOpen;
  final VoidCallback onAdvice;

  const _PhoneSystems({
    required this.items,
    required this.total,
    required this.biggest,
    required this.nameFor,
    required this.consoleIds,
    required this.gameCounts,
    required this.advice,
    required this.onOpen,
    required this.onAdvice,
  });

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.symmetric(vertical: 12),
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _PhoneTotal(
          label: StorageStrings.systemsLargestFirst(items.length),
          bytes: total,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: _AdviceCard(advice: advice, onTap: onAdvice),
      ),
      const SizedBox(height: 8),
      for (final it in items) _row(context, it),
    ],
  );

  Widget _row(BuildContext context, TreemapItem it) {
    final ui = context.ui;
    final path = it.path;
    final name = path == null ? it.label : nameFor(path);
    final games = gameCounts[path];
    final folder = path == null ? null : p.basename(path);
    final note = [
      if (folder != null && folder.toLowerCase() != name.toLowerCase()) folder,
      if (games != null) HomeStrings.gameCount(games),
    ].join(CommonStrings.listSep);
    return UiFocusZoom(
      child: InkWell(
        onTap: path == null ? null : () => onOpen(it),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: ui.hairline)),
          ),
          child: Row(
            children: [
              ConsoleLogoPlate(
                  consoleId: consoleIds[path], width: 64, height: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.body
                                  .copyWith(fontWeight: FontWeight.w600)),
                        ),
                        const SizedBox(width: 8),
                        Text(formatBytes(it.bytes),
                            style: ui.mono.copyWith(
                                fontSize: 13, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    if (note.isNotEmpty)
                      Text(note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                              fontSize: 13, height: 18 / 13, color: ui.muted)),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: it.bytes / biggest,
                        minHeight: 6,
                        color: ui.progress,
                        backgroundColor: ui.trough,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(Icons.chevron_right, size: 18, color: ui.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The space that can be freed in one line; a tap opens the full list.
class _AdviceCard extends StatelessWidget {
  final List<SpaceAdvice> advice;
  final VoidCallback onTap;
  const _AdviceCard({required this.advice, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final doable = freeingSpace(advice);
    final combining = advice.where((a) => a.action == SpaceAction.combine);
    final saving = doable.fold(0, (s, r) => s + r.saving);
    final (games, fixable) = spaceGames(doable);
    final systems = {for (final r in doable) r.systemPath}.length;
    return UiCard(
      onTap: onTap,
      flourish: FocusFlourish.none,
      borderColor: ui.hairline,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    saving == 0
                        ? StorageStrings.freeUpSpace
                        : StorageStrings.couldFree(formatBytes(saving)),
                    style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                Text(
                    doable.isEmpty
                        ? (advice.length == combining.length
                            ? StorageStrings.nothingToFree
                            : StorageStrings.convertOnComputer)
                        : games == 0
                            ? StorageStrings.onlyFixable(fixable)
                            : StorageStrings.gamesInSystems(games, systems),
                    style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
                for (final r in combining)
                  Text(
                      StorageStrings.combineRow(r.items.length,
                          r.items.fold(0, (s, i) => s + i.files.length)),
                      style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Icon(Icons.chevron_right, size: 20, color: ui.muted),
        ],
      ),
    );
  }
}

/// Stand-in thumbnail for a row with no picture of its own: a glyph on a
/// plate, so the slot reads as filled rather than missing.
class _Glyph extends StatelessWidget {
  final IconData icon;
  const _Glyph(this.icon);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ui.surface,
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.hairline, width: ui.borderWidth),
      ),
      child: Icon(icon, size: 18, color: ui.muted),
    );
  }
}
