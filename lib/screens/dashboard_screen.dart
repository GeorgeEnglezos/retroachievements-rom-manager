import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/folder_stats.dart' show groupedCount;
import '../models/rom_result.dart';
import '../services/app_mode.dart';
import '../services/game_art.dart';
import '../services/home_content.dart';
import '../services/home_file.dart';
import '../services/home_layout.dart';
import '../services/home_pictures.dart';
import '../services/play_view.dart';
import '../services/scan_settings.dart';
import '../services/home_dashboard.dart';
import '../services/log_service.dart';
import '../services/ignored_candidates.dart';
import '../services/library.dart';
import '../services/launch_history.dart';
import '../services/member_key.dart';
import '../services/playlist_store.dart';
import '../services/scraper/scraped_store.dart';
import '../services/settings_bus.dart';
import '../theme/ui_tokens.dart';
import '../widgets/bigpicture/couch_home.dart';
import '../widgets/change_cover_dialog.dart' show canShowPicture, pickPicture;
import '../widgets/game_detail_dialog.dart';
import '../widgets/home/home_dialogs.dart';
import '../widgets/home/home_editor.dart';
import '../widgets/home/home_page.dart';
import '../widgets/home/home_section.dart';
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/rom_actions.dart';
import '../widgets/save_file_as.dart';
import '../widgets/ui/ui_focusable.dart';
import '../strings.dart';
import 'folder_view.dart';
import 'playlist_view.dart';

/// The Home tab for every mode. It loads the dashboard and owns the game
/// actions, then draws the standard Home ([CouchHome]) or the one the user made
/// ([HomePage]), which [HomeEditor] changes. On the desktop layout the
/// page header sits on top, with the library totals as its subtitle. Browsing
/// by system and scanning live on the Library tab.
class DashboardScreen extends StatefulWidget {
  /// Sends the user to the Library tab (owned by the shell) from the empty
  /// state. Null falls back to a plain message.
  final VoidCallback? onOpenLibrary;

  /// Injectable for tests; defaults to the shared instance.
  final Library? library;

