import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import '../services/play_view.dart';
import '../services/ra_image_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/ui_tokens.dart';
import '../models/fetch_plan.dart';
import '../models/folder_stats.dart';
import '../models/home_sort.dart';
import '../services/credentials.dart';
import '../services/folder_grouping.dart';
import '../services/fetch_pipeline.dart';
import '../services/fetch_run.dart';
import '../services/fetch_scope.dart';
import '../services/app_mode.dart';
import '../services/scan_run.dart';
import '../widgets/artwork_download.dart';
import '../widgets/found_artwork_list.dart';
import '../widgets/fetch_fab.dart';
import '../widgets/fetch_tasks_dialog.dart';
import 'folder_view.dart';
import '../services/log_service.dart';
import '../services/ra_cache.dart';
import '../services/ra_service.dart';
import '../services/console_map.dart';
import '../services/display_name.dart';
import '../services/favorite_systems.dart';
import '../services/library_folders.dart';
import '../widgets/pick_library_folder.dart';
import '../services/member_key.dart';
import '../services/playlist_store.dart';
import '../services/pref_keys.dart';
import '../services/scan_settings.dart';
import '../services/settings_bus.dart';
import '../services/want_to_play_store.dart';
import '../widgets/hide_while_typing.dart';
import '../widgets/home_search.dart';
import '../services/library.dart';
import '../services/disc_grouping.dart' show gameCount;
import '../services/scraper/frontend_import.dart';
import '../services/scraper/rom_path_key.dart';
import '../services/scraper/scraped_store.dart';
import '../services/folder_freshness.dart';
import '../services/new_files_notice.dart';
import '../services/incremental_scan.dart';
import '../models/user_progress.dart';
import '../models/game_entry.dart';
import '../widgets/library_tiles.dart';
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/ui/ui_button.dart';
import '../widgets/ui/ui_dialog.dart';
import '../widgets/ui/ui_dropdown.dart';
import '../widgets/ra_image.dart';
import '../widgets/require_credentials.dart';
import 'playlist_view.dart';
import 'scan_health_screen.dart';
import '../widgets/ui/ui_focusable.dart';
import '../strings.dart';

