import 'package:material_ui/material_ui.dart';
import '../models/folder_stats.dart' show formatBytes;
import '../models/rom_group.dart';
import '../models/rom_result.dart';
import '../models/rom_row.dart';
import '../services/console_map.dart';
import '../services/disc_grouping.dart';
import '../services/game_lookup.dart';
import '../services/library.dart';
import '../services/member_key.dart';
import '../services/playlist_store.dart';
import '../services/rom_filter.dart';
import '../services/scan_settings.dart';
import '../services/scraper/scraped_store.dart';
import '../services/filter_panel_pref.dart';
import '../theme/ui_tokens.dart';
import '../widgets/filter_panel.dart';
import '../widgets/game_detail_dialog.dart';
import '../widgets/page_back_crumb.dart';
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/playlist_toolbar.dart';
import '../widgets/side_menu_frame.dart';
import '../widgets/rom_list_view.dart';
import '../widgets/row_display.dart';
import '../strings.dart';

class PlaylistView extends StatefulWidget {
  final String playlistId;
  final String playlistName;
  final PlaylistStore playlistStore;
  // Injectable for tests; defaults to the shared instance.
  final Library? library;

  const PlaylistView({
    super.key,
    required this.playlistId,
    required this.playlistName,
    required this.playlistStore,
    this.library,
  });

  @override
  State<PlaylistView> createState() => _PlaylistViewState();
}

class _PlaylistViewState extends State<PlaylistView> {
  late final Library _lib = widget.library ?? Library.instance;

  bool _loading = true;
  bool _grouped = false;
  // Keeps the toolbar, and the sheet it may have open, across a rotation.
  final _toolbarKey = GlobalKey();
  final List<RomResult> _roms = [];
  RomFilter _filter = const RomFilter();
  List<Playlist> _allPlaylists = [];
  Map<String, Set<String>> _membership = {};

  List<String> get _availableGenres => availableGenres(_roms);
  List<String> get _availableTags => availableTags(_roms);
  List<RomResult> get _visibleRoms => visibleRoms(_roms, _filter, _membership);

  bool get _anyProgress => _roms.any((r) => r.earnedAchievements != null);

  @override
  void initState() {
    super.initState();
    _load();
    loadFilterPanelHidden();
  }

  // Reads the flat search index, keeps this playlist's members, then loads each
  // needed system file once to build fully-populated RomResults.
  Future<void> _load() async {
    final all = await widget.playlistStore.all();
    final pl = all.firstWhere((p) => p.id == widget.playlistId,
        orElse: () => Playlist(
            id: widget.playlistId, name: widget.playlistName, builtin: false));

    final rows = await _lib.searchIndex();
    final members = rows.where((r) =>
        pl.members.contains(memberKeyFor(gameId: r.gameId, version: r.version, filePath: r.filePath)));

    final bySystem = <String, List<String>>{};
    for (final r in members) {
      bySystem.putIfAbsent(r.systemPath, () => []).add(r.filePath);
    }

    final roms = <RomResult>[];
    for (final entry in bySystem.entries) {
      final data = await _lib.load(entry.key);
      final byPath = {for (final g in data.games) g.filePath: g};
      for (final filePath in entry.value) {
        final game = byPath[filePath];
        if (game == null) continue;
        roms.add(romFromEntry(game, consoleId: data.consoleId));
      }
    }

    _allPlaylists = all;
    _membership = playlistMembership(_allPlaylists);
    if (!mounted) return;
    setState(() {
      _roms
        ..clear()
        ..addAll(roms);
      _loading = false;
    });
  }

  Map<String, List<RomResult>> _bySystem() {
    final map = <String, List<RomResult>>{};
    for (final r in _visibleRoms) {
      final name = ConsoleMap.nameFor(r.consoleId) ?? PlaylistStrings.unknownSystem;
      map.putIfAbsent(name, () => []).add(r);
    }
    return map;
  }

  List<RomGroup> _buildSystemGroups() {
    final grouped = _bySystem();
    final names = grouped.keys.toList()..sort();
    return [
      for (final name in names)
        RomGroup(
          label: name,
          rows: _rows(grouped[name]!),
        ),
    ];
  }

  // Collapses multi-disc sets and Switch titles, as the folder view does.
  List<RomRow> _rows(List<RomResult> roms) => [
        for (final g in groupDiscs(roms))
          RomRow.fromGroup(g,
              onTap: g.isMultiDisc ? () => _openGroup(g) : null),
      ];

