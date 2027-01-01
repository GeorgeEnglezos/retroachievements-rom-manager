import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/home_index.dart';
import '../models/rom_group.dart';
import '../models/rom_row.dart';
import '../services/play_view.dart';
import '../services/display_name.dart';
import '../services/game_lookup.dart';
import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/playlist_store.dart';
import '../services/scan_settings.dart';
import '../models/rom_result.dart';
import '../services/disc_grouping.dart';
import '../services/scraper/scraped_store.dart';
import '../services/search_service.dart';
import '../theme/ui_tokens.dart';
import 'app_shell.dart' show kLibraryDest, shellTabBack;
import 'folder_card.dart' show ConsoleLogoPlate;
import 'game_detail_dialog.dart';
import 'phone_header.dart' show PhoneIconButton;
import 'rom_list_view.dart';
import 'row_display.dart';
import 'sync_progress.dart';
import 'ui/ui_button.dart';
import 'ui/ui_chip.dart';
import 'ui/ui_progress_bar.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_search_field.dart';
import 'ui/ui_segmented.dart';
import 'ui/ui_sheet.dart';
import '../strings.dart';

/// Global search over the home index. With no query it renders [idle].
class HomeSearch extends StatefulWidget {
  final PlaylistStore store;
  final Future<void> Function() onPlaylistChanged;

  /// The desktop toolbar's tools, right of the search field.
  final List<Widget> idleTrailing;

  /// The page without a query. A phone's page lays the search field out itself
  /// so it scrolls away with the rest; null on desktop, where it is in the
  /// toolbar.
  final Widget Function(Widget? searchField) idle;

  /// Injectable for tests; the app always searches the shared library.
  final Library? library;

  /// Opens the system folder at the given path. When null, folder results are
  /// not shown (nothing could open them).
  final void Function(String systemPath)? onOpenFolder;

  /// The desktop page header, given the search summary while a query is
  /// active (null when idle). Set, it also switches on the desktop toolbar:
  /// a fixed search field, [idleTrailing] always at the right, and an exclude
  /// row with the list options under it during a search.
  final Widget Function(String? searchSummary)? header;

  const HomeSearch({
    super.key,
    required this.store,
    required this.onPlaylistChanged,
    this.idleTrailing = const [],
    required this.idle,
    this.library,
    this.onOpenFolder,
    this.header,
  });

  @override
  State<HomeSearch> createState() => _HomeSearchState();
}

class _HomeSearchState extends State<HomeSearch> {
  late final Library _lib = widget.library ?? Library.instance;
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _excludeController = TextEditingController();
  String _searchQuery = '';
  final List<String> _excludeTerms = [];
  bool _searchSectioned = true;
  List<SearchHit> _searchHits = [];
  List<SystemSummary> _folderHits = [];
  bool _searchPending = false;
  Timer? _debounceTimer;