/// Set by the setup wizard to ask for a full first sweep, and cleared by
/// whichever [HomeScreen] takes it.
///
/// A listenable rather than a plain flag because setup has two exits: a first
/// run installs a fresh [HomeScreen] that picks the request up as it starts,
/// while re-running from Settings returns to one that is already mounted and
/// will never run `initState` again. Top-level rather than a constructor
/// field because [AppShell] builds its bodies as a const list.
final ValueNotifier<bool> firstScanRequest = ValueNotifier(false);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final PlaylistStore _playlistStore = PlaylistStore();
  final Library _lib = Library.instance;
  List<Playlist> _playlists = [];

  // Member keys the library can currently show; the playlist cards count only
  // these, so a deleted game stops inflating the number.
  Map<String, List<String>> _livePathsByKey = {};
  bool _isRunning = false;
  int _checked = 0;
  List<String> _roots = const [];
  Set<String> _offline = const {};
  List<Directory> _subfolders = [];
  final Map<String, FolderStats> _stats = {};

  // Titles whose RA set grew during the current sweep; summarized after it.
  final List<String> _setUpdates = [];

  // Resolved RA console id per subfolder path, used to pick its picture.
  final Map<String, int?> _folderConsoleIds = {};

  HomeSort _homeSort = HomeSort.alphabetical;
  bool get _combineSystems => combineSystemsListenable.value;
  NameMode get _nameMode => nameModeListenable.value;

  // The grid mirrors Library.summaries(), the single source of truth for which
  // systems exist: a folder shows only when it's a non-empty system there (a
  // positive stat). Ignored, missing, out-of-root, and empty systems are all
  // dropped by summaries, so they never get a stat and never show. Scans still
  // walk `_subfolders` (the raw disk list), so a folder that gains ROMs comes
  // back on the next stats load.
  List<Directory> get _presentSubfolders => [
    for (final d in _subfolders)
      if ((_stats[d.path]?.totalGames ?? 0) > 0) d,
  ];

  List<Directory> get _sortedSubfolders {
    final list = List<Directory>.from(_presentSubfolders);
    list.sort(
      (a, b) => compareByHomeSort(
        a,
        b,
        sort: _homeSort,
        name: (d) => p.basename(d.path),
        sizeBytes: (d) => _stats[d.path]?.totalSizeBytes ?? 0,
        gameCount: (d) => _stats[d.path]?.titles ?? 0,
        consoleId: (d) => _folderConsoleIds[d.path],
      ),
    );
    return list;
  }

  // Folders grouped by console id; only used when _combineSystems is on.
  List<({ConsoleGroup group, FolderStats agg, String label})>
  get _combinedEntries {
    final paths = _presentSubfolders.map((d) => d.path).toList();
    final groups = groupFoldersByConsoleId(paths, _folderConsoleIds);
    final entries = groups.map((g) {
      final statsList = [
        for (final pth in g.folderPaths) _stats[pth] ?? FolderStats(path: pth),
      ];
      final agg = g.consoleId != null
          ? aggregateFolderStats(g.consoleId!, statsList)
          : statsList.first;
      final label = displayNameFor(
        mode: _nameMode,
        consoleId: g.consoleId,
        folderPaths: g.folderPaths,
      );
      return (group: g, agg: agg, label: label);
    }).toList();

    entries.sort(
      (a, b) => compareByHomeSort(
        a,
        b,
        sort: _homeSort,
        name: (e) => e.label,
        sizeBytes: (e) => e.agg.totalSizeBytes,
        gameCount: (e) => e.agg.titles,
        consoleId: (e) => e.group.consoleId,
      ),
    );
    return entries;
  }

  Set<String> _enabledExtensions = {...kDefaultRomExtensions};
  Set<String> _ignoredFolders = {};
  // Folder names pinned to the top of the grid (see FavoriteSystems).
  Set<String> _favorites = {};

  int _folderIndex = 0; // 1-based folder we're currently on
  int _folderCount = 0; // total folders in this run
  int _scanAllTotal = 0; // estimated total ROMs across all folders
  String? _currentFolder;
  ScanRun? _run;

  String _scanAllLabel() {
    return LibraryStrings.scanAllProgress(
      _folderIndex,
      _folderCount,
      _currentFolder ?? '',
      _checked,
      _scanAllTotal,
    );
  }

  // Folder card numbers, derived from what the run just saved.
  FolderStats _statsFrom(FolderRunResult result) {
    final games = result.saved.games;
    return FolderStats(
      path: result.saved.systemPath,
      totalGames: games.length,
      titles: gameCount([for (final g in games) g.filePath]),
      totalSizeBytes: games.fold<int>(0, (sum, g) => sum + (g.fileSize ?? 0)),
      gamesScanned: games.where((g) => g.matched || g.noMatch).length,
      gamesWithAchievements: games.where((g) => g.earnable).length,
      matchedTitles: gameCount([
        for (final g in games)
          if (g.earnable) g.filePath,
      ]),
      lastScanned: result.cancelled ? null : DateTime.now(),
    );
  }

  @override
  void initState() {
    super.initState();
    settingsChanged.addListener(_onSettingsChanged);
    appModeListenable.addListener(_onModeChanged);
    firstScanRequest.addListener(_consumeFirstScanRequest);
    _lib.addListener(_onLibraryChanged);
    _playlistStore.addListener(_onPlaylistsChanged);
    // Tiles read the shared scraped-data store synchronously for fallback
    // thumbnails, so Home has to repaint whenever it changes: on the initial
    // warm-up, and again after an import run from Settings or the wizard.
    // Home sits in the shell's IndexedStack, so nothing else would rebuild it.
    ScrapedStore.instance.addListener(_onScrapedChanged);
    ScrapedStore.instance.load();
    _init();
  }

  @override
  void dispose() {
    settingsChanged.removeListener(_onSettingsChanged);
    appModeListenable.removeListener(_onModeChanged);
    firstScanRequest.removeListener(_consumeFirstScanRequest);
    _lib.removeListener(_onLibraryChanged);
    _playlistStore.removeListener(_onPlaylistsChanged);
    ScrapedStore.instance.removeListener(_onScrapedChanged);
    _libraryDebounce?.cancel();
    _playlistDebounce?.cancel();
    super.dispose();
  }

  void _onScrapedChanged() {
    if (mounted) setState(() {});
  }

  // Kiosk drops Update library at once; the settings refresh below only
  // redraws after its rescan of the filters.
  void _onModeChanged() {
    if (mounted) setState(() {});
  }

  Timer? _libraryDebounce;
  Timer? _playlistDebounce;

  // A playlist changed somewhere else: the cull deck's verdicts, a detail
  // dialog, a bulk action. Home sits in the shell's IndexedStack, so switching
  // back to its tab never rebuilds it and the shortcut cards would keep showing
  // the counts from the last time it was visited.
  void _onPlaylistsChanged() {
    // A single action writes several times (one per key of a disc set);
    // coalesce, same as the library listener.
    _playlistDebounce = _coalesce(_playlistDebounce, _refreshPlaylists);
  }

  // One refresh per burst of notifications. A scan is excluded at both ends:
  // it feeds `_stats` live, ahead of what it has saved, and refreshes the
  // cards itself once it finishes.
  Timer? _coalesce(Timer? pending, VoidCallback refresh) {
    if (!mounted || _isRunning) return pending;
    pending?.cancel();
    return Timer(const Duration(milliseconds: 300), () {
      if (mounted && !_isRunning) refresh();
    });
  }

  // The library changed under us: a ROM deleted from the search field, a
  // dialog, another tab, or a file that vanished from disk. Waiting for a
  // screen to pop isn't enough, half of those never leave this screen, so the
  // folder cards and playlist counts would keep showing games that are gone.
  // A scan is excluded: it feeds `_stats` live, ahead of what it has saved.
  void _onLibraryChanged() {
    // One save per system arrives in a burst; coalesce.
    _libraryDebounce = _coalesce(_libraryDebounce, () {
      _loadFolderStats();
      _refreshPlaylists();
    });
  }

  // Any setting changed. Home caches the folder list, the scan filters and
  // the display flags, and the shell's IndexedStack never rebuilds it, so
  // re-read the lot rather than guessing which setting it was.
  Future<void> _onSettingsChanged() async {
    if (!listEquals(libraryFoldersListenable.value, _roots) ||
        !setEquals(offlineFoldersListenable.value, _offline)) {
      _loadSubfolders(); // relists everything by itself
      return;
    }
    await _onScanFiltersChanged();
    if (mounted) setState(() {});
  }

  // A scan filter was edited (Settings, or this screen's own ignore action):
  // re-read it and refresh the folder cards.
  Future<void> _onScanFiltersChanged() async {
    final before = {..._ignoredFolders}; // copied: _loadFilters replaces it
    await _loadFilters();
    if (!mounted || _roots.isEmpty) return;
    // Only the ignore list changes which folders exist; for an extension or
    // excluded-file edit the counts are enough, and relisting would blank
    // every card's stats for nothing.
    if (setEquals(before, _ignoredFolders)) {
      _loadFolderStats();
    } else {
      _loadSubfolders();
    }
  }

  Future<void> _init() async {
    await _loadFilters();
    _favorites = await FavoriteSystems.all();
    await _loadHomeSortPref();
    await _loadUsername();
    // First, so a drive that is off is known before its folder is listed.
    await _lib.refreshMissingSystems();
    if (!mounted) return;
    _loadSubfolders();
    await _refreshPlaylists();
    await _refreshOnBoot();

    // Covers a request made before this screen existed (the first-run exit);
    // a request made while it is already mounted arrives via the listener.
    _consumeFirstScanRequest();
  }

  // One-shot handoff from the setup wizard: a full first sweep, no dialog.
  // `progress` is explicit: matching no longer pulls each game's progress
  // itself, so without it a first scan would show a library at zero for an
  // account that has been playing for years.
  Future<void> _consumeFirstScanRequest() async {
    if (!firstScanRequest.value) return;
    firstScanRequest.value = false;
    if (!mounted) return;
    await _scanAllSystems(
      plan: const FetchPlan(scope: FetchScope.all, match: true, progress: true),
      listWithoutAccount: true,
    );
  }

  // Async lister (same filtering as the scan) so the walk doesn't freeze the UI.
  Future<Map<String, int>> _currentSizesFor(String systemPath) async {
    final files = await _lib.filesIn(systemPath, _enabledExtensions);
    return {for (final f in files) f.path: f.size};
  }

  // On boot: silently re-walk file lists, and offer a
  // fetch if new files turned up.
  Future<void> _refreshOnBoot() async {
    final diff = await _refreshFiles();
    if (!mounted || diff.newUnmatched == 0) return;
    final n = diff.newUnmatched;
    // The desktop side menu carries the offer as a notice instead.
    if (context.hasSideMenuLayout) {
      newFilesNoticeListenable.value = (count: n, onFetch: _scanAllSystems);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(LibraryStrings.newFilesFound(n)),
        persist: false,
        action: _isRunning
            ? null
            : SnackBarAction(
                label: LibraryStrings.fetchAction,
                onPressed: _scanAllSystems,
              ),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  // Re-walks folders for added/removed files, no hashing, no RA calls.
  // Never-scanned folders are skipped so a fresh library isn't one giant
  // "new files" batch.
  Future<({int added, int removed, int newUnmatched})> _refreshFiles() async {
    var added = 0;
    var removed = 0;
    var newUnmatched = 0;
    for (final dir in List<Directory>.from(_subfolders)) {
      final data = await _lib.load(dir.path);
      final consoleId = await ScanSettings.consoleIdForFolder(dir.path);
      final raSupported = ConsoleMap.isRaSupported(consoleId);
      // A never-scanned RA folder waits for a full hash scan (Update library);
      // diffing an empty one would flag every file as new-to-fetch. Non-RA /
      // unknown folders are never hashed, so bootstrap their size-only entries
      // here instead (otherwise they'd stay empty forever).
      if (data.games.isEmpty && raSupported) continue;
      final files = await _lib.filesIn(dir.path, _enabledExtensions);
      final byPath = {for (final g in data.games) g.filePath: g};
      final currentPaths = {for (final f in files) f.path};

      final removedHere = data.games
          .where((g) => !currentPaths.contains(g.filePath))
          .length;
      final games = <GameEntry>[];
      var addedHere = 0;
      for (final f in files) {
        final existing = byPath[f.path];
        if (existing != null) {
          games.add(existing);
          continue;
        }
        addedHere++;
        games.add(GameEntry.unscanned(f.path, fileSize: f.size));
      }
      // Saved too when a game has no day it was added yet (stored before the
      // app kept one): the save gives it its date on the disk.
      if (addedHere == 0 &&
          removedHere == 0 &&
          games.every((g) => g.added != null)) {
        continue;
      }
      added += addedHere;
      removed += removedHere;
      // Only RA-supported folders have anything to fetch; don't prompt for the rest.
      if (raSupported) newUnmatched += addedHere;

      await _lib.save(data.copyWith(games: games, consoleId: consoleId));
    }
    if (added > 0 || removed > 0) await _loadFolderStats();
    return (added: added, removed: removed, newUnmatched: newUnmatched);
  }

  Future<void> _loadHomeSortPref() async {
    final prefs = await SharedPreferences.getInstance();
    final v = HomeSort.values.asNameMap()[prefs.getString(PrefKeys.homeSort)];
    if (v != null && mounted) setState(() => _homeSort = v);
  }

  Future<void> _loadUsername() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(PrefKeys.raUsername) ?? '';
    // FetchFab reads the cached picture straight from prefs; refresh it here in
    // the background so the next read is current.
    if (name.isNotEmpty) _refreshAvatar();
  }

  // Resolve the avatar from RA's authoritative UserPic path; the media host is
  // case-sensitive, so a URL built from the typed username can serve a stale
  // legacy image. The path is stable, so a version param busts a changed avatar.
  // A failed fetch keeps the last-known picture.
  Future<void> _refreshAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    final username = prefs.getString(PrefKeys.raUsername) ?? '';
    final apiKey = await readApiKey();
    if (username.isEmpty || apiKey.isEmpty) return;
    try {
      final path = await RaService(
        username: username,
        apiKey: apiKey,
      ).getUserPicPath();
      // The user may have signed out while it was on its way.
      if (await savedUsername() != username) return;
      final version = DateTime.now().millisecondsSinceEpoch;
      await raCacheManager.downloadFile(raAvatarUrl(path, version: version));
      await prefs.setString(PrefKeys.raAvatarPath, path);
      await prefs.setInt(PrefKeys.raAvatarVersion, version);
      // Tell any mounted FetchFab to re-read; it cached the old prefs when it
      // mounted, which on a first launch is before this resolves.
      raAvatarListenable.value++;
    } on RaHttpException catch (e) {
      // The key no longer works: Settings asks for it again.
      if (e.status != 401) return;
      await prefs.remove(PrefKeys.raAvatarPath);
      raAvatarListenable.value++;
    } catch (_) {
      // Keep the previously cached avatar.
    }
  }

  // Re-derives Played and Want to Play, and re-reads which member keys the
  // library can still show so the playlist cards stop counting deleted games.
  // All three come off the same index a playlist view lists from, so a card's
  // count and its contents can't disagree.
  //
  // Want to Play is matched against [WantToPlayStore]'s cached RA game ids
  // (last written by a fetch's sweep, see _runScanAll) rather than fetched
  // here: this runs on every library load, and RA has no cheap "did this
  // change" check for it.
  Future<void> _refreshPlaylists() async {
    final rows = await _lib.searchIndex();
    final wantToPlayIds = await WantToPlayStore.read();
    final live = <String, List<String>>{};
    final played = <String>{};
    final wantToPlay = <String>{};
    for (final r in rows) {
      final key = memberKeyFor(gameId: r.gameId, version: r.version, filePath: r.filePath);
      live.putIfAbsent(key, () => []).add(r.filePath);
      if (r.earnable && (r.earnedAchievements ?? 0) > 0) played.add(key);
      if (r.gameId != null && wantToPlayIds.contains(r.gameId)) {
        wantToPlay.add(key);
      }
    }
    await _playlistStore.setMembers(playedId, played);
    await _playlistStore.setMembers(wantToPlayId, wantToPlay);
    _playlists = await _playlistStore.all();
    if (mounted) setState(() => _livePathsByKey = live);
  }

  Future<void> _loadFilters() async {
    final extensions = await ScanSettings.enabledExtensions();
    final ignored = await ScanSettings.ignoredFolders();
    if (!mounted) return;
    setState(() {
      _enabledExtensions = extensions;
      _ignoredFolders = ignored.map((e) => e.toLowerCase()).toSet();
    });
  }

  // The system folders of every library folder: what is on disk, or what is
  // known of one that can't be reached.
  void _loadSubfolders() {
    final roots = libraryFoldersListenable.value;
    final offline = offlineFoldersListenable.value;
    final subs = <Directory>[];
    for (final root in roots) {
      try {
        subs.addAll(offline.contains(romPathKey(root))
            ? _lib.systemsIn(root).map(Directory.new)
            : Directory(root).listSync().whereType<Directory>());
      } on FileSystemException catch (e) {
        // Gone since the last look; the next one marks it offline.
        LogService.error('HomeScreen/loadSubfolders', 'Cannot list $root',
            err: e);
        subs.addAll(_lib.systemsIn(root).map(Directory.new));
      }
    }
    setState(() {
      _roots = roots;
      _offline = offline;
      _subfolders = [
        for (final d in subs)
          if (!ScanSettings.isFolderIgnored(d.path, _ignoredFolders)) d,
      ];
      _stats.clear();
      _folderConsoleIds.clear();
    });
    _loadFolderConsoleIds();
    _loadFolderStats();
  }

  // Re-reads the root for added/removed subfolders AND re-walks file lists,
  // then reports the combined diff.
  /// [quiet] skips the summary snackbar, for when this is the first phase of a
  /// larger run rather than something the user asked for on its own.
  Future<void> _refreshFolders({bool quiet = false}) async {
    if (_roots.isEmpty) return;
    final before = _subfolders.map((d) => d.path).toSet();
    await _lib.refreshMissingSystems();
    if (!mounted) return;
    _loadSubfolders();
    final after = _subfolders.map((d) => d.path).toSet();
    final foldersAdded = after.difference(before).length;
    final foldersRemoved = before.difference(after).length;

    final diff = await _refreshFiles();
    if (!mounted || quiet) return;

    final parts = <String>[];
    if (foldersAdded > 0 || foldersRemoved > 0) {
      parts.add(LibraryStrings.refreshedFolders(foldersAdded, foldersRemoved));
    }
    parts.add(LibraryStrings.refreshedFiles(diff.added, diff.removed));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(LibraryStrings.refreshed(parts)),
        persist: false,
        action: diff.newUnmatched > 0 && !_isRunning
            ? SnackBarAction(
                label: LibraryStrings.fetchAction,
                onPressed: _scanAllSystems,
              )
            : null,
        duration: const Duration(seconds: 5),
      ),
    );
  }

  // Resolves console ids for the grid pictures. Best-effort, cosmetic.
  Future<void> _loadFolderConsoleIds() async {
    final dirs = List<Directory>.from(_subfolders);
    for (final dir in dirs) {
      final id = await ScanSettings.consoleIdForFolder(dir.path);
      if (!mounted) return;
      setState(() => _folderConsoleIds[dir.path] = id);
    }
  }

  // Summaries come from the home index; no disk walk here.
  Future<void> _loadFolderStats() async {
    final summaries = await _lib.summaries();
    if (!mounted) return;
    setState(() {
      for (final s in summaries) {
        _stats[s.systemPath] = FolderStats(
          path: s.systemPath,
          totalGames: s.totalGames,
          titles: s.titles,
          totalSizeBytes: s.totalSizeBytes,
          gamesScanned: s.gamesScanned,
          gamesWithAchievements: s.gamesWithAchievements,
          matchedTitles: s.matchedTitles,
          lastScanned: s.lastScanned,
        );
        if (s.consoleId != null) _folderConsoleIds[s.systemPath] = s.consoleId;
      }
    });
  }

  Future<void> _pickFolder() => addLibraryFolder(context);

  // Pushes a folder view and refreshes stats + the playlists on return.
  void _openFolderView(FolderView view) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => view)).then((_) {
      if (_roots.isNotEmpty) _loadFolderStats();
      _refreshPlaylists();
    });
  }

  void _openSubfolder(String dirPath) => _openFolderView(
    FolderView(
      folderPaths: [dirPath],
      title: displayNameFor(
        mode: _nameMode,
        consoleId: _folderConsoleIds[dirPath],
        folderPaths: [dirPath],
      ),
      enabledExtensions: _enabledExtensions,
    ),
  );

  void _openCombined(ConsoleGroup group, String label) => _openFolderView(
    FolderView(
      folderPaths: group.folderPaths,
      title: label,
      consoleId: group.consoleId,
      enabledExtensions: _enabledExtensions,
    ),
  );

  // [paths] is one folder, or every folder of a combined console group. The
  // ignore action only makes sense for a single folder.
  Future<void> _showFolderMenu(Offset position, List<String> paths) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final name = p.basename(paths.first);
    final favorite = FavoriteSystems.isFavorite(_favorites, paths);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: 'favorite',
          child: UiFocusZoom(
            child: Row(
              children: [
                Icon(
                  favorite ? Icons.favorite : Icons.favorite_border,
                  size: 18,
                  color: favorite ? context.ui.favoriteFill : context.ui.text,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    favorite
                        ? LibraryStrings.removeFromFavorites
                        : LibraryStrings.favorite,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (paths.length == 1)
          PopupMenuItem(
            value: 'ignore',
            child: UiFocusZoom(
              child: Row(
                children: [
                  const Icon(Icons.visibility_off, size: 18),
                  const SizedBox(width: 8),
                  Flexible(child: Text(LibraryStrings.ignoreFolder(name))),
                ],
              ),
            ),
          ),
      ],
    );
    if (choice == 'ignore') await _ignoreFolder(name);
    if (choice == 'favorite') await _toggleFavorite(paths, favorite);
  }

  // A combined group follows its first folder, so the whole group flips
  // together rather than splitting across the two sections.
  Future<void> _toggleFavorite(List<String> paths, bool favorite) async {
    var updated = _favorites;
    for (final path in paths) {
      final isFavorite = FavoriteSystems.isFavorite(updated, [path]);
      if (isFavorite != favorite) continue; // already on the target side
      updated = await FavoriteSystems.toggle(path);
    }
    if (mounted) setState(() => _favorites = updated);
  }

  // The cards refresh through the scanFiltersListenable listener.
  Future<void> _ignoreFolder(String name) async {
    await ScanSettings.addIgnoredFolder(name);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(LibraryStrings.ignoringFolder(name)),
          persist: false,
          action: SnackBarAction(
            label: LibraryStrings.undo,
            onPressed: () => _unignoreFolder(name),
          ),
        ),
      );
    }
  }

  Future<void> _unignoreFolder(String name) async {
    final remaining = (await ScanSettings.ignoredFolders())
        .where((e) => e.toLowerCase() != name.toLowerCase())
        .toList();
    await ScanSettings.setIgnoredFolders(remaining.join(', '));
  }

  // Sweeps every subfolder in turn, updating each folder card live.
  // [plan] pre-builds the run and skips the task dialog, used by the setup
  // wizard's first scan. Interactive callers pass nothing and get the dialog.
  // Declining the confirm skips only the prune; the update still runs.
  Future<void> _pruneMissing() async {
    final missing = await _lib.missingSystemNames();
    if (!mounted) return;
    if (missing.isEmpty) {
      _notify(LibraryStrings.noMissingSystems);
      return;
    }
    // Naming them matters: this delete can't be undone.
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => UiDialog(
        title: LibraryStrings.removeMissingTitle(missing.length),
        actions: [
          UiButton(
            label: LibraryStrings.cancelButton,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          UiButton(
            label: LibraryStrings.removeButton,
            variant: UiButtonVariant.danger,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
        child: Text(LibraryStrings.removeMissingBody(missing)),
      ),
    );
    if (ok != true) return;
    final removed = await _lib.pruneMissingSystems();
    _notify(LibraryStrings.removedMissing(removed));
  }

  /// With [listWithoutAccount], someone who isn't signed in still gets every
  /// game listed, only without achievements.
  Future<void> _scanAllSystems({
    FetchPlan? plan,
    bool listWithoutAccount = false,
  }) async {
    // A stale snackbar action (its onPressed was built before the run started)
    // or the folder view's FAB could otherwise start a second run over the same
    // folders; both would write the same SystemData and one would lose.
    if (ScanRun.busy) return;
    plan ??= await showFetchTasksDialog(context, global: true);
    if (plan == null || !mounted) return;
    newFilesNoticeListenable.value = null; // this run fetches them

    // Phase one, local and free: re-walk the disk so folders and files added
    // since the last run are part of this one. Quiet, because the scan that
    // follows has its own bar and its own summary; two snackbars in a row for
    // one press is noise.
    if (plan.refresh) {
      await _refreshFolders(quiet: true);
      if (!mounted) return;
    }
    if (plan.pruneMissing) {
      await _pruneMissing();
      if (!mounted) return;
    }

    // Progress needs no files, so a game out of reach still gets its own.
    final away = [
      for (final r in _roots)
        if (_offline.contains(romPathKey(r))) r,
    ];
    final dirs = [
      for (final d in _subfolders)
        if (plan.progress || !isOffline(d.path)) d,
    ];
    if (dirs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(away.isEmpty
              ? LibraryStrings.noSubfolders
              : LibraryStrings.notScannedOffline(away)),
        ),
      );
      return;
    }

    // Credentials only needed when we hit the network.
    (String, String)? credentials;
    if (plan.match || plan.progress || plan.refreshLists) {
      credentials = listWithoutAccount
          ? await savedCredentials()
          : await requireCredentials(context);
      if (credentials == null && !listWithoutAccount) return;
      if (!mounted) return;
    }

    // Re-pull game/hash lists first so a match step in this run sees them.
    if (plan.refreshLists && credentials != null) {
      await _refreshRaLists(credentials);
      if (!plan.match && !plan.progress) {
        _notify(LibraryStrings.raListsRefreshed);
        return;
      }
    }

    final summaryByPath = {
      for (final s in await _lib.summaries()) s.systemPath: s,
    };
    // Walked over `dirs`, not over the summaries: a folder that was never
    // scanned has no summary at all, and it is exactly the one the narrow
    // scopes must catch. Beyond that, any folder still holding an unresolved
    // game counts, not just an untouched one: a cancelled sweep leaves a
    // folder part-scanned and "only unfetched" has to pick it back up.
    final unfetched = <String>{};
    for (final d in dirs) {
      final s = summaryByPath[d.path];
      if (s == null || s.gamesScanned < s.totalGames) unfetched.add(d.path);
    }
    // Stored games are only needed for the `changed` scope.
    // Loads every system file + re-walks every folder serially to
    // build the diff; fine at current library sizes, parallelize if it drags.
    final changedScanCache = <String, List<GameEntry>>{};
    final currentSizesCache = <String, Map<String, int>>{};
    if (plan.scope == FetchScope.changedFolders) {
      for (final d in dirs) {
        changedScanCache[d.path] = (await _lib.load(d.path)).games;
        currentSizesCache[d.path] = await _currentSizesFor(d.path);
      }
    }
    final freshness = plan.scope == FetchScope.changedFolders
        ? classifyFolders(
            systemPaths: dirs.map((d) => d.path).toList(),
            storedGames: (path) =>
                changedScanCache[path] ?? const <GameEntry>[],
            folderExists: (path) => Directory(path).existsSync(),
            currentSizes: (path) => currentSizesCache[path] ?? const {},
          )
        : const FolderFreshness(gone: [], changed: []);
    final targetPaths = resolveScopeFolders(
      scope: plan.scope,
      allFolders: dirs.map((d) => d.path).toList(),
      changedFolders: freshness.changed,
      unfetchedFolders: unfetched,
    ).toSet();
    final targets = dirs.where((d) => targetPaths.contains(d.path)).toList();
    if (targets.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(LibraryStrings.noFoldersMatchScope)),
      );
      return;
    }

    LogService.info(
      'HomeScreen/scanAllSystems',
      'Starting sweep of ${targets.length} subfolders',
    );

    final service = credentials == null
        ? null
        : RaService(username: credentials.$1, apiKey: credentials.$2);

    final onlyUnfetched = !plan.matchReFetchAll;
    // Folders the runner could do nothing with (unmapped folder name, or a
    // console RetroAchievements doesn't cover). The per-folder view already
    // says so on its own; without this the global sweep passed over them in
    // silence and the system just looked unscanned.
    final skipped = <String>[];

    final run = ScanRun();
    setState(() {
      _run = run;
      _isRunning = true;
      _checked = 0;
      _folderCount = targets.length;
      _folderIndex = 0;
      _scanAllTotal = 0;
    });
    // Counting walks every folder, which on a big library takes long enough
    // that starting it without a bar reads as a hung app. Show an
    // indeterminate one with Cancel live, then fill the total in.
    run.start(label: _scanAllLabel());

    // The bar lives above the Navigator, so every exit from here has to stop
    // it: an early return or a throw would otherwise leave it up for the rest
    // of the session, with a Cancel button wired to a dead sweep.
    try {
      // Nothing is looked up without an account, so there is nothing to count.
      final total = service == null
          ? 0
          : await _sweepTotal(targets, plan, onlyUnfetched);
      if (!mounted) return;
      setState(() => _scanAllTotal = total);
      run.addTotal(total);
      _setUpdates.clear();
      skipped.clear();

      // Sweep-wide caches: one game list per console, one detail per game.
      final raCache = RaCache();
      final detailCache = <int, (GameInfo, UserProgress)>{};

      // One completion sweep for the whole run: ceil(playedGames/500) requests
      // no matter how many folders or ROMs follow, shared with every folder
      // below. A failed sweep leaves this null, and the runner then writes no
      // progress at all rather than zeroing what is already stored. Inside the
      // bar, because on a big account it is the slowest thing before hashing.
      Map<int, CompletedGame>? progressByGameId;
      if (plan.progress && service != null) {
        final sweep = await fetchCompletionSweep(service, 'HomeScreen/scan');
        progressByGameId = sweep.byGameId;
        if (!mounted) return;
        if (sweep.userMessage != null) _notify(sweep.userMessage!);

        // RA has no write endpoint for Want to Play (adding/removing is
        // website-only), so this just pulls the account's current list. A
        // failed fetch leaves the previous sync in place rather than clearing
        // the local playlist.
        try {
          await WantToPlayStore.write(await service.getUserWantToPlayList());
        } catch (e) {
          LogService.error('HomeScreen/scan', 'want-to-play sync: $e');
        }
      }

      for (final dir in targets) {
        if (!mounted || run.cancelled) break;
        setState(() {
          _folderIndex++;
          _currentFolder = p.basename(dir.path);
        });
        run.relabel(_scanAllLabel());

        final result = await runFolderFetch(
          folderPath: dir.path,
          plan: plan,
          extensions: _enabledExtensions,
          library: _lib,
          run: run,
          raCache: raCache,
          detailCache: detailCache,
          service: service,
          progressByGameId: progressByGameId,
          logContext: 'HomeScreen/scan',
          onEntry: (_) {
            if (!mounted) return;
            setState(() => _checked++);
            run.relabel(_scanAllLabel());
          },
        );
        _setUpdates.addAll(result.setUpdates);
        if (result.skipReason != null) {
          skipped.add(
            LibraryStrings.skippedEntry(
              p.basename(dir.path),
              result.skipReason!,
            ),
          );
        }
        if (mounted) {
          setState(() => _stats[dir.path] = _statsFrom(result));
        }
      }
    } finally {
      run.stop();
      // Cleared here, not after the block: a throw out of the sweep would
      // otherwise leave _isRunning latched for the session, and every folder
      // card stays untappable with no bar on screen to explain why.
      if (mounted) {
        setState(() {
          _isRunning = false;
          _currentFolder = null;
        });
      }
    }

    if (mounted) {
      if (away.isNotEmpty && plan.match) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(LibraryStrings.notScannedOffline(away)),
            duration: const Duration(seconds: 8),
          ),
        );
      }
      if (service == null && listWithoutAccount) {
        _notify(LibraryStrings.listedWithoutAccount, seconds: 8);
      } else if (skipped.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(LibraryStrings.skippedSystems(skipped)),
            duration: const Duration(seconds: 8),
          ),
        );
      }
      if (_setUpdates.isNotEmpty) {
        final n = _setUpdates.length;
        final sample = _setUpdates.take(3).join(CommonStrings.listSep);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(LibraryStrings.setUpdates(n, sample)),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    }
    // The sweep resynced progress and rebuilt each system's file list. The
    // library listener stays out of its way while it runs, so the cards and
    // Played are refreshed once here instead.
    if (mounted) {
      await _loadFolderStats();
      await _refreshPlaylists();
    }

    LogService.info(
      'HomeScreen/scanAllSystems',
      'Sweep finished: $_checked ROMs checked'
          '${(_run?.cancelled ?? false) ? ' (cancelled)' : ''}',
    );

    // Offer to import what other apps on this device have for these games.
    if (_roots.isNotEmpty && !(_run?.cancelled ?? false) && mounted) {
      await _offerScrapedImport();
      if (mounted) await offerArtworkDownload(context);
    }
  }

  // Asks after a scan which apps' artwork to import, so it fills RA gaps for
  // the games just scanned. Silent when it has all been imported before.
  Future<void> _offerScrapedImport() async {
    try {
      final found = <FrontendImport>[];
      for (final i in await findFrontendImports(
          _roots, await Library.instance.allRomPaths())) {
        if (!await ScrapedStore.instance.hasAll(i.frontendId, i.games)) {
          found.add(i);
        }
      }
      if (found.isEmpty || !mounted) return;
      final imported = await showFoundArtworkDialog(context, found);
      if (imported != null) _notify(ArtworkStrings.imported(gamesIn(imported)));
    } catch (e) {
      LogService.error(
        'HomeScreen/offerScrapedImport',
        'import failed',
        err: e,
      );
    }
  }

  void _notify(String message, {int seconds = 2}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: Duration(seconds: seconds)),
    );
  }

  // Re-pulls each console's game+hash list so new games match without a rescan.
  Future<void> _refreshRaLists((String, String) creds) async {
    final (username, apiKey) = creds;
    final service = RaService(username: username, apiKey: apiKey);
    final cache = RaCache();
    final summaries = await _lib.summaries();
    final consoleIds = <int>{
      for (final s in summaries)
        if (s.consoleId != null) s.consoleId!,
    };
    for (final consoleId in consoleIds) {
      try {
        await cache.refreshConsole(consoleId, service);
      } catch (e) {
        LogService.error('home/refreshLists', 'console $consoleId: $e');
      }
    }
    _refreshAvatar(); // cheap standalone fetch; not part of the re-pull
  }

  Widget _buildSyncControls() => FetchFab(onPressed: _scanAllSystems);

  // How many items this sweep will actually tick off, so the progress bar's
  // denominator matches its numerator. Counting the *files about to be
  // processed* rather than the games a previous scan happened to record: on a
  // first run nothing is recorded yet, which used to leave the bar reading
  // things like "1400/53" and pinned at 100% from item 54 onward.
  //
  // Costs one directory walk per folder up front. That is cheap beside hashing,
  // which reads every ROM end to end.
  Future<int> _sweepTotal(
    List<Directory> targets,
    FetchPlan plan,
    bool onlyUnfetched,
  ) async {
    var total = 0;
    for (final dir in targets) {
      if (!mounted || (_run?.cancelled ?? false)) break;
      if (plan.match && !isOffline(dir.path)) {
        final files = await _lib.filesIn(dir.path, _enabledExtensions);
        if (!onlyUnfetched) {
          total += files.length;
          continue;
        }
        // Same filter the folder scan applies, so the two agree.
        final consoleId = await ScanSettings.consoleIdForFolder(dir.path);
        final stored = {
          for (final g in (await _lib.load(dir.path)).games) g.filePath: g,
        };
        total += files
            .where((f) => !isResolvedEntry(stored[f.path], consoleId))
            .length;
      } else if (plan.progress) {
        // The progress-only pass ticks once per game that has an RA id.
        final stored = (await _lib.load(dir.path)).games;
        total += stored.where((g) => g.gameId != null).length;
      }
    }
    return total;
  }

  // Phone held sideways: show the shortcuts as chips (like portrait) and a
  // tighter system grid, rather than the desktop's big leading cards.
  @override
  Widget build(BuildContext context) {
    Widget grid([Widget? searchField]) => _combineSystems
        ? _buildCombinedGrid(searchField)
        : _buildSubfolderGrid(searchField);
    // The desktop layout carries the page header (title and totals) and a
    // toolbar.
    final desktop = context.hasSideMenuLayout;
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (desktop && _roots.isEmpty) _pageHeader(null),
          if (!desktop)
            PhoneHeader(
              title: ShellStrings.navLibrary,
              // Scan health is a desktop-sized report; phones don't get it.
              actions: [
                if (!_isNarrow && !context.isLandscapePhone && playView.scan)
                  PhoneIconButton(
                    icon: Icons.verified_user_outlined,
                    tooltip: LibraryStrings.scanHealthTooltip,
                    onPressed: _openScanHealth,
                  ),
              ],
            ),
          // Picker header shows only until a folder is chosen.
          if (_roots.isEmpty) _buildHeader(),
          Expanded(
            child: _roots.isEmpty
                ? grid()
                : HomeSearch(
                    store: _playlistStore,
                    onPlaylistChanged: _refreshPlaylists,
                    header: desktop ? _pageHeader : null,
                    idleTrailing: desktop ? _desktopTools() : const [],
                    onOpenFolder: _openSubfolder,
                    idle: grid,
                  ),
          ),
        ],
      ),
      // The scan/sync button is on the Library tab even before a folder is
      // picked, unless the mode has scanning off.
      floatingActionButton: !playView.scan ||
              (context.isLandscapePhone && _roots.isNotEmpty)
          ? null
          : HideWhileTyping(child: _buildSyncControls()),
    );
  }

  // [searchSummary] replaces the library totals while a search is active.
  Widget _pageHeader(String? searchSummary) => PageHeader(
        title: ShellStrings.navLibrary,
        subtitle: searchSummary ?? _librarySummary(),
      );

  // "1,307 games in 25 systems, 818 GB", over the systems the grid shows.
  String? _librarySummary() {
    final present = _presentSubfolders;
    var games = 0;
    var bytes = 0;
    for (final d in present) {
      games += _stats[d.path]?.titles ?? 0;
      bytes += _stats[d.path]?.totalSizeBytes ?? 0;
    }
    if (games == 0) return null;
    final systems =
        _combineSystems ? _combinedEntries.length : present.length;
    return LibraryStrings.summary(
        groupedCount(games), systems, shownSize(bytes));
  }

  // The desktop toolbar's right side: folder sort and Scan health.
  List<Widget> _desktopTools() {
    final ui = context.ui;
    return [
      Text(LibraryStrings.sortFolders,
          style: ui.body.copyWith(color: ui.muted)),
      const SizedBox(width: 8),
      _sortDropdown(),
      if (playView.scan) ...[
        const SizedBox(width: 16),
        UiButton(
          variant: UiButtonVariant.secondary,
          icon: Icons.verified_user_outlined,
          label: LibraryStrings.scanHealth,
          tooltip: LibraryStrings.scanHealthTooltip,
          // Deliberately stays enabled during a scan; it's read-only.
          onPressed: _openScanHealth,
        ),
      ],
    ];
  }

  Widget _sortDropdown({bool expand = false}) => UiDropdown<HomeSort>(
        value: _homeSort,
        items: [
          for (final s in HomeSort.values) (value: s, label: homeSortLabel(s)),
        ],
        onChanged: _setHomeSort,
        expand: expand,
      );

  void _openScanHealth() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const ScanHealthScreen()));

  Future<void> _setHomeSort(HomeSort v) async {
    setState(() => _homeSort = v);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefKeys.homeSort, v.name);
  }

  // Only rendered while no library folder is picked (so no scan can run).
  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Align(
        alignment: Alignment.centerRight,
        child: UiFocusZoom(
          child: FilledButton.icon(
            icon: const Icon(Icons.folder_open),
            label: const Text(LibraryStrings.pickFolderButton),
            onPressed: _pickFolder,
          ),
        ),
      ),
    );
  }

  bool get _isNarrow => MediaQuery.sizeOf(context).width < kBreakCompact;

  // Shared shell: headed blocks, in order: the built-in shortcuts (All games
  // and playlists), the favorited systems, the rest, then the systems with
  // nothing to earn. Desktop gets the cards of board Y-04, a phone (which
  // passes its [searchField]) one sliding row of shortcuts over plain rows.
  Widget _tiles({
    required List<Widget> favorites,
    required List<Widget> systems,
    required List<Widget> unsupported,
    required Widget? searchField,
  }) {
    final shortcuts = <Widget>[
      if (_subfolders.isNotEmpty)
        ShortcutTile(
          icon: Icons.grid_view,
          label: LibraryStrings.allGames,
          count: LibraryStrings.gameCount(_totalGames()),
          onTap: _isRunning ? null : _openAllGames,
        ),
      for (final pl in _playlists) _buildPlaylistTile(pl),
    ];
    return searchField == null
        ? _cardTiles(
            shortcuts: shortcuts,
            favorites: favorites,
            systems: systems,
            unsupported: unsupported)
        : _phoneTiles(
            searchField: searchField,
            shortcuts: shortcuts,
            favorites: favorites,
            systems: systems,
            unsupported: unsupported);
  }

  Widget _phoneTiles({
    required Widget searchField,
    required List<Widget> shortcuts,
    required List<Widget> favorites,
    required List<Widget> systems,
    required List<Widget> unsupported,
  }) {
    final ui = context.ui;
    final muted = ui.body.copyWith(fontSize: 13, color: ui.muted);
    final summary = _librarySummary();
    final textScale = MediaQuery.textScalerOf(context);
    // A phone on its side, or a narrow window, has room for two columns.
    final columns = _isNarrow ? 1 : 2;
    // Systems RA can't validate (Switch, PS3…, or an unidentified folder) sit
    // in their own block instead of wearing a badge each.
    final blocks = [
      (
        LibraryStrings.favoritesSection,
        LibraryStrings.systemCount(favorites.length),
        favorites,
      ),
      (
        LibraryStrings.systems,
        LibraryStrings.systemCount(systems.length),
        systems,
      ),
      (
        LibraryStrings.noRetroAchievements,
        LibraryStrings.folderCount(unsupported.length),
        unsupported,
      ),
    ].where((b) => b.$3.isNotEmpty);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (summary != null) ...[
                  Text(summary, style: muted),
                  const SizedBox(height: 10),
                ],
                // On its side the round button joins this row: floating, it
                // sat on the right column's counts and menus.
                if (context.isLandscapePhone)
                  Row(
                    children: [
                      Expanded(child: searchField),
                      const SizedBox(width: 12),
                      Text(LibraryStrings.sortFolders, style: muted),
                      const SizedBox(width: 10),
                      _sortDropdown(),
                      if (playView.scan) ...[
                        const SizedBox(width: 12),
                        // As high as the search field beside it.
                        SizedBox.square(
                          dimension: context.controlHeight,
                          child: FittedBox(child: _buildSyncControls()),
                        ),
                      ],
                    ],
                  )
                else ...[
                  searchField,
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(LibraryStrings.sortFolders, style: muted),
                      const SizedBox(width: 10),
                      Expanded(child: _sortDropdown(expand: true)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        if (shortcuts.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: PhoneGroupTitle(LibraryStrings.shortcutsSection,
                note: LibraryStrings.playlistsNote),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 24 + textScale.scale(34),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: shortcuts.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) =>
                    SizedBox(width: 142, child: shortcuts[i]),
              ),
            ),
          ),
        ],
        for (final (title, note, tiles) in blocks) ...[
          SliverToBoxAdapter(child: PhoneGroupTitle(title, note: note)),
          SliverList.list(
            children: [
              for (var r = 0; r < tiles.length; r += columns)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = r; i < r + columns; i++)
                      Expanded(
                        // An empty place still carries the row's line across.
                        child: i < tiles.length
                            ? tiles[i]
                            : Container(height: 1, color: ui.hairline),
                      ),
                  ],
                ),
              Container(height: 1, color: ui.hairline),
            ],
          ),
        ],
        // The last row scrolls clear of the round button.
        SliverToBoxAdapter(child: SizedBox(height: playView.scan ? 88 : 16)),
      ],
    );
  }

  // The wide Library (board Y-04, build A): shortcut tiles, then the system
  // cards, under plain titles with a grey note. Column counts follow the
  // width: 7 shortcuts and 4 cards across at 1440.
  Widget _cardTiles({
    required List<Widget> shortcuts,
    required List<Widget> favorites,
    required List<Widget> systems,
    required List<Widget> unsupported,
  }) {
    final blocks = <({String title, String note, List<Widget> tiles, double h})>[
      if (shortcuts.isNotEmpty)
        (
          title: LibraryStrings.shortcutsSection,
          note: LibraryStrings.playlistsNote,
          tiles: shortcuts,
          h: 62,
        ),
      if (favorites.isNotEmpty)
        (
          title: LibraryStrings.favoritesSection,
          note: LibraryStrings.systemCount(favorites.length),
          tiles: favorites,
          h: SystemCard.height,
        ),
      if (systems.isNotEmpty)
        (
          title: LibraryStrings.systems,
          note: LibraryStrings.systemsNote(systems.length),
          tiles: systems,
          h: SystemCard.height,
        ),
      if (unsupported.isNotEmpty)
        (
          title: LibraryStrings.noRetroAchievements,
          note: LibraryStrings.unsupportedNote(unsupported.length),
          tiles: unsupported,
          h: SystemCard.height,
        ),
    ];
    const side = EdgeInsets.symmetric(horizontal: 29);
    return CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
        for (final b in blocks) ...[
          SliverPadding(
            padding: side,
            sliver: SliverToBoxAdapter(
                child: LibrarySectionTitle(b.title, note: b.note)),
          ),
          SliverPadding(
            padding: side,
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: b.h == 62 ? 170 : SystemCard.maxWidth,
                mainAxisExtent: b.h,
                mainAxisSpacing: b.h == 62 ? 12 : 10,
                crossAxisSpacing: 12,
              ),
              delegate: SliverChildListDelegate(b.tiles),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
      ],
    );
  }

  int _totalGames() => _presentSubfolders.fold(
      0, (sum, d) => sum + (_stats[d.path]?.titles ?? 0));

  // Every game across every system, in the shared folder view: classic
  // filters, no per-system fetch actions (mixed consoles).
  void _openAllGames() => _openFolderView(
    FolderView(
      folderPaths: _subfolders.map((d) => d.path).toList(),
      title: LibraryStrings.allGames,
      enabledExtensions: _enabledExtensions,
      showActions: false,
    ),
  );

  Widget _buildSubfolderGrid(Widget? searchField) {
    if (_roots.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.folder_open, size: 64, color: context.ui.muted),
            const SizedBox(height: 16),
            const Text(LibraryStrings.pickFolderPrompt),
          ],
        ),
      );
    }

    final favorites = <Widget>[];
    final rest = <Widget>[];
    final unsupported = <Widget>[];
    for (final dir in _sortedSubfolders) {
      final displayName = displayNameFor(
        mode: _nameMode,
        consoleId: _folderConsoleIds[dir.path],
        folderPaths: [dir.path],
      );
      final favorite = FavoriteSystems.isFavorite(_favorites, [dir.path]);
      final tile = _systemTile(
        paths: [dir.path],
        name: p.basename(dir.path),
        displayName: displayName,
        stats: _stats[dir.path],
        consoleId: _folderConsoleIds[dir.path],
        place: _roots.length > 1 ? p.dirname(dir.path) : null,
        favorite: favorite,
        onTap: _isRunning ? null : () => _openSubfolder(dir.path),
      );
      _bucketFor(
        favorite: favorite,
        consoleId: _folderConsoleIds[dir.path],
        favorites: favorites,
        systems: rest,
        unsupported: unsupported,
      ).add(tile);
    }
    return _tiles(
      favorites: favorites,
      systems: rest,
      unsupported: unsupported,
      searchField: searchField,
    );
  }

  Widget _buildCombinedGrid(Widget? searchField) {
    final favorites = <Widget>[];
    final rest = <Widget>[];
    final unsupported = <Widget>[];
    for (final entry in _combinedEntries) {
      final g = entry.group;
      final favorite = FavoriteSystems.isFavorite(_favorites, g.folderPaths);
      final tile = _systemTile(
        paths: g.folderPaths,
        name: displayNameFor(
          mode: NameMode.folderName,
          consoleId: g.consoleId,
          folderPaths: g.folderPaths,
        ),
        displayName: entry.label,
        stats: entry.agg,
        consoleId: g.consoleId,
        subtitle: g.folderPaths.length > 1
            ? LibraryStrings.folderCount(g.folderPaths.length,
                away: g.folderPaths.where(isOffline).length)
            : null,
        place: _roots.length > 1 && g.folderPaths.length == 1
            ? p.dirname(g.folderPaths.single)
            : null,
        favorite: favorite,
        onTap: _isRunning ? null : () => _openCombined(g, entry.label),
      );
      _bucketFor(
        favorite: favorite,
        consoleId: g.consoleId,
        favorites: favorites,
        systems: rest,
        unsupported: unsupported,
      ).add(tile);
    }
    return _tiles(
      favorites: favorites,
      systems: rest,
      unsupported: unsupported,
      searchField: searchField,
    );
  }

  // Which block a tile belongs to. A favorite stays under Favorites even when
  // RA doesn't cover it: the user pinned it deliberately.
  List<Widget> _bucketFor({
    required bool favorite,
    required int? consoleId,
    required List<Widget> favorites,
    required List<Widget> systems,
    required List<Widget> unsupported,
  }) {
    if (favorite) return favorites;
    return ConsoleMap.isRaSupported(consoleId) ? systems : unsupported;
  }

  // One system tile (a folder, or a combined console group), with the
  // right-click/long-press menu both shapes share.
  Widget _systemTile({
    required List<String> paths,
    required String name,
    required String displayName,
    required FolderStats? stats,
    required int? consoleId,
    String? subtitle,
    String? place,
    required bool favorite,
    required VoidCallback? onTap,
  }) {
    // A combined tile is out of reach only when all of it is.
    final offline = paths.every(isOffline);
    final menu = _isRunning
        ? null
        : (Offset at) => _showFolderMenu(at, paths);
    return GestureDetector(
      onSecondaryTapDown:
          menu == null ? null : (d) => menu(d.globalPosition),
      onLongPressStart: menu == null ? null : (d) => menu(d.globalPosition),
      child: context.hasSideMenuLayout
          ? SystemCard(
              name: name,
              displayName: displayName,
              stats: stats,
              consoleId: consoleId,
              subtitle: subtitle,
              place: place,
              offline: offline,
              favorite: favorite,
              onTap: onTap,
              onMenu: menu,
            )
          : SystemRow(
              name: name,
              displayName: displayName,
              stats: stats,
              consoleId: consoleId,
              subtitle: subtitle,
              place: place,
              offline: offline,
              favorite: favorite,
              onTap: onTap,
              onMenu: menu,
            ),
    );
  }

  Widget _buildPlaylistTile(Playlist pl) {
    // Only the user's own playlists can be renamed or deleted.
    void menu(Offset at) => _showPlaylistMenu(at, pl);
    return GestureDetector(
      onSecondaryTapDown: pl.builtin ? null : (d) => menu(d.globalPosition),
      onLongPressStart: pl.builtin ? null : (d) => menu(d.globalPosition),
      child: ShortcutTile(
        icon: _playlistIcon(pl),
        label: pl.name,
        count:
            LibraryStrings.gameCount(visibleMemberCount(pl, _livePathsByKey)),
        onTap: () => _openPlaylist(pl),
        onMenu: pl.builtin ? null : menu,
      ),
    );
  }

  IconData _playlistIcon(Playlist pl) => switch (pl.id) {
    playedId => Icons.check_circle_outline,
    wantToPlayId => Icons.bookmark_border,
    trashId => Icons.delete_outline,
    favoritesId => Icons.favorite_border,
    _ => Icons.playlist_add,
  };

  void _openPlaylist(Playlist pl) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => PlaylistView(
        playlistId: pl.id,
        playlistName: pl.name,
        playlistStore: _playlistStore,
      ),
    ),
  ).then((_) => _refreshPlaylists());

  Future<void> _showPlaylistMenu(Offset position, Playlist pl) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: [
        _menuRow('rename', Icons.edit, LibraryStrings.rename),
        _menuRow('delete', Icons.delete_outline, LibraryStrings.delete),
      ],
    );
    if (!mounted) return;
    if (choice == 'rename') {
      final controller = TextEditingController(text: pl.name);
      final name = await showDialog<String>(
        context: context,
        builder: (ctx) => UiDialog(
          title: LibraryStrings.renamePlaylistTitle,
          actions: [
            UiButton(
              label: LibraryStrings.cancelButton,
              variant: UiButtonVariant.secondary,
              onPressed: () => Navigator.pop(ctx),
            ),
            UiButton(
              label: LibraryStrings.saveButton,
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            ),
          ],
          child: TextField(controller: controller, autofocus: true),
        ),
      );
      controller.dispose();
      if (name != null && name.isNotEmpty) {
        await _playlistStore.rename(pl.id, name);
      }
    } else if (choice == 'delete') {
      await _playlistStore.delete(pl.id);
    }
    _playlists = await _playlistStore.all();
    if (mounted) setState(() {});
  }

  PopupMenuItem<String> _menuRow(String value, IconData icon, String label) =>
      PopupMenuItem(
        value: value,
        child: UiFocusZoom(
          child: Row(
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 8),
              Text(label),
            ],
          ),
        ),
      );
}
