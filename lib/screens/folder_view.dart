import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/fetch_plan.dart';
import '../models/rom_result.dart';
import '../services/duplicate_finder.dart';
import '../services/fetch_engine.dart';
import '../services/fetch_pipeline.dart';
import '../services/fetch_run.dart';
import '../services/scan_run.dart';
import '../services/game_lookup.dart';
import '../services/log_service.dart';
import '../services/ra_cache.dart';
import '../services/ra_service.dart';
import '../services/scan_settings.dart';
import '../services/app_mode.dart';
import '../services/console_map.dart';
import '../services/file_actions.dart';
import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/play_view.dart';
import '../services/playlist_store.dart';
import '../services/pref_keys.dart';
import '../services/scraper/scraped_store.dart';
import '../models/system_data.dart';
import '../models/game_entry.dart';
import '../models/user_progress.dart';
import '../services/disc_decompressor.dart';
import '../services/disc_formats.dart';
import '../services/rom_entry.dart';
import '../services/rom_filter.dart';
import '../services/least_played_score.dart';
import '../services/disc_grouping.dart';
import '../models/folder_sort.dart';
import '../models/rom_row.dart';
import '../models/rom_group.dart';
import '../services/filter_panel_pref.dart';
import '../widgets/android_disc_hashing_dialog.dart';
import '../widgets/hide_while_typing.dart';
import '../widgets/filter_panel.dart';
import '../widgets/page_header.dart';
import '../widgets/page_back_crumb.dart';
import '../widgets/phone_header.dart';
import '../widgets/side_menu_frame.dart';
import '../widgets/app_shell.dart';
import '../widgets/folder_toolbar.dart';
import '../widgets/fetch_fab.dart';
import '../widgets/fetch_tasks_dialog.dart';
import '../widgets/game_detail_dialog.dart';
import '../widgets/row_display.dart';
import '../widgets/require_credentials.dart';
import '../widgets/rom_list_view.dart';
import '../widgets/space_dialogs.dart' show mustWait;
import '../theme/ui_tokens.dart';
import '../strings.dart';

/// The header width from which the RA game list link shows its full label
/// beside the title and the subtitle.
const _fullRaLinkMinWidth = 1500.0;

class _GroupHeader {
  final Color color;
  final int count;
  const _GroupHeader({required this.color, required this.count});
}

class FolderView extends StatefulWidget {
  final List<String> folderPaths;
  final String title;
  final int? consoleId;
  final Set<String> enabledExtensions;
  // Injectable for tests; defaults to the shared instance.
  final Library? library;
  // The cross-system "All games" view turns this off: fetch/hash actions are
  // unsound across mixed consoles.
  final bool showActions;

  const FolderView({
    super.key,
    required this.folderPaths,
    required this.title,
    this.consoleId,
    required this.enabledExtensions,
    this.library,
    this.showActions = true,
  });

  @override
  State<FolderView> createState() => _FolderViewState();
}

class _FolderViewState extends State<FolderView> {
  final List<RomResult> _roms = [];
  RomFilter _filter = const RomFilter();
  final PlaylistStore _playlistStore = PlaylistStore();
  late final Library _lib = widget.library ?? Library.instance;
  final Map<String, SystemData> _systemData = {};
  int _seenReplaced = 0;
  List<Playlist> _playlists = [];
  Map<String, Set<String>> _membership = {};
  bool _loading = true;
  // False for a single non-RA folder; hides the fetch/hash Actions button.
  bool _raSupported = true;
  FolderSort _folderSort = FolderSort.alphabetical;
  bool _sortAscending = true;
  bool _gridView = false;
  double _gridSize = FolderToolbar.gridSizeDefault;
  // The layout actually drawn. Play mode can pin it, in which case the toolbar
  // toggle is hidden and _gridView keeps whatever cleaning last chose.
  bool get _effectiveGrid => switch (playView.layout) {
    PlayLayout.follow => _gridView,
    PlayLayout.list => false,
    PlayLayout.grid => true,
  };
  // Sort override; a flag (not a FolderSort) so toggling off restores the
  // previous sort.
  bool _hot = false;
  // Keeps the toolbar, and the sheet it may have open, across a rotation.
  final _toolbarKey = GlobalKey();

  List<String> get _availableGenres => availableGenres(_roms);
  List<String> get _availableTags => availableTags(_roms);
  List<RomResult> get _visibleRoms =>
      _oneOfEach(visibleRoms(_roms, _filter, _membership));

