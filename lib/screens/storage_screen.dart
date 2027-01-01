import 'dart:async' show Timer;
import 'dart:io' show File;

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import '../models/folder_stats.dart' show formatBytes;
import '../models/rom_result.dart';
import '../models/rom_row.dart';
import '../services/file_actions.dart';
import '../services/disc_grouping.dart';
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
import '../services/switch_keys.dart' show switchKeysPath;
import '../services/title_parts.dart' show titlePartLabels;
import '../theme/ui_tokens.dart';
import '../widgets/app_shell.dart' show kStorageDest, shellTabBack;
import '../widgets/folder_card.dart' show ConsoleLogoPlate;
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/game_detail_dialog.dart';
import '../widgets/ui/ui_focusable.dart';
import '../widgets/ui/ui_segmented.dart';
import '../widgets/ra_image.dart';
import '../widgets/rom_list_view.dart';
import '../widgets/rom_row_tile.dart' show storageSizeWidth;
import '../widgets/rom_tools_panel.dart';
import '../widgets/row_display.dart';
import '../widgets/storage_history_panel.dart';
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

enum _Tab { sizes, tools, history }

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
  // What ROM tools can do, per system.
  List<SpaceAdvice> _advice = const [];
  // Resolved game per file path → its RA icon in the left gutter. Null value =
  // looked up, no match.
  final Map<String, RomResult?> _fileRoms = {};
  bool _loading = true;
  bool _drilling = false;
  _Tab _tab = _Tab.sizes;
  SpaceAction? _tool;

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
    // The search for what ROM tools can do walks in a second isolate at the same time.
    final (sizes, advice) = await (
      compute<(List<String>, StorageFilter), Map<String, int>>(
          systemSizes, ([for (final s in summaries) s.systemPath], filter)),
      compute(
          findSpaceWithKeys,
          // Only before there is anything to press, so nothing can be running.
          (
            (
              consoleIds,
              filter,
              cleanUp: _loading && !SpaceWorker.instance.running
            ),
            await switchKeysPath()
          )),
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
      _advice = advice;
      _stack
        ..clear()
        ..add(_Level(StorageStrings.allSystems, items));
      _loading = false;
    });
  }

  Future<void> _drill(TreemapItem item) async {
    if (item.path == null || _drilling) return;
    if (item.parts != null) {
      setState(() => _stack.add(_Level(item.label, item.parts!)));
      return;
    }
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
        _stack.add(_Level(title, _byGame(kids)));
      });
    } else {
      setState(() => _drilling = false);
      // A leaf with no children is a file: open the game popup if it maps to a
      // scanned game, otherwise just reveal it in Explorer.
      await _openFile(item.path!);
    }
  }

  /// [items] with the files of one game (discs, updates, DLC) as one row.
  List<TreemapItem> _byGame(List<TreemapItem> items) {
    final files = {
      for (final it in items)
        if (it.isFile && it.path != null) it.path!: it,
    };
    final groups = groupDiscs([
      for (final it in files.values)
        _fileRoms[it.path] ??
            RomResult(filePath: it.path!, fileName: it.label),
    ]);
    final names = [for (final g in groups) RomRow.fromGroup(g).title];
    return [
      for (final it in items)
        if (!files.containsKey(it.path)) it,
      for (final (i, g) in groups.indexed)
        if (g.isMultiDisc)
          _game(names[i], [
            for (final (d, label) in _partLabels(g))
              TreemapItem(d.fileName, files[d.filePath]!.bytes,
                  path: d.filePath, isFile: true, note: label),
          ])
        else
          TreemapItem(names[i], files[g.discs.single.filePath]!.bytes,
              path: g.discs.single.filePath,
              isFile: true,
              // Two rows with one name are told apart by their files.
              note: names.where((n) => n == names[i]).length > 1
                  ? g.discs.single.fileName
                  : StorageStrings.fileCount(1)),
    ];
  }

  List<(RomResult, String?)> _partLabels(DiscGroup g) {
    final labels = g.isTitle
        ? titlePartLabels([for (final d in g.discs) d.filePath])
        : null;
    return [for (final (i, d) in g.discs.indexed) (d, labels?[i])];
  }

  TreemapItem _game(String name, List<TreemapItem> parts) => TreemapItem(
      name, parts.fold(0, (sum, part) => sum + part.bytes),
      path: parts.firstOrNull?.path,
      isFile: true,
      parts: parts,
      note: StorageStrings.fileCount(parts.length));

  // What a delete removed, until the list is through with all its rows.
  final Map<String, int> _deleted = {};

  Future<bool> _delete(RomRow row, _Level level) async {
    final item = level.items.firstWhere((it) => it.path == row.filePath);
    var all = true;
    for (final file in item.parts ?? [item]) {
      if (await _lib.deleteRom(file.path!)) {
        _deleted[file.path!] = file.bytes;
      } else {
        all = false;
      }
    }
    return all;
  }

  // Takes the deleted files off every open level, so the totals above a folder
  // or a game drop too.
  void _dropDeleted() => setState(() {
        for (final level in _stack) {
          final left = [
            for (final it in level.items)
              if (it.parts != null)
                _game(it.label, [
                  for (final part in it.parts!)
                    if (!_deleted.containsKey(part.path)) part,
                ])
              else if (!it.isFile && it.path != null)
                TreemapItem(
                    it.label,
                    it.bytes -
                        _deleted.entries
                            .where((d) => p.isWithin(it.path!, d.key))
                            .fold(0, (sum, d) => sum + d.value),
                    path: it.path)
              else if (!_deleted.containsKey(it.path))
                it,
          ];
          level.items
            ..clear()
            ..addAll(left.where((it) => it.parts?.isNotEmpty ?? true))
            ..sort((a, b) => b.bytes - a.bytes);
        }
        _deleted.clear();
      });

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
    if (_tab == _Tab.tools && _tool != null && !context.hasSideMenuLayout) {
      setState(() => _tool = null);
      return true;
    }
    if (_tab != _Tab.sizes || _stack.length <= 1) return false;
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

  // The row over the list: the current level's total in the column its rows'
  // sizes use, then the tappable path. Every crumb but the last jumps back to
  // that level; the total drops as rows are deleted.
  Widget _breadcrumb(_Level level) {
    final ui = context.ui;
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          SizedBox(
            width: storageSizeWidth(context),
            child: Text(formatBytes(level.total),
                textAlign: TextAlign.right,
                maxLines: 1,
                style: ui.mono.copyWith(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 14),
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
                  const SizedBox(width: 12),
                  Text(
                      _stack.length > 1
                          ? StorageStrings.largestFirstShort
                          : offlineFoldersListenable.value.isEmpty
                              ? StorageStrings.largestFirst
                              : StorageStrings.offlineSkipped,
                      style: ui.body.copyWith(color: ui.muted)),
                ],
              ),
            ),
          ),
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
    final phone = !context.hasSideMenuLayout;
    final Widget body;
    if (_tab == _Tab.history) {
      body = Padding(
        padding: phone
            ? const EdgeInsets.fromLTRB(16, 12, 16, 0)
            : const EdgeInsets.fromLTRB(29, 16, 24, 0),
        child: StorageHistoryPanel(
          library: _lib,
          nameFor: _systemName,
          consoleIds: _consoleIds,
        ),
      );
    } else if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_tab == _Tab.tools) {
      body = RomToolsPanel(
        library: _lib,
        advice: _advice,
        nameFor: _systemName,
        open: _tool,
        onOpen: (tool) => setState(() => _tool = tool),
        onKeysChanged: _load,
      );
    } else if (_stack.last.items.every((i) => i.bytes == 0)) {
      body = Center(
        child: Text(StorageStrings.noScannedSizes,
            style: ui.body.copyWith(color: ui.muted)),
      );
    } else {
      body = _levelView(_stack.last);
    }
    final tabs = UiSegmented<_Tab>(
      value: _tab,
      expand: phone,
      segments: const [
        (value: _Tab.sizes, label: StorageStrings.sizes, icon: null),
        (value: _Tab.tools, label: StorageStrings.romTools, icon: null),
        (value: _Tab.history, label: StorageStrings.history, icon: null),
      ],
      onChanged: (t) {
        setState(() => _tab = t);
        // What was done meanwhile, held back for an open folder.
        if (t == _Tab.tools && _filtersDirty) {
          _filtersDirty = false;
          _load();
        }
      },
    );
    if (phone) {
      final tool = _tab == _Tab.tools && !_loading ? _tool : null;
      final folder = _tab == _Tab.sizes && _stack.length > 1;
      final open = folder || tool != null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PhoneHeader(
            title: tool != null
                ? romToolName(tool)
                : folder
                    ? _stack.last.title
                    : ShellStrings.navStorage,
            // The folders above this one.
            eyebrow: open
                ? [
                    ShellStrings.navStorage,
                    if (folder)
                      for (final l in _stack.sublist(1, _stack.length - 1))
                        l.title,
                  ].join(CommonStrings.pathSep)
                : null,
            onBack: open ? _back : null,
          ),
          if (!open)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: tabs,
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
          titleTrailing: tabs,
          subtitle: _tab != _Tab.sizes || root == null || root.total == 0
              ? null
              : StorageStrings.headerSummary(
                  formatBytes(root.total), root.items.length),
        ),
        Expanded(child: body),
      ],
    );
  }

  Widget _levelView(_Level level) {
    final phone = !context.hasSideMenuLayout;
    final isRoot = _stack.length == 1;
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
              : (isFile && it.parts == null
                  ? () => _openFile(it.path!)
                  : () => _drill(it))));
      leadings.add(_leadingFor(it, isRoot: isRoot, isFile: isFile));
    }
    final list = RomListView(
      rows: rows,
      leadings: leadings,
      display: RowDisplay.storage,
      store: _playlists,
      enableSelection: true,
      onDeleteRow: (r) => _delete(r, level),
      onRowsRemoved: (_) => _dropDeleted(),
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
                    onOpen: _drill,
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(29, 16, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 10, 0),
            child: _breadcrumb(level),
          ),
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

