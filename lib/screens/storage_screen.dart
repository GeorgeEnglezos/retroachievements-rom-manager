import 'dart:async' show Timer;
import 'dart:io' show File;

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import '../models/folder_stats.dart' show formatBytes;
import '../models/rom_result.dart';
import '../models/rom_row.dart';
import '../services/file_actions.dart';
import '../services/disc_formats.dart';
import '../services/display_name.dart';
import '../services/game_lookup.dart';
import '../services/library.dart';
import '../services/playlist_store.dart';
import '../services/scan_settings.dart';
import '../services/settings_bus.dart';
import '../services/scraper/scraped_store.dart';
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
import '../widgets/ui/ui_panel.dart';
import '../widgets/ui/ui_sheet.dart';
import '../widgets/ra_image.dart';
import '../widgets/rom_list_view.dart';
import '../widgets/row_display.dart';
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
  // Root-level system path → its uncompressed disc images (advice only).
  Map<String, ({int games, int bytes})> _discAdvice = {};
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
    settingsChanged.addListener(_onFiltersChanged);
    nameModeListenable.addListener(_onNameModeChanged);
    shellTabBack[kStorageDest] = _back;
    _load();
  }

  @override
  void dispose() {
    _lib.removeListener(_onIndexChanged);
    settingsChanged.removeListener(_onFiltersChanged);
    nameModeListenable.removeListener(_onNameModeChanged);
    if (shellTabBack[kStorageDest] == _back) shellTabBack.remove(kStorageDest);
    _filterDebounce?.cancel();
    super.dispose();
  }

  // A scan wrote new summaries; re-read. Only refresh at the root level so an
  // active drill-down isn't reset.
  void _onIndexChanged() {
    if (!mounted || _stack.length > 1) return;
    _load();
  }

  // System rows show the display name, which the Settings tab can switch.
  void _onNameModeChanged() => setState(() {});

  // A system folder's label, matching its Library tile.
  String _systemName(String path) => displayNameFor(
      mode: nameModeListenable.value,
      consoleId: _consoleIds[path],
      folderPaths: [path]);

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

  Future<void> _load() async {
    final summaries = await _lib.summaries();
    final filter = await _filter();
    final consoleIds = <String, int?>{
      for (final s in summaries)
        s.systemPath: await ScanSettings.consoleIdForFolder(s.systemPath),
    };
    // Measure filtered on-disk size per system (off the UI isolate) so totals
    // match the drill-down, not just the matched-ROM bytes in each summary.
    // The disc advisor walks in a second isolate at the same time.
    final (sizes, advice) = await (
      compute<(List<String>, StorageFilter), Map<String, int>>(
          systemSizes, ([for (final s in summaries) s.systemPath], filter)),
      compute<(Map<String, int?>, StorageFilter),
              Map<String, ({int games, int bytes})>>(
          uncompressedDiscs, (consoleIds, filter)),
    ).wait;
    final items = [
      for (final s in summaries)
        TreemapItem(p.basename(s.systemPath), sizes[s.systemPath] ?? 0,
            path: s.systemPath),
    ];
    if (!mounted) return;
    setState(() {
      _consoleIds = consoleIds;
      _gameCounts = {for (final s in summaries) s.systemPath: s.titles};
      _discAdvice = advice;
      _stack
        ..clear()
        ..add(_Level(StorageStrings.allSystems, items));
      _loading = false;
    });
  }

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
                    Text(StorageStrings.largestFirst,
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
                  folder.toLowerCase() != system!.toLowerCase()
              ? folder
              : null,
          onTap: it.path == null
              ? null
              : (isFile ? () => _openFile(it.path!) : () => _drill(it))));
      leadings.add(_leadingFor(it, isRoot: isRoot, isFile: isFile));
    }
    final advice = compressionAdvice(_discAdvice, _consoleIds);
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
                    advice: advice,
                    onOpen: _drill,
                    onAdvice: () => showUiSheet<void>(
                      context,
                      (_) => UiSheet(
                        title: StorageStrings.compressionTitle,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                          child: _CompressionAdvisor(
                            rows: advice,
                            nameFor: _systemName,
                            consoleIds: _consoleIds,
                            titled: false,
                          ),
                        ),
                      ),
                    ),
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
      // The advisor stands beside the list when the window has room for both,
      // above it otherwise (capped so short windows keep room for the list).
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
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight / 3),
                child: UiPanel(
                  child: _CompressionAdvisor(
                    rows: advice,
                    nameFor: _systemName,
                    consoleIds: _consoleIds,
                  ),
                ),
              ),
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
            width: 400,
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
            decoration: BoxDecoration(
              color: ui.surface,
              border: Border(left: BorderSide(color: ui.hairline)),
            ),
            child: _CompressionAdvisor(
              rows: advice,
              nameFor: _systemName,
              consoleIds: _consoleIds,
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

/// The phone's root level: the total, the compression saving in one line, then
/// a tall row per system with its full name, game count and size bar.
class _PhoneSystems extends StatelessWidget {
  final List<TreemapItem> items;
  final int total;
  final int biggest;
  final String Function(String path) nameFor;
  final Map<String, int?> consoleIds;
  final Map<String, int> gameCounts;
  final List<CompressionAdvice> advice;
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
      if (advice.isNotEmpty)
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

/// The compression advice in one line; a tap opens the full list.
class _AdviceCard extends StatelessWidget {
  final List<CompressionAdvice> advice;
  final VoidCallback onTap;
  const _AdviceCard({required this.advice, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final saving = advice.fold(0, (s, r) => s + r.saving);
    final games = advice.fold(0, (s, r) => s + r.games);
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
                Text(StorageStrings.couldFree(formatBytes(saving)),
                    style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                Text(StorageStrings.gamesInSystems(games, advice.length),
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

/// Per system: how many raw disc images, their size, the format to convert
/// to and the rough saving, under the library-wide total. Advice only;
/// nothing is converted here. [fill] lays it out for the full-height side
/// panel, with the estimates note pinned to the bottom.
class _CompressionAdvisor extends StatelessWidget {
  final List<CompressionAdvice> rows;
  final String Function(String path) nameFor;
  final Map<String, int?> consoleIds;
  final bool fill;

  /// Off in the phone sheet, whose own bar carries the title.
  final bool titled;

  const _CompressionAdvisor({
    required this.rows,
    required this.nameFor,
    required this.consoleIds,
    this.fill = false,
    this.titled = true,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final saving = rows.fold(0, (s, r) => s + r.saving);
    final games = rows.fold(0, (s, r) => s + r.games);
    final widest = rows.fold(0, (m, r) => r.bytes > m ? r.bytes : m);
    final muted = ui.body.copyWith(color: ui.muted);
    final note = Container(
      padding: const EdgeInsets.only(top: 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: Text(StorageStrings.estimates,
          style: ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted)),
    );
    final top = <Widget>[
      if (titled) ...[
        Text(StorageStrings.compressionTitle,
            style: ui.body.copyWith(
                fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
      ],
      Text(StorageStrings.compressionHint, style: muted),
      const SizedBox(height: 18),
      if (rows.isEmpty)
        Text(StorageStrings.noUncompressedDiscs, style: muted)
      else ...[
        Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            border: Border.symmetric(
                horizontal: BorderSide(color: ui.hairline)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(formatBytes(saving),
                  style: ui.mono.copyWith(
                      fontSize: 34,
                      height: 38 / 34,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.68)),
              Text(StorageStrings.couldBeFreed(rows.length, games),
                  style: muted),
              const SizedBox(height: 10),
              Wrap(
                spacing: 18,
                runSpacing: 4,
                children: [
                  _Legend(color: ui.trough, label: StorageStrings.sizeAfter),
                  _Legend(color: ui.progress, label: StorageStrings.spaceSaved),
                ],
              ),
            ],
          ),
        ),
        for (var i = 0; i < rows.length; i++)
          _AdviceRow(
            row: rows[i],
            name: nameFor(rows[i].path),
            consoleId: consoleIds[rows[i].path],
            widest: widest,
            last: i == rows.length - 1,
          ),
      ],
    ];
    if (!fill) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...top, const SizedBox(height: 14), note],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: top,
            ),
          ),
        ),
        note,
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 7),
        Text(label, style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
      ],
    );
  }
}

/// One system in the advisor: its logo, name and saving, what it holds and
/// the target format, and a bar of its size (after converting, then saved)
/// against the biggest system's.
class _AdviceRow extends StatelessWidget {
  final CompressionAdvice row;
  final String name;
  final int? consoleId;
  final int widest;
  final bool last;

  const _AdviceRow({
    required this.row,
    required this.name,
    required this.consoleId,
    required this.widest,
    required this.last,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final strong = ui.body.copyWith(fontWeight: FontWeight.w600);
    final scale = widest == 0 ? 0.0 : row.bytes / widest;
    final savedShare = row.bytes == 0 ? 0.0 : row.saving / row.bytes;
    final detail = StorageStrings.compressionRow(
          row.games,
          formatBytes(row.bytes),
          row.target == DiscTarget.chd ? StorageStrings.chd : StorageStrings.rvz,
        ) +
        (consoleId == DiscFormats.wiiConsoleId ? StorageStrings.wiiRvzNote : '');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: ui.hairline)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConsoleLogoPlate(
              consoleId: consoleId, width: 56, height: 32, outlined: true),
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
                          style: strong),
                    ),
                    const SizedBox(width: 8),
                    Text(StorageStrings.save(formatBytes(row.saving)),
                        style: ui.mono.copyWith(fontWeight: FontWeight.w700)),
                  ],
                ),
                Text(detail, style: ui.body.copyWith(color: ui.muted)),
                const SizedBox(height: 8),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: scale.clamp(0.0, 1.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: SizedBox(
                      height: 10,
                      // Stretch: a childless ColoredBox takes the smallest
                      // height it is allowed, which is zero in a plain Row.
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: (1000 * (1 - savedShare)).round(),
                            child: ColoredBox(color: ui.trough),
                          ),
                          Expanded(
                            flex: (1000 * savedShare).round(),
                            child: ColoredBox(color: ui.progress),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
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