  // One copy of each game while the mode hides duplicates.
  List<RomResult> _oneOfEach(List<RomResult> roms) =>
      playView.duplicates || _filter.onlyDuplicates
          ? roms
          : withoutDuplicates(roms);

  List<RomResult> get _sortedRoms => sortRoms(
    _visibleRoms,
    sort: _folderSort,
    ascending: _sortAscending,
    hot: _hot,
  );

  bool get _anyDuplicates => playView.duplicates && _roms.any((r) => r.duplicateGroupId != null);
  bool get _anyProgress => _roms.any((r) => r.earnedAchievements != null);

  // Applies the dismissed-duplicate pairs stored in each system's file.
  void _applyDismissalsFromData(List<RomResult> roms) {
    final pairs = <String>{};
    for (final data in _systemData.values) {
      pairs.addAll(data.dismissedDuplicatePairs);
    }
    bool dismissed(String a, String b) => pairs.contains(_pairKey(a, b));
    final byGroup = <int, List<RomResult>>{};
    for (final r in roms) {
      if (r.duplicateGroupId != null) {
        byGroup.putIfAbsent(r.duplicateGroupId!, () => []).add(r);
      }
    }
    for (final group in byGroup.values) {
      for (final r in group) {
        final others = group.where((o) => o != r);
        if (others.every((o) => dismissed(r.filePath, o.filePath))) {
          r.duplicateGroupId = null;
        }
      }
    }
  }

  // Dismisses the ROM's pairing with every other group member.
  Future<void> _onDismissSingle(RomResult rom) async {
    if (rom.duplicateGroupId == null) return;
    final others = _roms
        .where((r) => r != rom && r.duplicateGroupId == rom.duplicateGroupId)
        .map((r) => r.filePath);
    _addDismissedPairs([for (final o in others) _pairKey(rom.filePath, o)]);
    await _persistAndReapplyDismissals();
  }

  String _pairKey(String a, String b) {
    final sorted = [a, b]..sort();
    return '${sorted[0]}|${sorted[1]}';
  }

  void _addDismissedPairs(List<String> keys) {
    for (final sysPath in widget.folderPaths) {
      final data = _systemData[sysPath];
      if (data == null) continue;
      for (final k in keys) {
        final parts = k.split('|');
        if (parts.every((path) => p.isWithin(sysPath, path))) {
          data.dismissedDuplicatePairs.add(k);
        }
      }
    }
  }

  Future<void> _persistAll() async {
    for (final sysPath in widget.folderPaths) {
      await _persistSystem(sysPath);
    }
  }

  Future<void> _persistAndReapplyDismissals() async {
    assignDuplicateGroups(_roms);
    _applyDismissalsFromData(_roms);
    await _persistAll();
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _seenReplaced = _lib.replacedCount;
    _lib.addListener(_onLibraryChanged);
    appModeListenable.addListener(_onModeChanged);
    _loadPersisted();
    _loadPlaylists();
    _loadSortPref();
    loadFilterPanelHidden();
  }

  @override
  void dispose() {
    _lib.removeListener(_onLibraryChanged);
    appModeListenable.removeListener(_onModeChanged);
    super.dispose();
  }

  // This view stays alive under Settings, so a mode switch must redraw it
  // (Kiosk drops the update button).
  void _onModeChanged() {
    if (mounted) setState(() {});
  }

  // Only a wipe reloads, or games being trimmed or converted: this view saves
  // to the library itself mid-fetch, so reloading on every save would swap the
  // ROM list out from under the fetch. Without it, the stale _systemData would
  // be saved straight back.
  void _onLibraryChanged() {
    if (_lib.replacedCount == _seenReplaced) return;
    _seenReplaced = _lib.replacedCount;
    _systemData.clear();
    _loadPersisted();
  }

  Future<void> _loadSortPref() async {
    final prefs = await SharedPreferences.getInstance();
    final v = FolderSort.values
        .asNameMap()[prefs.getString(PrefKeys.folderSort)];
    final asc = prefs.getBool(PrefKeys.folderSortAsc) ?? true;
    final grid = prefs.getBool(PrefKeys.folderGridView) ?? false;
    final size =
        prefs.getDouble(PrefKeys.folderGridSize) ??
        FolderToolbar.gridSizeDefault;
    if (mounted) {
      setState(() {
        if (v != null) _folderSort = v;
        _sortAscending = asc;
        _gridView = grid;
        _gridSize = size.clamp(
          FolderToolbar.gridSizeMin,
          FolderToolbar.gridSizeMax,
        );
      });
    }
  }