  const DashboardScreen({super.key, this.onOpenLibrary, this.library});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late final Library _lib = widget.library ?? Library.instance;
  final PlaylistStore _store = PlaylistStore();
  final _layouts = HomeLayoutStore.instance;
  HomeContent? _content;
  bool _editing = false;
  bool _loading = true;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _lib.addListener(_scheduleLoad);
    settingsChanged.addListener(_scheduleLoad);
    // A game started from here counts as played.
    LaunchHistory.instance.addListener(_scheduleLoad);
    // Read now, before an edit takes the last picture away.
    _hadPictures;
    // Warm the scraped store so a game's detail dialog can fall back to imported
    // artwork, matching the folder/storage screens.
    ScrapedStore.instance.load();
    _load();
  }

  @override
  void dispose() {
    _lib.removeListener(_scheduleLoad);
    settingsChanged.removeListener(_scheduleLoad);
    LaunchHistory.instance.removeListener(_scheduleLoad);
    _debounce?.cancel();
    super.dispose();
  }

  // A scan saves once per system in a burst; coalesce like the other tabs.
  void _scheduleLoad() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _load() async {
    // A wide Home row shows well over a dozen covers; load enough to fill it.
    final content =
        await loadHomeContent(library: _lib, store: _store, limit: 30);
    if (!mounted) return;
    setState(() {
      _content = content;
      _loading = false;
    });
    _fetchArt();
  }

  // Home paints first; games never opened have no art until their detail is
  // fetched, and persisting it notifies the library, which reloads us with the
  // art in place.
  void _fetchArt() {
    final content = _content;
    if (content == null) return;
    final layout = _layoutFor(content);
    final dash = content.dashboard;
    unawaited(fetchHomeArt(
      layout == null
          ? [?dash.spotlight, ?dash.beatSpotlight]
          : [...content.featured(layout), ...content.covered(layout)],
      library: _lib,
    ));
  }

  /// The Home to draw: the user's own, else null for the standard one. That
  /// one is all about achievements, so a library without any gets My shelf.
  HomeLayout? _layoutFor(HomeContent content) =>
      _layouts.value ??
      (content.dashboard.hasContent
          ? null
          : _preset(HomePreset.shelf, content));

  HomeLayout _preset(HomePreset preset, HomeContent content) => presetLayout(
        preset,
        content,
        hasWideArt: (rom) => wideArt(
          rom,
          ScrapedStore.instance.get(rom.filePath),
          gameArtListenable.value,
        ).isNotEmpty,
        hasPicture: (rom, type) =>
            artOfType(type, rom, ScrapedStore.instance.get(rom.filePath))
                .isNotEmpty,
        titleOf: (rom) => listingTitle(rom.gameTitle, rom.fileName),
      );

  // The first time, or with every section gone, editing starts from one of the
  // ready-made Homes.
  Future<void> _edit() async {
    if (_layouts.value?.sections.isNotEmpty ?? false) {
      setState(() => _editing = true);
    } else if (await _startOver() && mounted) {
      setState(() => _editing = true);
    }
  }

  /// False when the user closed the window without deciding.
  Future<bool> _startOver() async {
    final content = _content;
    if (content == null) return false;
    final before = _layouts.value;
    final choice = await chooseHomeStart(
      context,
      presets: {for (final p in HomePreset.values) p: _preset(p, content)},
      content: content,
      actions: _actions,
      canReset: before != null,
    );
    if (choice == null) return false;
    if (choice is KeepHome) return true;
    if (choice is ImportedHome) return _import();
    await _replace(choice is PresetHome ? choice.layout : null);
    if (!mounted) return false;
    if (choice is StandardHome) setState(() => _editing = false);
    return choice is PresetHome;
  }

  /// Puts [layout] in place of the Home there is, which Undo brings back.
  Future<void> _replace(HomeLayout? layout, {int missing = 0}) async {
    final before = _layouts.value;
    await _layouts.save(layout);
    if (!mounted) return;
    _fetchArt();
    if (before == null && missing == 0) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(HomeEditStrings.imported(missing)),
      persist: false,
      action: before == null
          ? null
          : SnackBarAction(
              label: HomeEditStrings.undo,
              onPressed: () => _layouts.save(before),
            ),
    ));
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _export() async {
    final content = _content;
    if (content == null) return;
    final layout = _layoutFor(content) ?? HomeLayout.standard;
    try {
      final where = await saveFileAs(
        dialogTitle: HomeEditStrings.exportDialog,
        fileName: HomeEditStrings.exportFile,
        write: (file) async =>
            file.writeAsString(await exportHome(layout, content)),
      );
      if (where != null) _toast(HomeEditStrings.exported(where));
    } catch (e) {
      LogService.error('Home/export', 'not saved', err: e);
      _toast(HomeEditStrings.exportFailed);
    }
  }

  /// False when nothing was imported.
  Future<bool> _import() async {
    final content = _content;
    if (content == null) return false;
    try {
      final path = (await FilePicker.pickFile(
        dialogTitle: HomeEditStrings.importDialog,
        type: FileType.custom,
        allowedExtensions: ['json'],
      ))
          ?.path;
      if (path == null) return false;
      final (:layout, :missing) = await importHome(
        utf8.decode(await File(path).readAsBytes()),
        content,
        keepPicture: (bytes, extension) async {
          if (!await canShowPicture(Uint8List.fromList(bytes))) return null;
          _hadPictures = true;
          return HomePictures.instance.addBytes(bytes, extension);
        },
      );
      if (!mounted) return false;
      await _replace(layout, missing: missing);
      return mounted;
    } on FormatException {
      _toast(HomeEditStrings.importBad);
    } catch (e) {
      LogService.error('Home/import', 'not opened', err: e);
      _toast(HomeEditStrings.importFailed);
    }
    return false;
  }

  void _doneEditing() {
    setState(() => _editing = false);
    _fetchArt();
    // Nothing can be undone from here on, so the copies of pictures that are
    // no longer on Home can go.
    final kept = {
      for (final s in _layouts.value?.sections ?? const <HomeSection>[])
        ?s.image,
    };
    // Only where Home has or had a picture of the user's own.
    if (!_hadPictures && kept.isEmpty) return;
    _hadPictures = kept.isNotEmpty;
    ScaffoldMessenger.of(context).clearSnackBars();
    unawaited(HomePictures.instance.sweep(kept));
  }

  // Whether the Home that is being edited had such a picture, or got one.
  late bool _hadPictures =
      _layouts.value?.sections.any((s) => s.image != null) ?? false;

  /// Asks for a picture, checks that it can be shown and copies it in.
  Future<String?> _choosePicture() async {
    final messenger = ScaffoldMessenger.of(context);
    final path = await pickPicture(HomeEditStrings.pictureDialog);
    if (path == null) return null;
    try {
      if (await canShowPicture(await File(path).readAsBytes())) {
        final copy = await HomePictures.instance.add(path);
        _hadPictures = true;
        return copy;
      }
    } on FileSystemException {
      // Said below.
    }
    messenger.showSnackBar(
        const SnackBar(content: Text(HomeEditStrings.pictureBad)));
    return null;
  }

  late final _actions = HomeActions(
    store: _store,
    onOpen: _open,
    onPlay: _play,
    onDetails: _details,
    onIgnore: _ignore,
    onSystem: _openSystem,
    onPlaylist: (pl) => _push(PlaylistView(
      playlistId: pl.id,
      playlistName: pl.name,
      playlistStore: _store,
    )),
    choosePicture: _choosePicture,
  );

  Future<void> _openSystem(HomeSystem s) async {
    final extensions = await ScanSettings.enabledExtensions();
    if (!mounted) return;
    _push(FolderView(
      folderPaths: s.paths,
      title: s.name,
      consoleId: s.paths.length > 1 ? s.consoleId : null,
      enabledExtensions: extensions,
    ));
  }

  // Playlists and progress may have changed in there.
  void _push(Widget view) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => view))
          .then((_) => _load());

  Future<void> _ignore(RomResult rom) async {
    final key = memberKeyFor(gameId: rom.gameId, version: rom.version, filePath: rom.filePath);
    await IgnoredCandidates.instance.ignore(key);
    if (mounted) {
      final title = gameDisplayName(rom.gameTitle, rom.fileName);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(HomeStrings.wontSuggest(title)),
        persist: false,
        action: SnackBarAction(
          label: HomeStrings.undo,
          onPressed: () async {
            await IgnoredCandidates.instance.unignore(key);
            _load();
          },
        ),
      ));
    }
    await _load();
  }

  void _open(RomResult rom) {
    openRomOnTap(context, rom,
        store: _store, onDeleted: _load, onPlaylistChanged: _load);
  }

  void _play(RomResult rom) => RomActions(
        rom: rom,
        store: _store,
        onDeleted: _load,
        onPlaylistChanged: _load,
      ).handle(context, 'play');

  void _details(RomResult rom) => openRomDetails(context, rom,
      store: _store, onDeleted: _load, onPlaylistChanged: _load);

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final content = _content;
    if (content == null || !content.hasGames) {
      return _EmptyDashboard(onOpenLibrary: widget.onOpenLibrary);
    }
    return CouchHome(
      dashboard: content.dashboard,
      jumpBackIn: content.jumpBackIn,
      store: _store,
      onOpen: _open,
      onPlay: _play,
      onDetails: _details,
      onIgnore: _ignore,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_layouts, appModeListenable]),
        builder: (context, _) {
          final content = _content;
          // Kiosk mode only shows Home.
          final edit = !gamingMode && content != null && content.hasGames
              ? _edit
              : null;
          final editing = _editing && content != null && edit != null;
          final layout =
              content == null || !content.hasGames ? null : _layoutFor(content);
          return PopScope(
            canPop: !editing,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && editing) _doneEditing();
            },
            child: editing
                ? HomeEditor(
                    layout: layout ?? HomeLayout.standard,
                    content: content,
                    actions: _actions,
                    onChanged: _layouts.save,
                    onStartOver: _startOver,
                    onExport: _export,
                    onImport: _import,
                    onDone: _doneEditing,
                  )
                : layout != null
                    ? HomePage(
                        layout: layout,
                        content: content!,
                        actions: _actions,
                        onEdit: edit,
                      )
                    : _standard(context, edit),
          );
        },
      );

  Widget _standard(BuildContext context, VoidCallback? edit) {
    if (!context.hasSideMenuLayout) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PhoneHeader(
            title: HomeStrings.title,
            actions: [if (edit != null) EditHomeIcon(onPressed: edit)],
          ),
          Expanded(child: _body()),
        ],
      );
    }
    final stats = _content?.dashboard.stats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: HomeStrings.title,
          actions: [if (edit != null) EditHomeButton(onPressed: edit)],
          subtitle: stats == null || stats.totalGames == 0
              ? null
              : HomeStrings.summary(
                  games: groupedCount(stats.totalGames),
                  systems: stats.systems,
                  size: shownSize(stats.totalSizeBytes),
                  achievements: groupedCount(stats.achievementsEarned),
                ),
        ),
        Expanded(child: _body()),
      ],
    );
  }
}

class _EmptyDashboard extends StatelessWidget {
  final VoidCallback? onOpenLibrary;
  const _EmptyDashboard({this.onOpenLibrary});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome, size: 56, color: ui.muted),
            const SizedBox(height: 16),
            Text(
              HomeStrings.emptyTitle,
              textAlign: TextAlign.center,
              style: ui.display.copyWith(fontSize: 20),
            ),
            const SizedBox(height: 8),
            Text(
              HomeStrings.emptyBody,
              textAlign: TextAlign.center,
              style: TextStyle(color: ui.muted),
            ),
            if (onOpenLibrary != null) ...[
              const SizedBox(height: 20),
              UiFocusZoom(
                child: FilledButton.icon(
                  onPressed: onOpenLibrary,
                  icon: const Icon(Icons.grid_view, size: 18),
                  label: const Text(HomeStrings.goToLibrary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