  // A phone's exclude field, opened from its button.
  bool _excludeOpen = false;
  // The phone field moves from the page to the top bar with the first letter;
  // the key keeps its state, so the keyboard stays up.
  final GlobalKey _fieldKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _seenReplaced = _lib.replacedCount;
    _lib.addListener(_onLibraryChanged);
    shellTabBack[kLibraryDest] = _clearSearch;
  }

  int _seenReplaced = 0;

  // A trimmed or converted game has another size or name now.
  void _onLibraryChanged() {
    if (_lib.replacedCount == _seenReplaced) return;
    _seenReplaced = _lib.replacedCount;
    if (_searchQuery.isNotEmpty) _runSearch(_searchQuery);
  }

  // Android Back leaves the search first; false with nothing to leave.
  bool _clearSearch() {
    if (_searchQuery.isEmpty) return false;
    _searchController.clear();
    _onSearchChanged('');
    return true;
  }

  @override
  void dispose() {
    if (shellTabBack[kLibraryDest] == _clearSearch) {
      shellTabBack.remove(kLibraryDest);
    }
    _lib.removeListener(_onLibraryChanged);
    _debounceTimer?.cancel();
    _searchController.dispose();
    _excludeController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounceTimer?.cancel();
    setState(() {
      _searchQuery = value;
      if (value.isEmpty) {
        _excludeTerms.clear();
        _excludeController.clear();
        _excludeOpen = false;
        _searchHits = [];
        _folderHits = [];
        _searchPending = false;
      } else {
        _searchPending = true;
      }
    });
    if (value.isEmpty) return;
    _debounceTimer = Timer(
      const Duration(milliseconds: 300),
      () => _runSearch(value),
    );
  }

  void _addExcludeTerm(String value) {
    final term = value.trim();
    _excludeController.clear();
    if (term.isEmpty || _excludeTerms.contains(term.toLowerCase())) return;
    setState(() => _excludeTerms.add(term.toLowerCase()));
    if (_searchQuery.isNotEmpty) _runSearch(_searchQuery);
  }

  void _removeExcludeTerm(String term) {
    setState(() => _excludeTerms.remove(term));
    if (_searchQuery.isNotEmpty) _runSearch(_searchQuery);
  }

  Future<void> _runSearch(String query) async {
    final rows = await _lib.searchIndex();
    // The summaries name each hit's console (group label, logo, accent) and
    // resolve folder matches.
    final systems = await _lib.summaries();
    if (query != _searchQuery || !mounted) return;
    final hits = buildSearchHits(
      rows,
      query,
      excludeTerms: List<String>.from(_excludeTerms),
    );
    final consoleOf = {for (final s in systems) s.systemPath: s.consoleId};
    for (final h in hits) {
      h.rom.consoleId ??= consoleOf[h.systemPath];
    }
    // Only offer folder matches when a tap can actually open them.
    final folders =
        widget.onOpenFolder == null ? <SystemSummary>[] : matchFolders(systems, query);
    if (mounted && query == _searchQuery) {
      setState(() {
        _searchHits = hits;
        _folderHits = folders;
        _searchPending = false;
      });
    }
  }

  Widget _phoneField() => UiSearchField(
        key: _fieldKey,
        controller: _searchController,
        hintText: LibraryStrings.searchHint,
        onChanged: _onSearchChanged,
      );

  // The phone's top bar during a search: the field, then the result count
  // with the exclude button and the list options.
  Widget _phoneBar() {
    final ui = context.ui;
    final exclude = _excludeOpen || _excludeTerms.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _phoneField(),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _searchPending
                      ? ''
                      : LibraryStrings.gamesFound(gameCount(
                          [for (final h in _searchHits) h.rom.filePath])),
                  style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                ),
              ),
              UiButton(
                variant: UiButtonVariant.secondary,
                icon: Icons.block,
                label: LibraryStrings.excludeWords,
                height: 36,
                onPressed: () => setState(() => _excludeOpen = !_excludeOpen),
              ),
              const SizedBox(width: 4),
              PhoneIconButton(
                icon: Icons.more_horiz,
                size: 20,
                tooltip: LibraryStrings.searchOptions,
                onPressed: _openOptions,
              ),
            ],
          ),
          if (exclude) ...[
            const SizedBox(height: 8),
            UiFocusZoom(
              child: TextField(
                controller: _excludeController,
                autofocus: _excludeOpen,
                style: ui.body,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: LibraryStrings.excludeHintPhone,
                  hintStyle: ui.body.copyWith(color: ui.muted),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  constraints:
                      const BoxConstraints(minHeight: 44, maxHeight: 44),
                ),
                onSubmitted: _addExcludeTerm,
              ),
            ),
          ],
          if (_excludeTerms.isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final term in _excludeTerms)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: UiChip(
                        label: LibraryStrings.excludeTag(term),
                        selected: true,
                        onRemove: () => _removeExcludeTerm(term),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openOptions() => showUiSheet<void>(context, (context) {
        void pick(VoidCallback act) {
          Navigator.of(context).pop();
          act();
        }

        return UiSheet(
          child: Column(
            children: [
              UiActionRow(
                icon: Icons.view_agenda_outlined,
                label: LibraryStrings.groupedListTooltip,
                selected: _searchSectioned,
                onTap: () => pick(() => setState(() => _searchSectioned = true)),
              ),
              UiActionRow(
                icon: Icons.format_list_bulleted,
                label: LibraryStrings.flatListTooltip,
                selected: !_searchSectioned,
                onTap: () =>
                    pick(() => setState(() => _searchSectioned = false)),
              ),
              UiActionRow(
                icon: Icons.refresh,
                label: LibraryStrings.refreshResultsTooltip,
                onTap: () => pick(() => _runSearch(_searchQuery)),
              ),
            ],
          ),
        );
      });

  // "10 results for "pokemon": 1 system, 9 games", once results are in.
  String? get _summary => _searchQuery.isEmpty || _searchPending
      ? null
      : LibraryStrings.searchSummary(
          _searchQuery,
          _folderHits.length,
          gameCount([for (final h in _searchHits) h.rom.filePath]),
        );

  Widget _desktopBar() {
    final ui = context.ui;
    final rule = BoxDecoration(
      border: Border(bottom: BorderSide(color: ui.hairline)),
    );
    const pad = EdgeInsets.symmetric(horizontal: 29);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 60,
          padding: pad,
          decoration: rule,
          // The tools sit flush right; the field takes 440 when there is
          // room and shrinks before the tools clip. (A Spacer beside the
          // loose field only got a share of the slack, leaving a gap.)
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: UiSearchField(
                    controller: _searchController,
                    hintText: LibraryStrings.searchHint,
                    onChanged: _onSearchChanged,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [const SizedBox(width: 16), ...widget.idleTrailing],
              ),
            ],
          ),
        ),
        if (_searchQuery.isNotEmpty)
          Container(
            height: 56,
            padding: pad,
            decoration: rule,
            child: Row(
              children: [
                // The field and its chips share what the list options leave;
                // the field takes up to 360 of it (its whole hint fits), the
                // chips scroll in the rest, and the options end flush right.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => Row(
                      children: [
                        SizedBox(
                          width: (box.maxWidth / 2).clamp(0.0, 360.0),
                          child: UiFocusZoom(
                            child: TextField(
                              controller: _excludeController,
                              style: ui.body,
                              decoration: InputDecoration(
                                hintText: LibraryStrings.excludeHint,
                                hintStyle: ui.body.copyWith(color: ui.muted),
                                constraints: const BoxConstraints(
                                  minHeight: 36,
                                  maxHeight: 36,
                                ),
                              ),
                              onSubmitted: _addExcludeTerm,
                            ),
                          ),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final term in _excludeTerms)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 8),
                                    child: UiChip(
                                      label: LibraryStrings.excludeTag(term),
                                      selected: true,
                                      onRemove: () => _removeExcludeTerm(term),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                UiSegmented<bool>(
                  value: _searchSectioned,
                  onChanged: (v) => setState(() => _searchSectioned = v),
                  segments: const [
                    (
                      value: false,
                      label: LibraryStrings.flatListTooltip,
                      icon: null,
                    ),
                    (
                      value: true,
                      label: LibraryStrings.groupedListTooltip,
                      icon: null,
                    ),
                  ],
                ),
                const SizedBox(width: 8),
                UiButton(
                  variant: UiButtonVariant.secondary,
                  icon: Icons.refresh,
                  label: LibraryStrings.refreshResultsTooltip,
                  onPressed: _searchPending
                      ? null
                      : () => _runSearch(_searchQuery),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.header;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null) ...[
          header(_summary),
          _desktopBar(),
        ] else if (_searchQuery.isNotEmpty)
          _phoneBar(),
        Expanded(
          child: _searchQuery.isEmpty
              ? widget.idle(header == null ? _phoneField() : null)
              : _buildSearchResults(),
        ),
      ],
    );
  }

  // RomListView owns selection/bulk-bar/delete. The ValueKey on the query
  // resets selection on new searches.
  Widget _buildSearchResults() {
    if (_searchPending) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_searchHits.isEmpty && _folderHits.isEmpty) {
      return Center(child: Text(LibraryStrings.nothingFound(_searchQuery)));
    }
    if (_searchHits.isEmpty) {
      // Folder matches only (e.g. an empty or unscanned system).
      return ListView(children: _folderResultTiles());
    }

    List<RomGroup>? groups;
    List<RomRow> rows = const [];

    // One result per game: a multi-disc set or a Switch title (base + updates
    // + DLC) collapses onto its representative, as in the folder view.
    final hitOf = {for (final h in _searchHits) h.rom.filePath: h};
    final grouped = [
      for (final g in groupDiscs([for (final h in _searchHits) h.rom]))
        (
          hit: hitOf[g.representative.filePath]!,
          row: RomRow.fromGroup(
            g,
            onTap: () => _openHit(
              hitOf[g.representative.filePath]!,
              discs: g.isMultiDisc ? g.discs : null,
            ),
          ),
        ),
    ];

    if (_searchSectioned) {
      // Keyed by the system's label, the same one its Library card shows.
      final groupMap = <String, List<RomRow>>{};
      for (final (hit: h, :row) in grouped) {
        final name = displayNameFor(
          mode: nameModeListenable.value,
          consoleId: h.rom.consoleId,
          folderPaths: [h.systemPath],
        );
        groupMap.putIfAbsent(name, () => []).add(row);
      }
      final names = groupMap.keys.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      groups = [
        for (final n in names)
          RomGroup(
            label: n,
            summary: LibraryStrings.resultCount(groupMap[n]!.length),
            rows: groupMap[n]!,
          ),
      ];
    } else {
      rows = [for (final r in grouped) r.row];
    }

    final romList = RomListView(
      key: ValueKey(_searchQuery),
      rows: rows,
      groups: groups,
      display: RowDisplay.roms,
      store: widget.store,
      enableSelection: true,
      onDeleteRow: (r) => _lib.deleteRoms(r.paths),
      onRowsRemoved: (removed) =>
          _removeFromSearch([for (final r in removed) ...r.paths]),
      bulkFavorites: true,
      bulkPlaylist: true,
      onRowsExcluded: _onRowsExcluded,
      onRowExcluded: (r) => _removeFromSearch(r.paths),
      onPlaylistChanged: widget.onPlaylistChanged,
      clearFab: playView.scan,
    );
    // Desktop: the results card keeps the page's 29px side margins (board
    // Y-05) instead of running into the menu and the window edge.
    final results = widget.header == null
        ? romList
        : Padding(
            padding: EdgeInsets.fromLTRB(29, _folderHits.isEmpty ? 14 : 0, 29, 14),
            child: romList,
          );
    if (_folderHits.isEmpty) return results;
    // Folder matches ride above the ROM results as a short, tappable list.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._folderResultTiles(),
        Expanded(child: results),
      ],
    );
  }

  // A system's label, the same one its Library card shows.
  String _systemLabel(SystemSummary s) => displayNameFor(
        mode: nameModeListenable.value,
        consoleId: s.consoleId,
        folderPaths: [s.systemPath],
      );

  // One tappable tile per matched system folder: the console (long) name over
  // the folder (short) name, opening the folder on tap.
  List<Widget> _folderResultTiles() {
    if (widget.header != null) return [_desktopFolderResults()];
    return [
      ConstrainedBox(
        // A few rows; more than that slide, so the games keep their room.
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.25),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [for (final s in _folderHits) _phoneFolderResult(s)],
        ),
      ),
    ];
  }

  Widget _phoneFolderResult(SystemSummary s) {
    final ui = context.ui;
    return UiFocusZoom(
      child: InkWell(
        onTap: () => widget.onOpenFolder?.call(s.systemPath),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: ui.hairline)),
          ),
          child: Row(
            children: [
              ConsoleLogoPlate(consoleId: s.consoleId, width: 48, height: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _systemLabel(s),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      LibraryStrings.searchSystemSubtitle(
                          withPlace(s.name, s.systemPath), s.totalGames),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          ui.body.copyWith(fontSize: 13, color: ui.muted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: ui.muted),
            ],
          ),
        ),
      ),
    );
  }

  // Desktop: the matched systems in a box of their own, "Systems  N results"
  // over one row each (logo, name, folder and games, size, bar and count).
  Widget _desktopFolderResults() {
    final ui = context.ui;
    final small = ui.body.copyWith(fontSize: 13, color: ui.muted);
    return Container(
      margin: const EdgeInsets.fromLTRB(29, 14, 29, 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: ui.roundLg,
        border: Border.all(color: ui.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: ui.surfaceAlt,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: LibraryStrings.systems,
                    style: ui.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const WidgetSpan(child: SizedBox(width: 8)),
                  TextSpan(
                    text: LibraryStrings.resultCount(_folderHits.length),
                    style: small,
                  ),
                ],
              ),
            ),
          ),
          for (final s in _folderHits)
            Material(
              color: ui.surface,
              child: InkWell(
                onTap: () => widget.onOpenFolder?.call(s.systemPath),
                hoverColor: ui.surfaceAlt,
                focusColor: ui.surfaceAlt,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      ConsoleLogoPlate(consoleId: s.consoleId, width: 52),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _systemLabel(s),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.body.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              playView.folderDetails
                                  ? LibraryStrings.searchSystemSubtitle(
                                      withPlace(s.name, s.systemPath),
                                      s.totalGames,
                                    )
                                  : LibraryStrings.gameCount(s.totalGames),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: small,
                            ),
                          ],
                        ),
                      ),
                      if (shownSize(s.totalSizeBytes) case final size?)
                        Text(size, style: small),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 190,
                        child: s.totalGames == 0
                            ? const SizedBox.shrink()
                            : UiProgressBar.count(
                                earned: s.gamesWithAchievements,
                                total: s.totalGames,
                                count:
                                    '${s.gamesWithAchievements}/${s.totalGames}',
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // Drops rows from results AND the persisted index so removal sticks
  // across the next keystroke.
  Future<void> _removeFromSearch(List<String> paths) async {
    final removed = _searchHits
        .where((h) => paths.contains(h.rom.filePath))
        .toList();
    if (mounted) {
      setState(
        () => _searchHits.removeWhere((h) => paths.contains(h.rom.filePath)),
      );
    }
    await _dropFromIndex(removed);
  }

  // Rewrites each affected system's file with the paths removed.
  Future<void> _dropFromIndex(List<SearchHit> removed) async {
    final bySystem = <String, Set<String>>{};
    for (final h in removed) {
      bySystem.putIfAbsent(h.systemPath, () => {}).add(h.rom.filePath);
    }
    for (final entry in bySystem.entries) {
      final data = await _lib.load(entry.key);
      final games = data.games
          .where((g) => !entry.value.contains(g.filePath))
          .toList();
      final consoleId = await ScanSettings.consoleIdForFolder(entry.key);
      await _lib.save(data.copyWith(games: games, consoleId: consoleId));
    }
  }

  Future<void> _onRowsExcluded(List<RomRow> rows) async {
    final paths = [for (final r in rows) ...r.paths];
    await _removeFromSearch(paths);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(LibraryStrings.excludedFiles(paths.length))),
    );
  }

  // Index rows are lightweight; load the system file for full game info.
  Future<void> _openHit(SearchHit hit, {List<RomResult>? discs}) async {
    final rom = hit.rom;
    final data = await _lib.load(hit.systemPath);
    final entry = data.games
        .where((g) => g.filePath == rom.filePath)
        .firstOrNull;
    if (entry?.gameInfo != null) {
      applyGameInfo(rom, entry!.gameInfo);
      rom.earnedAchievements = entry.progress?.earnedAchievements;
      rom.lastPlayed = entry.progress?.lastPlayed;
    }
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => GameDetailDialog(
        rom: rom,
        discs: discs,
        store: widget.store,
        onPlaylistChanged: widget.onPlaylistChanged,
        // Search has no hashing pipeline, so only an already-matched game can
        // be refreshed from here; null keeps the button hidden for the rest.
        onFetch: rom.gameId == null ? null : () => _syncProgress(hit),
        scraped: ScrapedStore.instance.get(rom.filePath),
      ),
    );
  }

  Future<void> _syncProgress(SearchHit hit) async {
    final synced = await syncRomProgress(
      context,
      hit.rom,
      systemPath: hit.systemPath,
      library: _lib,
    );
    if (synced && mounted) setState(() {});
  }
}