  Future<void> _loadPlaylists() async {
    _playlists = await _playlistStore.all();
    _membership = playlistMembership(_playlists);
    if (mounted) setState(() {});
  }

  // The system folder holding [path], or null when none of this view's do.
  String? _systemFolderOf(String path) =>
      widget.folderPaths.where((s) => p.isWithin(s, path)).firstOrNull;

  // Passed-in id (combined views) or resolved from the folder name/override.
  Future<int?> _resolveConsoleId() async =>
      widget.consoleId ??
      await ScanSettings.consoleIdForFolder(widget.folderPaths.first);

  // One file read per system; the directory is still listed so outside
  // changes surface.
  Future<void> _loadPersisted() async {
    final files = [
      for (final path in widget.folderPaths)
        ...await _lib.filesIn(path, widget.enabledExtensions),
    ];

    await _lib.readHeaders([for (final f in files) f.path]);

    final entryByPath = <String, GameEntry>{};
    final consoleIdByPath = <String, int?>{};
    for (final sysPath in widget.folderPaths) {
      final data = await _lib.load(sysPath);
      _systemData[sysPath] = data;
      consoleIdByPath[sysPath] =
          widget.consoleId ?? await ScanSettings.consoleIdForFolder(sysPath);
      for (final g in data.games) {
        entryByPath[g.filePath] = g;
      }
    }

    // If no folder in this view is on RA, nothing here can be fetched. Hide the
    // Actions button. (Mixed views keep it: some ROMs are still fetchable.)
    _raSupported = widget.folderPaths.any(
      (path) => ConsoleMap.isRaSupported(consoleIdByPath[path]),
    );


    // Each game's stale-hash check uses its own folder's current console, so a
    // mixed-console view ("All games") doesn't judge every game by one console
    // and mislabel other systems' unsupported games as not-fetched.
    int? consoleForFile(String path) {
      final sysPath = _systemFolderOf(path);
      return sysPath == null ? widget.consoleId : consoleIdByPath[sysPath];
    }

    final roms = <RomResult>[];
    for (final f in files) {
      final entry = entryByPath[f.path];
      final fileConsoleId = consoleForFile(f.path);
      final rom = entry == null
          ? (RomResult(filePath: f.path, fileName: p.basename(f.path))
              ..consoleId = fileConsoleId
              ..consoleName = ConsoleMap.nameFor(fileConsoleId)
              ..status = ConsoleMap.isRaSupported(fileConsoleId)
                  ? RomStatus.notFetched
                  : RomStatus.localOnly)
          : romFromEntry(entry, consoleId: fileConsoleId);
      rom.fileSize = f.size; // listing is fresher than the persisted size
      roms.add(rom);
    }
    assignDuplicateGroups(roms);
    _applyDismissalsFromData(roms);
    if (!mounted) return;
    setState(() {
      _roms
        ..clear()
        ..addAll(roms);
      _loading = false;
    });
  }

  // Saves a system's file from the in-memory _roms and updates the index.
  Future<void> _persistSystem(String systemPath) async {
    final existing = _systemData[systemPath];
    final consoleId =
        widget.consoleId ?? await ScanSettings.consoleIdForFolder(systemPath);
    // The library's copy, not _systemData: the detail dialog saves achievement
    // lists straight to the library, which this view's snapshot never sees.
    final stored = {
      for (final g in (await _lib.load(systemPath)).games) g.filePath: g,
    };
    final data = SystemData(
      systemId: existing?.systemId ?? '',
      systemPath: systemPath,
      consoleId: consoleId,
      games: [
        for (final r in _roms.where((r) => p.isWithin(systemPath, r.filePath)))
          entryFromRom(r, stored[r.filePath]),
      ],
      dismissedDuplicatePairs: existing?.dismissedDuplicatePairs ?? <String>{},
    );
    _systemData[systemPath] = await _lib.save(data);
  }