  void _openGroup(DiscGroup g) {
    showDialog(
      context: context,
      builder: (_) => GameDetailDialog(
        rom: g.representative,
        discs: g.discs,
        store: widget.playlistStore,
        onDeleted: _load,
        onPlaylistChanged: _loadMembership,
        scraped: ScrapedStore.instance.get(g.representative.filePath),
      ),
    );
  }

  Future<void> _loadMembership() async {
    _allPlaylists = await widget.playlistStore.all();
    if (!mounted) return;
    setState(() => _membership = playlistMembership(_allPlaylists));
  }

  Future<void> _excludeRow(RomRow r) async {
    await ScanSettings.addExcludedFiles(r.paths);
    if (!mounted) return;
    setState(() => _roms.removeWhere((x) => r.paths.contains(x.filePath)));
    await _loadMembership();
  }

  @override
  Widget build(BuildContext context) {
    final wide = context.hasSideMenuLayout;
    final playlists = [for (final pl in _allPlaylists) (id: pl.id, name: pl.name)];
    final counts = filterCounts(_roms, _filter, _membership);
    final visible = _visibleRoms;
    final list = visible.isEmpty
        ? const Center(child: Text(PlaylistStrings.noGamesMatch))
        : RomListView(
            rows: _grouped ? const [] : _rows(visible),
            groups: _grouped ? _buildSystemGroups() : null,
            display: RowDisplay.roms,
            store: widget.playlistStore,
            enableSelection: true,
            padding: wide ? const EdgeInsets.fromLTRB(20, 20, 20, 80) : null,
            onDeleteRow: (r) => _lib.deleteRoms(r.paths),
            onRowsRemoved: (removed) => setState(() {
              final paths = {for (final r in removed) ...r.paths};
              _roms.removeWhere((x) => paths.contains(x.filePath));
            }),
            bulkFavorites: true,
            bulkPlaylist: true,
            onRowsExcluded: (rows) {
              final paths = [for (final r in rows) ...r.paths];
              setState(() =>
                  _roms.removeWhere((x) => paths.contains(x.filePath)));
            },
            onRowExcluded: _excludeRow,
            onPlaylistChanged: _loadMembership,
          );
    final body = _loading
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              PlaylistToolbar(
                key: _toolbarKey,
                shown: gameCount([for (final r in visible) r.filePath]),
                total: gameCount([for (final r in _roms) r.filePath]),
                filter: _filter,
                availableGenres: _availableGenres,
                availableTags: _availableTags,
                showProgress: _anyProgress,
                playlists: playlists,
                counts: counts,
                grouped: _grouped,
                note: widget.playlistId == trashId
                    ? PlaylistStrings.trashNote
                    : null,
                onFilterChanged: (f) => setState(() => _filter = f),
                onGroupedToggle: () => setState(() => _grouped = !_grouped),
              ),
              Expanded(
                child: !wide
                    ? list
                    : ValueListenableBuilder<bool>(
                        valueListenable: filterPanelHiddenListenable,
                        builder: (context, hidden, _) => Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: list),
                            if (!hidden)
                              FilterSidePanel(
                                filter: _filter,
                                availableGenres: _availableGenres,
                                availableTags: _availableTags,
                                showProgress: _anyProgress,
                                playlists: playlists,
                                counts: counts,
                                onChanged: (f) => setState(() => _filter = f),
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          );
    if (!wide) {
      final games = gameCount([for (final r in visible) r.filePath]);
      final size = formatBytes(
          visible.fold(0, (sum, r) => sum + (r.fileSize ?? 0)));
      return Scaffold(
        backgroundColor: context.ui.background,
        body: SafeArea(
          child: Column(
            children: [
              PhoneHeader(
                title: widget.playlistName,
                eyebrow: _loading
                    ? null
                    : visible.length < _roms.length
                    ? FolderStrings.shownSummary(
                        games,
                        gameCount([for (final r in _roms) r.filePath]),
                        size,
                      )
                    : FolderStrings.groupSummary(games, size),
                onBack: () => Navigator.of(context).maybePop(),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: context.ui.background,
      body: SideMenuFrame(
        child: Column(
          children: [
            PageHeader(
              title: widget.playlistName,
              subtitle: _loading
                  ? null
                  : FolderStrings.shownSummary(
                      gameCount([for (final r in visible) r.filePath]),
                      gameCount([for (final r in _roms) r.filePath]),
                      formatBytes(
                          visible.fold(0, (sum, r) => sum + (r.fileSize ?? 0))),
                    ),
              leading: const PageBackCrumb(crumb: FolderStrings.crumbLibrary),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