/// A phone level's first line: the total size, and what it lists.
class _PhoneTotal extends StatelessWidget {
  final String label;
  final int bytes;
  const _PhoneTotal({required this.label, required this.bytes});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Row(
      children: [
        SizedBox(
          width: storageSizeWidth(context),
          child: Text(formatBytes(bytes),
              textAlign: TextAlign.right,
              maxLines: 1,
              style: ui.mono.copyWith(fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui.body.copyWith(color: ui.muted)),
        ),
      ],
    );
  }
}

/// The phone's root level: the total, then
/// a tall row per system with its size, full name and size bar.
class _PhoneSystems extends StatelessWidget {
  final List<TreemapItem> items;
  final int total;
  final int biggest;
  final String Function(String path) nameFor;
  final Map<String, int?> consoleIds;
  final void Function(TreemapItem item) onOpen;

  const _PhoneSystems({
    required this.items,
    required this.total,
    required this.biggest,
    required this.nameFor,
    required this.consoleIds,
    required this.onOpen,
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
      const SizedBox(height: 8),
      for (final it in items) _row(context, it),
    ],
  );

  Widget _row(BuildContext context, TreemapItem it) {
    final ui = context.ui;
    final path = it.path;
    final name = path == null ? it.label : nameFor(path);
    return UiFocusZoom(
      child: InkWell(
        onTap: path == null ? null : () => onOpen(it),
        child: Container(
          constraints: const BoxConstraints(minHeight: 66),
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: ui.hairline)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: storageSizeWidth(context),
                child: Text(formatBytes(it.bytes),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    style: ui.mono.copyWith(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              ConsoleLogoPlate(
                  consoleId: consoleIds[path], width: 56, height: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.body.copyWith(fontWeight: FontWeight.w600)),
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