  Future<void> _showTaskDialog() async {
    // The home sweep may already own the bar; a second run would write the same
    // SystemData from under it. The FAB disables on this too, but the dialog can
    // outlive the press that opened it.
    if (ScanRun.busy) return;
    final plan = await showFetchTasksDialog(context, global: false);
    if (plan == null || !mounted) return;
    // A drive may have been unplugged since this page opened.
    await _lib.refreshMissingSystems();
    if (!mounted) return;
    final away = widget.folderPaths.where(isOffline).toList();
    if (away.isNotEmpty && plan.match) {
      setState(() {}); // the rows say so too
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(LibraryStrings.notScannedOffline(
              {for (final f in away) libraryFolderAround(f)}.toList())),
        ),
      );
    }
    // Phase one, local and free: pick up files added or removed since the last
    // run so the scan below sees them.
    if (plan.refresh) {
      await _refreshFiles();
      if (!mounted) return;
    }
    await _runFetch(plan);
  }

  // This console's game list on RetroAchievements, in the browser.
  Future<void> _openRaSystemGames() async {
    final consoleId = await _resolveConsoleId();
    if (!mounted) return;
    if (consoleId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(FolderStrings.unknownConsoleMapping)),
      );
      return;
    }
    await FileActions.openUrl(FileActions.raSupportedListUrl(consoleId));
  }

  // One shared run across every folder this view covers. The runner owns
  // persistence, so nothing here calls _persistAll afterwards.
  Future<void> _runFetch(FetchPlan plan) async {
    final consoleId = await _resolveConsoleId();
    if (consoleId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(FolderStrings.unknownConsoleMapping),
        ),
      );
      return;
    }

    if (!mounted) return;
    RaService? service;
    if (ConsoleMap.isRaSupported(consoleId)) {
      final credentials = await requireCredentials(context);
      if (credentials == null) return;
      service = RaService(username: credentials.$1, apiKey: credentials.$2);
    }
    if (!mounted) return;

    // Nothing here is fetchable. Say why, rather than starting a run that does
    // no work and ends without a word.
    if (!ConsoleMap.isRaSupported(consoleId)) {
      if (!mounted) return;
      final name = ConsoleMap.nameFor(consoleId) ?? FolderStrings.thisSystem;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            FolderStrings.notOnRetroAchievements(name),
          ),
        ),
      );
      return;
    }
    // A progress-only pass over rows that were never matched has nothing to
    // write; the sweep would burn an API call for no change.
    if (plan.progress && !plan.match && _roms.every((r) => r.gameId == null)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(FolderStrings.noMatchedGamesToSync)),
      );
      return;
    }

    final raCache = RaCache();
    final detailCache = <int, (GameInfo, UserProgress)>{};
    final byPath = {for (final r in _roms) r.filePath: r};

    final run = ScanRun();
    run.start(label: widget.title);

    try {
      // One account-wide sweep for the run, shared with every folder below.
      // Null when it failed, which tells the runner to leave stored progress
      // alone rather than write zeros over it.
      Map<int, CompletedGame>? progressByGameId;
      if (plan.progress && service != null) {
        final sweep = await fetchCompletionSweep(service, 'FolderView/fetch');
        progressByGameId = sweep.byGameId;
        if (!mounted) return;
        if (sweep.userMessage != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(sweep.userMessage!)));
        }
      }

      for (final sysPath in widget.folderPaths) {
        if (!mounted || run.cancelled) break;
        // Each folder is mapped on its own, so a combined view maps every row
        // against its own system rather than the first folder's.
        final folderConsoleId =
            widget.consoleId ?? await ScanSettings.consoleIdForFolder(sysPath);
        final result = await runFolderFetch(
          folderPath: sysPath,
          plan: plan,
          extensions: widget.enabledExtensions,
          library: _lib,
          run: run,
          raCache: raCache,
          detailCache: detailCache,
          service: service,
          consoleId: widget.consoleId,
          progressByGameId: progressByGameId,
          logContext: 'FolderView/fetch',
          onTargets: run.addTotal,
          onEntry: (entry) {
            if (!mounted) return;
            final rom = byPath[entry.filePath];
            if (rom == null) return;
            final fresh = romFromEntry(entry, consoleId: folderConsoleId);
            setState(() {
              final i = _roms.indexOf(rom);
              if (i != -1) _roms[i] = fresh;
              byPath[entry.filePath] = fresh;
            });
          },
        );
        _systemData[sysPath] = result.saved;

        // Compressed discs with no decompressor can never be hashed; say so on
        // the row rather than leaving them looking unscanned.
        for (final path in result.unhashable) {
          byPath[path]?.status = RomStatus.unsupportedFormat;
        }
        // On Android the decompressor is never present, so this is always a
        // compressed GC/Wii dump; tell the user it cannot be matched yet.
        if (result.unhashable.isNotEmpty && Platform.isAndroid && mounted) {
          await showAndroidDiscHashingUnsupported(context);
        }
      }
    } finally {
      run.stop();
      if (mounted) {
        assignDuplicateGroups(_roms);
        _applyDismissalsFromData(_roms);
        setState(() {});
      }
    }
  }

  // Re-walks the folder; new files show as not-fetched, removed drop out.
  Future<void> _refreshFiles() async {
    final files = [
      for (final path in widget.folderPaths)
        ...await _lib.filesIn(path, widget.enabledExtensions),
    ];

    await _lib.readHeaders([for (final f in files) f.path]);
    final existingPaths = {for (final r in _roms) r.filePath};
    final newPaths = {for (final f in files) f.path};

    final added = <RomResult>[];
    for (final f in files) {
      if (existingPaths.contains(f.path)) continue;
      final rom = RomResult(filePath: f.path, fileName: p.basename(f.path));
      rom.fileSize = f.size;
      rom.status = RomStatus.notFetched;
      added.add(rom);
    }
    final anyRemoved = _roms.any((r) => !newPaths.contains(r.filePath));

    if (!mounted) return;
    setState(() {
      _roms.removeWhere((r) => !newPaths.contains(r.filePath));
      _roms.addAll(added);
      assignDuplicateGroups(_roms);
      _applyDismissalsFromData(_roms);
    });
    if (anyRemoved || added.isNotEmpty) await _persistAll();
  }

  Future<void> _fetchSingleRom(RomResult rom) async {
    if (mustWait(context)) return;
    final credentials = await requireCredentials(context);
    if (credentials == null) return;
    // A first match reads the whole file.
    if (rom.gameId == null && !await _lib.isReachable(rom.filePath)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(LibraryFolderStrings.needsFile(
              libraryFolderAround(rom.filePath))),
        ),
      );
      return;
    }

    final (username, apiKey) = credentials;
    final service = RaService(username: username, apiKey: apiKey);

    // Already matched, just refresh progress.
    if (rom.gameId != null) {
      try {
        final (info, progress) = await service.getGameInfoAndUserProgress(
          rom.gameId!,
        );
        if (mounted) {
          setState(() {
            applyGameInfo(rom, info);
            applyProgress(rom, progress);
          });
          // The row has no achievement list; storing it here keeps the fresh
          // one from being replaced by the older stored list on the save below.
          await saveGameDetail(rom.filePath,
              info: info, progress: progress, library: _lib);
        }
      } catch (e) {
        LogService.error('FolderView/fetchSingle', 'game ${rom.gameId}: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(FolderStrings.syncProgressFailed(e))),
          );
        }
      }
      await _persistSystem(
          _systemFolderOf(rom.filePath) ?? widget.folderPaths.first);
      return;
    }

    // Not matched yet, run full hash + lookup + progress pipeline.
    final consoleId = await _resolveConsoleId();
    if (consoleId == null || !ConsoleMap.isRaSupported(consoleId)) {
      if (!mounted) return;
      final name = ConsoleMap.nameFor(consoleId);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            name != null
                ? FolderStrings.notSupportedByRetroAchievements(name)
                : FolderStrings.unknownConsole,
          ),
        ),
      );
      return;
    }

    final dolphinToolPath = await DiscDecompressor.resolveToolPath();

    if (DiscFormats.requiresDolphinTool(rom.filePath) &&
        dolphinToolPath == null) {
      if (mounted) {
        setState(() => rom.status = RomStatus.unsupportedFormat);
        if (Platform.isAndroid) {
          await showAndroidDiscHashingUnsupported(context);
        }
      }
      return;
    }

    if (mounted) setState(() => rom.status = RomStatus.checking);

    final raCache = RaCache();
    final engine = FetchEngine(
      hash: romHasher(
        consoleId: consoleId,
        dolphinToolPath: dolphinToolPath,
        logContext: 'FolderView/fetchSingle',
      ),
      lookupGameId: (md5) => raCache.resolveGameId(service, consoleId, md5),
      onResult: (res) async {
        // Reuse persisted rich info; network only the first time.
        final saved = _systemData.values
            .expand((d) => d.games)
            .where((g) => g.filePath == rom.filePath && g.gameInfo != null)
            .firstOrNull;
        await applyFetchResultToRom(
          res: res,
          rom: rom,
          consoleId: consoleId,
          service: service,
          raCache: raCache,
          detailCache: {},
          saved: saved,
          logContext: 'FolderView/fetchSingle',
          mutate: (fn) {
            if (mounted) setState(fn);
          },
        );
      },
    );

    await engine.run([rom.filePath]);
    await _persistSystem(
        _systemFolderOf(rom.filePath) ?? widget.folderPaths.first);
  }

  // Every file a listing row stands for: all discs of a group, else the one
  // file. Group-wide delete/exclude act on the whole set.
  List<String> _pathsOf(RomRow r) => r.paths;

  Future<void> _onExcluded(List<String> paths) async {
    await ScanSettings.addExcludedFiles(paths);
    if (!mounted) return;
    setState(() => _roms.removeWhere((r) => paths.contains(r.filePath)));
    _showExcludeUndo(paths);
  }

  void _showExcludeUndo(List<String> paths) {
    final n = paths.length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          FolderStrings.excludedFiles(n),
        ),
        persist: false,
        action: SnackBarAction(
          label: FolderStrings.undo,
          onPressed: () async {
            for (final path in paths) {
              await ScanSettings.removeExcludedFile(path);
            }
            await _refreshFiles();
          },
        ),
      ),
    );
  }

  RomRow _toRow(RomResult rom) =>
      RomRow.fromRom(rom, scoreLabel: _leastPlayedScoreLabel(rom));

  // Collapses multi-disc sets and Switch and 3DS titles into a single listing row;
  // other files map 1:1.
  List<RomRow> _listingRows() => [
        for (final g in groupDiscs(_sortedRoms))
          RomRow.fromGroup(
            g,
            onTap: g.isMultiDisc ? () => _openDiscGroup(g) : null,
            scoreLabel: _leastPlayedScoreLabel(g.representative),
          ),
      ];

  void _openDiscGroup(DiscGroup g) {
    showDialog(
      context: context,
      builder: (_) => GameDetailDialog(
        rom: g.representative,
        discs: g.discs,
        store: _playlistStore,
        onDeleted: _refreshFiles,
        onPlaylistChanged: _loadPlaylists,
        onFetchDisc: _fetchSingleRom,
        scraped: ScrapedStore.instance.get(g.representative.filePath),
      ),
    );
  }

  List<RomGroup> _buildDupGroups() {
    final groups = <RomGroup>[];
    RomGroup? current;
    for (final item in _groupedRows()) {
      if (item is _GroupHeader) {
        current = RomGroup(
          label: FolderStrings.copies(item.count),
          color: item.color,
          rows: [],
        );
        groups.add(current);
      } else {
        current?.rows.add(_toRow(item as RomResult));
      }
    }
    return groups;
  }

  List<Object> _groupedRows() {
    final roms = _visibleRoms
      ..sort((a, b) {
        final ga = a.duplicateGroupId ?? 1 << 30;
        final gb = b.duplicateGroupId ?? 1 << 30;
        if (ga != gb) return ga.compareTo(gb);
        return (a.md5Hash ?? '').compareTo(b.md5Hash ?? '');
      });
    final rows = <Object>[];
    var i = 0;
    while (i < roms.length) {
      final gid = roms[i].duplicateGroupId;
      if (gid == null) {
        rows.add(roms[i]);
        i++;
      } else {
        final start = i;
        while (i < roms.length && roms[i].duplicateGroupId == gid) {
          i++;
        }
        final end = i;
        final accents = context.ui.accents;
        final color = accents[gid % accents.length];
        rows.add(_GroupHeader(color: color, count: end - start));
        rows.addAll(roms.sublist(start, end));
      }
    }
    return rows;
  }

  // The score shown on each row while the Least played sort is active.
  // Null → no label: sort isn't least-played, or the set can't be
  // judged (no set date / inside the grace period). Lower score = more
  // deletable, matching the ascending sort.
  String? _leastPlayedScoreLabel(RomResult rom) {
    if (_folderSort != FolderSort.leastPlayed) return null;
    final score = leastPlayedScore(
      players: rom.numPlayersCasual ?? 0,
      setCreated: rom.setCreated,
    );
    return score == null ? CommonStrings.noValue : score.round().toString();
  }

  Widget _buildList() => LayoutBuilder(
                  builder: (context, c) {
                    // Square covers, matching Home's shelves: derive the real
                    // column width, then size each cell to that width plus the
                    // text block so the art box comes out square at any tile
                    // size (a fixed childAspectRatio can't, since the text is a
                    // constant height while the art scales with width).
                    // A tiny margin around the grid gives popped-out edge tiles
                    // room before they clip, so its width comes off the space
                    // the column math divides up.
                    // The desktop layout spaces the page as drawn: 20px
                    // margins, 16px columns, 18px rows.
                    final wide = context.hasSideMenuLayout;
                    final gridPadding = wide
                        ? const EdgeInsets.all(20)
                        : const EdgeInsets.fromLTRB(16, 14, 16, 0);
                    final colGap = wide ? 16.0 : 12.0;
                    final gridWidth = _effectiveGrid
                        ? c.maxWidth - gridPadding.horizontal
                        : c.maxWidth;
                    final cols = gridColumns(
                      gridWidth,
                      wide ? _gridSize : phoneTileTarget(_gridSize),
                      colGap,
                    );
                    final tileW = (gridWidth - colGap * (cols - 1)) / cols;
                    return RomListView(
                      rows: _filter.onlyDuplicates ? const [] : _listingRows(),
                      groups: _filter.onlyDuplicates ? _buildDupGroups() : null,
                      display: _filter.onlyDuplicates
                          ? RowDisplay.groupedRoms
                          : RowDisplay.roms,
                      store: _playlistStore,
                      enableSelection: true,
                      // With the filter panel shown, the corner button is over
                      // the panel, not over this list.
                      clearFab: _showFetch &&
                          (!wide || filterPanelHiddenListenable.value),
                      gridView: _effectiveGrid,
                      padding: _effectiveGrid || wide ? gridPadding : null,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        crossAxisSpacing: colGap,
                        mainAxisSpacing: 18,
                        mainAxisExtent: tileW +
                            (wide
                                ? gridTextBlock(isTouchPlatform(context))
                                : phoneGridTextBlock(context)),
                      ),
                      onDeleteRow: (r) => _lib.deleteRoms(r.paths),
                      onRowsRemoved: (removed) => setState(() {
                        final paths = {for (final r in removed) ..._pathsOf(r)};
                        _roms.removeWhere((x) => paths.contains(x.filePath));
                      }),
                      bulkFavorites: true,
                      bulkPlaylist: true,
                      onRowsExcluded: (rows) =>
                          _onExcluded([for (final r in rows) ..._pathsOf(r)]),
                      onRowExcluded: (r) => _onExcluded(_pathsOf(r)),
                      onRowFetch: (r) => _fetchSingleRom(r.rom!),
                      onRowDismissDuplicate: (r) => _onDismissSingle(r.rom!),
                      onPlaylistChanged: _loadPlaylists,
                    );
                  },
                );

  bool get _showFetch => widget.showActions && _raSupported && playView.scan;

  /// "202 of 219 games shown, 3.2 GB": the filtered list against the whole.
  String _shownSummary(List<RomResult> shown) => FolderStrings.shownSummary(
        gameCount([for (final r in shown) r.filePath]),
        gameCount([for (final r in _oneOfEach(_roms)) r.filePath]),
        shownSize(shown.fold(0, (sum, r) => sum + (r.fileSize ?? 0))),
      );

  /// The phone header's small line: "96 games, 35.8 GB", or how many of them
  /// the filter leaves.
  String _phoneSummary(List<RomResult> shown) => shown.length < _oneOfEach(_roms).length
      ? _shownSummary(shown)
      : FolderStrings.groupSummary(
          gameCount([for (final r in shown) r.filePath]),
          shownSize(shown.fold(0, (sum, r) => sum + (r.fileSize ?? 0))),
        );

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final wide = context.hasSideMenuLayout;
    // Same gate the shell uses: an Android phone held sideways. There the top
    // header costs scarce height, so its controls move to a slim left rail that
    // matches the shell's landscape rail. The system name is dropped: you
    // picked the system to get here.
    final landscapePhone = context.isLandscapePhone;
    // Only for a single-console RA view: a non-RA folder has no RA page, and
    // the mixed All games view (no actions) has no one console.
    final showRaLink = widget.showActions && _raSupported && !_loading;
    final raSystemButton = showRaLink
        ? PhoneIconButton(
            key: const Key('ra_system_games'),
            icon: Icons.open_in_new,
            size: 20,
            tooltip: FolderStrings.openRaSystemGames,
            onPressed: _openRaSystemGames,
          )
        : null;
    final counts = filterCounts(_roms, _filter, _membership);
    final list = _loading ? null : _buildList();
    final content = _loading
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              FolderToolbar(
                  key: _toolbarKey,
                  shown: gameCount([for (final r in _visibleRoms) r.filePath]),
                  total: gameCount([for (final r in _oneOfEach(_roms)) r.filePath]),
                  filter: _filter,
                  sort: _folderSort,
                  sortAscending: _sortAscending,
                  gridView: _effectiveGrid,
                  showViewToggle: playView.layout == PlayLayout.follow,
                  availableGenres: _availableGenres,
                  availableTags: _availableTags,
                  showProgress: _anyProgress,
                  anyDuplicates: _anyDuplicates,
                  hot: _hot,
                  showHot: _roms.any((r) => (r.numPlayersCasual ?? 0) > 0),
                  playlists: [
                    for (final pl in _playlists) (id: pl.id, name: pl.name),
                  ],
                  counts: counts,
                  onFilterChanged: (f) => setState(() => _filter = f),
                  onSortChanged: (s) async {
                    setState(() => _folderSort = s);
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setString(PrefKeys.folderSort, s.name);
                  },
                  onDirectionToggle: () async {
                    setState(() => _sortAscending = !_sortAscending);
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool(PrefKeys.folderSortAsc, _sortAscending);
                  },
                  onViewToggle: () async {
                    setState(() => _gridView = !_gridView);
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool(PrefKeys.folderGridView, _gridView);
                  },
                  gridSize: _gridSize,
                  onGridSizeChanged: (v) => setState(() => _gridSize = v),
                  onGridSizeChangeEnd: (v) async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setDouble(PrefKeys.folderGridSize, v);
                  },
                  onDuplicatesToggle: (on) => setState(
                    () => _filter = _filter.copyWith(onlyDuplicates: on),
                  ),
                  onHotToggle: (on) => setState(() => _hot = on),
                ),
              Expanded(
                child: wide
                    ? ValueListenableBuilder<bool>(
                        valueListenable: filterPanelHiddenListenable,
                        builder: (context, hidden, _) => Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: list!),
                            if (!hidden)
                              FilterSidePanel(
                                filter: _filter,
                                availableGenres: _availableGenres,
                                availableTags: _availableTags,
                                showProgress: _anyProgress,
                                playlists: [
                                  for (final pl in _playlists)
                                    (id: pl.id, name: pl.name),
                                ],
                                counts: counts,
                                onChanged: (f) => setState(() => _filter = f),
                              ),
                          ],
                        ),
                      )
                    : list!,
              ),
            ],
          );
    if (wide) {
      return Scaffold(
        backgroundColor: ui.background,
        body: SideMenuFrame(
          child: Column(
            children: [
              LayoutBuilder(
                builder: (context, header) => PageHeader(
                title: widget.title,
                subtitle: _loading ? null : _shownSummary(_visibleRoms),
                leading: const PageBackCrumb(crumb: FolderStrings.crumbLibrary),
                actions: [
                  if (showRaLink)
                    HeaderLink(
                      key: const Key('ra_system_games'),
                      label: FolderStrings.raGameList,
                      tooltip: FolderStrings.openRaSystemGames,
                      onTap: _openRaSystemGames,
                      // ponytail: a width threshold, not a measurement. Below
                      // it the link folds to its icon so the subtitle shows in
                      // full; measure the heading if a long title still clips.
                      compact: header.maxWidth < _fullRaLinkMinWidth,
                    ),
                ],
                ),
              ),
              Expanded(child: content),
            ],
          ),
        ),
        floatingActionButton:
            _showFetch
                ? HideWhileTyping(child: FetchFab(onPressed: _showTaskDialog))
                : null,
      );
    }
    return Scaffold(
      backgroundColor: ui.background,
      body: landscapePhone
          ? SafeArea(
              child: Row(
                children: [
                  // The shell's tabs, so you can jump to any section from a
                  // system's game list: a tap pops back and switches. None is
                  // marked selected (this is a pushed route).
                  LandscapeRail(
                    nav: shellNavFor(appModeListenable.value),
                    onSelect: (i) => shellNavigate?.call(i),
                    leading: [
                      PhoneIconButton(
                        icon: Icons.arrow_back,
                        tooltip: FolderStrings.backTooltip,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      ?raSystemButton,
                    ],
                  ),
                  Expanded(child: content),
                ],
              ),
            )
          : SafeArea(
              child: Column(
                children: [
                  PhoneHeader(
                    title: widget.title,
                    eyebrow: _loading ? null : _phoneSummary(_visibleRoms),
                    onBack: () => Navigator.of(context).maybePop(),
                    actions: [?raSystemButton],
                  ),
                  Expanded(child: content),
                ],
              ),
            ),
      floatingActionButton:
          _showFetch
                ? HideWhileTyping(child: FetchFab(onPressed: _showTaskDialog))
                : null,
    );
  }
}
