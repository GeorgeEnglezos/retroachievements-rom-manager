import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../strings.dart';
import '../models/folder_stats.dart' show formatBytes, groupedCount;
import '../models/rom_result.dart';
import '../models/rom_version.dart';
import '../models/scraped_game.dart';
import '../services/achievement_stats.dart';
import '../services/credentials.dart';
import '../services/disc_grouping.dart';
import '../services/file_actions.dart';
import '../services/n3ds_files.dart';
import '../services/n3ds_installs.dart';
import '../services/switch_grouping.dart' show isSwitchFile;
import '../services/title_parts.dart';
import '../services/app_mode.dart';
import '../services/game_lookup.dart';
import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/console_image.dart';
import '../services/mastery_effort.dart';
import '../services/member_key.dart';
import '../services/play_view.dart';
import '../services/playlist_store.dart';
import '../services/ra_image_cache.dart';
import '../services/ra_service.dart';
import '../services/rom_tap.dart';
import '../services/rom_name.dart';
import '../services/scraper/scraped_store.dart';
import '../theme/ui_tokens.dart';
import 'achievement_panel.dart';
import 'change_cover_dialog.dart';
import 'confirm_recycle_dialog.dart';
import 'game_icon_slot.dart';
import 'image_viewer.dart';
import 'phone_header.dart';
import 'switch_files_section.dart';
import 'title_tiles.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_progress_bar.dart';
import 'ra_image.dart';
import 'rom_actions.dart';
import 'rom_progress.dart';
import 'sync_progress.dart';

export 'achievement_panel.dart' show achievementTypeLabel;

/// The award line for [award] ("Beaten in hardcore"), or null below beaten.
String? raAwardLabel(RaAward? award) => switch (award) {
  RaAward.mastered => GameStrings.masteredAward,
  RaAward.completed => GameStrings.completedAward,
  RaAward.beatenHardcore => GameStrings.beatenHardcore,
  RaAward.beatenSoftcore => GameStrings.beatenSoftcore,
  _ => null,
};

/// Whether a left click on [rom] has anything to open: an RA match, a local-only
/// row, or imported (Skraper) extras, which live outside [RomResult.status].
/// Also a 3DS file that won't start as it is: it can't be matched either, and
/// its page says why.
bool canOpenDetail(RomResult rom) =>
    rom.status == RomStatus.supported ||
    rom.isLocalOnly ||
    ScrapedStore.instance.get(rom.filePath) != null ||
    switch (n3dsFile(rom.filePath)) {
      null => false,
      final file =>
        file.content != N3dsContent.readable || isN3dsPackage(rom.filePath),
    };

/// A plain click on [rom]: launch it, or open its details, per the saved tap
/// setting (see rom_tap.dart). Both ROM tiles and the screens that open the
/// dialog straight from a click funnel through here, so the setting reaches
/// every click on a game.
Future<void> openRomOnTap(
  BuildContext context,
  RomResult rom, {
  required PlaylistStore store,
  VoidCallback? onDeleted,
  VoidCallback? onPlaylistChanged,
  VoidCallback? onFetch,
}) async {
  if (romTapListenable.value == RomTapAction.play) {
    await RomActions(
      rom: rom,
      store: store,
      onDeleted: onDeleted,
      onPlaylistChanged: onPlaylistChanged,
      onFetch: onFetch,
    ).handle(context, 'play');
    return;
  }
  await openRomDetails(
    context,
    rom,
    store: store,
    onDeleted: onDeleted,
    onPlaylistChanged: onPlaylistChanged,
    onFetch: onFetch,
  );
}

/// Opens [rom]'s detail dialog whatever the tap setting says (Home's Details
/// button). No-op for a ROM with nothing to show.
Future<void> openRomDetails(
  BuildContext context,
  RomResult rom, {
  required PlaylistStore store,
  VoidCallback? onDeleted,
  VoidCallback? onPlaylistChanged,
  VoidCallback? onFetch,
}) async {
  if (!canOpenDetail(rom)) return;
  await showDialog<void>(
    context: context,
    builder: (_) => GameDetailDialog(
      rom: rom,
      store: store,
      onDeleted: onDeleted,
      onPlaylistChanged: onPlaylistChanged,
      onFetch: onFetch,
      scraped: ScrapedStore.instance.get(rom.filePath),
    ),
  );
}

/// Game details (board Y-03). A matched game on anything wider than a phone
/// gets two columns: the game on the left (art, title, Play, facts, file and
/// actions), your progress and the achievements on the right. Phones and
/// unmatched games keep one column.
class GameDetailDialog extends StatefulWidget {
  final RomResult rom;
  final PlaylistStore? store;
  final VoidCallback? onDeleted;
  final VoidCallback? onPlaylistChanged;
  final VoidCallback? onFetch;
  // Multi-disc set (all discs of the game, sorted). When more than one, the
  // Play button has a disc menu; [rom] is the initially selected disc.
  final List<RomResult>? discs;
  // Per-disc fetch (multi-disc only); receives the selected disc.
  final void Function(RomResult rom)? onFetchDisc;

  /// Imported (Skraper) extras for this ROM, or null. Fills RA gaps and adds a
  /// local-image strip. Looked up by the caller from ScrapedStore.
  final ScrapedGame? scraped;

  const GameDetailDialog({
    super.key,
    required this.rom,
    this.store,
    this.onDeleted,
    this.onPlaylistChanged,
    this.onFetch,
    this.discs,
    this.onFetchDisc,
    this.scraped,
  });

  @override
  State<GameDetailDialog> createState() => _GameDetailDialogState();
}

class _GameDetailDialogState extends State<GameDetailDialog> {
  // Mutable copy so a per-disc delete can drop a disc without closing.
  late final List<RomResult> _discs = [
    ...(widget.discs ?? [widget.rom]),
  ];
  // Open on the passed [rom] (the representative disc the tapped row shows) so
  // the dialog matches that row's box art instead of flashing an unmatched disc.
  // A Switch or 3DS game's page is always about the game's own file.
  late int _selected =
      _isTitle ? 0 : _discs.indexOf(widget.rom).clamp(0, _discs.length - 1);
  RomResult get rom => _discs[_selected];
  bool get _multiDisc => _discs.length > 1;

  // A Switch or 3DS title's files are parts of one game, not interchangeable discs.
  // Derived from the files themselves so callers pass nothing extra.
  bool get _hasTiles => isTitlePart(_discs.first.filePath);
  bool get _isTitle => _multiDisc && isTitlePart(_discs.first.filePath);

  /// Looked up again once the cover was changed here; the caller's is from
  /// before that.
  bool _coverChanged = false;
  ScrapedGame? get _scraped => _coverChanged
      ? ScrapedStore.instance.get(widget.rom.filePath)
      : widget.scraped;

  List<Achievement>? _achievements;
  bool _achievementsLoading = false;
  String? _achievementsError;
  bool _isFavorite = false;
  bool _checkingVersion = false;
  // What "Check again" found, when nothing changed.
  String? _versionResult;

  // What the 3DS emulator holds of the selected file; null when unknown.
  N3dsInstall? _install;
  // The files can change outside the app: decrypted by a tool, or installed in
  // the emulator. Coming back to the window looks again.
  late final AppLifecycleListener _lifecycle =
      AppLifecycleListener(onResume: _readN3ds);

  Future<void> _readN3ds() async {
    final path = rom.filePath;
    if (!isN3dsFile(path)) return;
    await Library.instance.readHeaders([for (final d in _discs) d.filePath]);
    final file = n3dsFile(path);
    final install = file != null && isN3dsPackage(path)
        ? await n3dsInstallState(file)
        : null;
    if (mounted && rom.filePath == path) setState(() => _install = install);
  }

  String get _memberKey => memberKeyFor(
    gameId: rom.gameId,
    version: rom.version,
    filePath: rom.filePath,
  );

  @override
  void initState() {
    super.initState();
    _isFavorite = widget.store?.isFavorite(_memberKey) ?? false;
    _lifecycle;
    _loadAchievements();
    _readN3ds();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  // Switching disc resets the per-disc state (each disc has its own match /
  // progress) and reloads achievements for the newly selected file.
  void _selectDisc(int i) {
    if (i == _selected) return;
    setState(() {
      _selected = i;
      _achievements = null;
      _achievementsError = null;
      _achievementsLoading = false;
      _versionResult = null;
      _install = null;
      _isFavorite = widget.store?.isFavorite(_memberKey) ?? false;
    });
    _loadAchievements();
    _readN3ds();
  }

  Future<void> _toggleFavorite() async {
    final store = widget.store;
    if (store == null) return;
    await store.toggleMember(favoritesId, _memberKey);
    if (!mounted) return;
    widget.onPlaylistChanged?.call();
    // A phone's page stays open and shows the new state.
    if (_isPhone(context)) {
      setState(() => _isFavorite = store.isFavorite(_memberKey));
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _loadAchievements() async {
    if (rom.gameId == null || rom.status != RomStatus.supported) return;

    // Guard against a stale response for a disc the user already switched away
    // from overwriting the current disc's achievements.
    final gameId = rom.gameId!;
    bool current() => mounted && rom.gameId == gameId;
    _achievementsLoading = true;

    try {
      final creds = await savedCredentials();
      if (creds == null) {
        if (current()) {
          setState(() {
            _achievementsLoading = false;
            _achievementsError = GameStrings.noCredentials;
          });
        }
        return;
      }

      final (username, apiKey) = creds;
      final service = RaService(username: username, apiKey: apiKey);
      final (info, progress) = await service.getGameInfoAndUserProgress(gameId);

      if (current()) {
        setState(() {
          // Scans skip this call (one request per matched ROM), so opening the
          // game is what fills in box art, screenshots, genre, developer and
          // publisher. Applied here and persisted below so it is fetched once,
          // not on every open.
          applyGameInfo(rom, info);
          applyProgress(rom, progress);
          _achievements = progress.achievements;
          _achievementsLoading = false;
        });
        await saveGameDetail(
          rom.filePath,
          info: info,
          progress: progress,
          library: Library.instance,
        );
      }
    } catch (_) {
      if (current()) {
        setState(() {
          _achievementsError = GameStrings.achievementsLoadFailed;
          _achievementsLoading = false;
        });
      }
    }
  }

  Future<void> _checkVersion() async {
    final checked = rom;
    setState(() {
      _checkingVersion = true;
      _versionResult = null;
    });
    final ok = await recheckRomVersion(checked, library: Library.instance);
    if (!mounted) return;
    setState(() {
      _checkingVersion = false;
      if (checked.wrongVersion && identical(checked, rom)) {
        _versionResult = ok
            ? RomVersionStrings.stillUnsupported
            : RomVersionStrings.checkFailed;
      }
    });
    if (!checked.wrongVersion) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(RomVersionStrings.nowSupported)),
      );
    }
  }

  Future<void> _openVersions() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await FileActions.openUrl(FileActions.raHashesUrl(rom.gameId!))) {
      messenger.showSnackBar(
        const SnackBar(content: Text(GameActionStrings.browserFailed)),
      );
    }
  }

  Future<void> _handle(String choice) async {
    switch (choice) {
      case 'cover':
        final changed = await showChangeCover(
          context,
          title: _isTitle
              ? _title
              : rom.gameTitle ?? lookupTitle(rom.fileName),
          consoleId: rom.consoleId ?? rom.hashConsoleId,
          romPaths: [for (final d in _discs) d.filePath],
        );
        if (changed && mounted) setState(() => _coverChanged = true);
      case 'fetch':
        // Per-disc fetch closes the modal (like single-ROM fetch);
        // reopen to fetch the next disc.
        if (widget.onFetchDisc != null) {
          widget.onFetchDisc!(rom);
        } else {
          widget.onFetch?.call();
        }
        if (!mounted) return;
        final navigator = Navigator.of(context);
        final syncHere = _syncsItself;
        navigator.pop();
        // The page is gone, so the sync reports from the screen under it.
        if (syncHere) {
          await syncRomProgress(
            navigator.context,
            rom,
            library: Library.instance,
          );
        }
      case 'delete':
        // Multi-disc aware, so it can't go through RomActions.
        await _confirmDelete(rom);
      default:
        // Reveal, copy, google, ra, shortcut and playlist behave exactly as
        // they do on a tile, down to the snackbar wording, so the tile owns
        // them.
        await RomActions(
          rom: rom,
          store: widget.store ?? PlaylistStore(),
          onPlaylistChanged: widget.onPlaylistChanged,
        ).handle(context, choice);
    }
  }

  Future<void> _confirmDelete(RomResult file) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await confirmRecycleDialog(
      context,
      deleteConfirmMessage(name: file.fileName),
    );
    if (!ok || !mounted) return;
    final deleted = await Library.instance.deleteRom(file.filePath);
    if (!mounted) return;
    if (!deleted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isOffline(file.filePath)
                ? LibraryFolderStrings.needsFile(
                    libraryFolderAround(file.filePath))
                : GameActionStrings.deleteFailed,
          ),
        ),
      );
      return;
    }
    widget.onDeleted?.call();
    messenger.showSnackBar(SnackBar(content: Text(deletedConfirmation)));
    // Multi-disc: drop just this disc and stay open on the rest.
    if (_discs.length > 1) {
      setState(() {
        final shown = rom;
        _discs.remove(file);
        _selected = _discs.indexOf(shown).clamp(0, _discs.length - 1);
        if (identical(shown, file)) _achievements = null;
        _isFavorite = widget.store?.isFavorite(_memberKey) ?? false;
      });
      _loadAchievements();
      _readN3ds();
    } else {
      Navigator.pop(context);
    }
  }

  bool get _showFetch =>
      playView.scan &&
      !rom.isLocalOnly &&
      rom.status != RomStatus.checking &&
      (widget.onFetch != null || widget.onFetchDisc != null || _syncsItself);

  // A phone's page always offers the sync, also from screens that have no
  // fetch of their own (Home, Play next, playlists).
  bool get _syncsItself =>
      !context.hasSideMenuLayout &&
      widget.onFetch == null &&
      widget.onFetchDisc == null &&
      rom.gameId != null;

  String get _fetchLabel => rom.status == RomStatus.supported
      ? GameActionStrings.syncProgress
      : GameActionStrings.fetch;

  String get _fetchHelp => rom.status == RomStatus.supported
      ? GameActionStrings.syncProgressHelp
      : GameActionStrings.fetchHelp;

  // Achievements only exist for hash-matched games; without them a side panel
  // would just be an empty card, so those roms keep the single column.
  bool get _hasAchievementPanel =>
      rom.status == RomStatus.supported && rom.gameId != null;

  static bool _isPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).width < kBreakCompact;

  // Below the desktop breakpoint the dialog drops its wide margins and fills
  // the screen, which is the only way two columns fit on a landscape phone.
  static bool _isFullBleed(BuildContext context) => !context.hasSideMenuLayout;

  // Two columns need a landscape phone's width at least; held upright a phone
  // gets a page of its own.
  @override
  Widget build(BuildContext context) => _isPhone(context)
      ? _phonePage(context)
      : _hasAchievementPanel
      ? _splitLayout(context)
      : _singleLayout(context);

  // The whole screen under a back arrow: art, title, Play, then your progress
  // and the achievements, with the facts, the file and the actions last.
  Widget _phonePage(BuildContext context) {
    final ui = context.ui;
    final facts = _metaRows();
    return Dialog.fullscreen(
      backgroundColor: ui.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PhoneHeader(
            title: GameStrings.gameDetails,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    gamingMode ? _phoneArt() : _iconSlot(),
                    const SizedBox(height: 16),
                    ..._titleBlock(),
                    if (rom.status == RomStatus.supported) ...[
                      _rule(16),
                      ..._progressColumn(sidePanel: false),
                    ],
                    if (facts.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      Text(GameStrings.aboutThisGame, style: _heading(ui)),
                      const SizedBox(height: 8),
                      _factsTable(facts),
                    ],
                    _files(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _rule(16),
                          Text(rom.fileName, style: ui.body),
                          const SizedBox(height: 4),
                          Text(
                            _fileLocation,
                            style:
                                ui.body.copyWith(fontSize: 13, color: ui.muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final (choice, icon, label) in _actions(
                      // The progress block carries Sync for a matched game.
                      withFetch: rom.status != RomStatus.supported,
                    ))
                      _ActionRow(
                        icon: icon,
                        label: label,
                        tall: true,
                        onTap: () => _handle(choice),
                      ),
                    if (playView.delete) _deleteAction(tall: true),
                    Container(height: 1, color: ui.hairline),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rule(double gap) => Padding(
    padding: EdgeInsets.symmetric(vertical: gap),
    child: Container(height: 1, color: context.ui.hairline),
  );

  static TextStyle _heading(UiTokens ui) => ui.body.copyWith(
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w600,
  );

  // The box art at its own shape beside the first two shots; any further
  // imported pictures slide along underneath.
  Widget _phoneArt() {
    const height = 196.0;
    final shots = _thumbTiles(
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
    );
    final hasBox = _boxArtProvider() != null;
    if (!hasBox && shots.isEmpty) return _buildBoxArt(height: height);
    Widget framed(Widget child) =>
        ClipRRect(borderRadius: BorderRadius.circular(3), child: child);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, c) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (hasBox)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: shots.isEmpty ? c.maxWidth : c.maxWidth * 0.5,
                    ),
                    child: framed(_buildBoxArt(height: height)),
                  ),
                if (hasBox && shots.isNotEmpty) const SizedBox(width: 8),
                if (shots.isNotEmpty)
                  Expanded(
                    child: Column(
                      children: [
                        for (final (i, shot) in shots.take(2).indexed) ...[
                          if (i > 0) const SizedBox(height: 8),
                          Expanded(child: framed(shot)),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (shots.length > 2)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SizedBox(
              height: 72,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: shots.length - 2,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) =>
                    SizedBox(width: 96, child: framed(shots[i + 2])),
              ),
            ),
          ),
      ],
    );
  }

  Widget _singleLayout(BuildContext context) {
    final ui = context.ui;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      backgroundColor: ui.surface,
      shape: RoundedRectangleBorder(
        borderRadius: ui.roundLg,
        side: BorderSide(color: ui.border, width: ui.borderWidth),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Stack(
          children: [
            SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (gamingMode) ...[
                    _buildBoxArt(),
                    _buildThumbnails(),
                  ] else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                      child: _iconSlot(),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ..._gameColumn(withFetch: true),
                        if (playView.delete) _deleteAction(),
                        if (rom.status == RomStatus.supported) ...[
                          const SizedBox(height: 16),
                          ..._progressColumn(sidePanel: false),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Over the art, top right, as on the two column frame.
            const Positioned(top: 8, right: 8, child: _CloseButton(onArt: true)),
          ],
        ),
      ),
    );
  }

  // Under the board's 900px dialog the art and the gaps tighten, so every
  // action stays on screen instead of sliding under the pinned delete.
  bool get _short => MediaQuery.sizeOf(context).height < 948;
  double _gap(double board) =>
      _short && !_isPhone(context) ? board * 0.6 : board;

  // A matched game: the game column at the left, your progress and the
  // achievements at the right, each scrolling on its own. A desktop window
  // centres the frame; anything narrower gives it the whole screen.
  Widget _splitLayout(BuildContext context) {
    final ui = context.ui;
    final full = _isFullBleed(context);
    final pad = full ? 12.0 : 28.0;
    // A phone on its side is too short to give Delete a row of its own: it
    // covered Play.
    final pinDelete = !context.isLandscapePhone;
    final left = Container(
      key: const Key('gameDetailPanel'),
      decoration: BoxDecoration(
        color: ui.background,
        border: Border(right: BorderSide(color: ui.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(pad, _gap(pad), pad, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (gamingMode)
                    _artRow()
                  else
                    Padding(
                      padding: EdgeInsets.only(bottom: _gap(22)),
                      child: _iconSlot(compact: _short),
                    ),
                  ..._gameColumn(withFetch: false),
                  if (playView.delete && !pinDelete) _deleteAction(),
                ],
              ),
            ),
          ),
          // Pinned under the scrolling column, as on the board.
          if (playView.delete && pinDelete)
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, full ? 8 : 18),
              child: _deleteAction(),
            ),
        ],
      ),
    );
    final right = Column(
      key: const Key('gameAchievementsPanel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            full ? 12 : 32,
            full ? 12 : 26,
            full ? 12 : 32,
            0,
          ),
          child: rom.wrongVersion
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _versionNotice()),
                    const SizedBox(width: 12),
                    const _CloseButton(),
                  ],
                )
              : _progressHeader(),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              full ? 12 : 32,
              18,
              full ? 12 : 32,
              full ? 12 : 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _progressColumn(sidePanel: true),
            ),
          ),
        ),
      ],
    );
    return Dialog(
      backgroundColor: ui.surface,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: ui.roundLg,
        side: BorderSide(color: ui.hairline, width: ui.borderWidth),
      ),
      insetPadding: EdgeInsets.all(full ? 8 : 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: full ? double.infinity : 1146,
          maxHeight: full ? double.infinity : 900,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (full)
              Expanded(child: left)
            else
              SizedBox(width: 400, child: left),
            Expanded(child: right),
          ],
        ),
      ),
    );
  }

  String get _title => _isTitle
      ? titleName([for (final d in _discs) d.filePath])
      : listingTitle(
          rom.gameTitle,
          _multiDisc ? stripDiscToken(rom.fileName) : rom.fileName,
        );

  // Title, tiles, Play and Favorite, the facts, the file and
  // the actions: the left column, or the top of the single one.
  List<Widget> _gameColumn({required bool withFetch}) => [
    ..._titleBlock(),
    if (_metaRows().isNotEmpty)
      _buildMetaRows(),
    _files(_fileBlock()),
    SizedBox(height: _gap(12)),
    _actionGrid(withFetch: withFetch),
  ];

  // Title, tiles, Play and Favorite.
  List<Widget> _titleBlock() {
    final ui = context.ui;
    return [
      Text(
        _title,
        style: ui.body.copyWith(
          fontSize: 24,
          height: 30 / 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      if (_hasTiles)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TitleTiles(files: _discs, onOpen: _openPart),
        ),
      if (isOffline(rom.filePath))
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _Notice(
            key: const Key('offlineNotice'),
            title: LibraryFolderStrings.offlineTitle,
            body: LibraryFolderStrings.offlineBody(
                libraryFolderAround(rom.filePath)),
          ),
        ),
      if (_n3dsNotice(rom, _install) case final notice?)
        Padding(padding: const EdgeInsets.only(top: 12), child: notice),
      SizedBox(height: _gap(18)),
      _playRow(),
      if (_hasTiles &&
          titlePart(rom.filePath) == TitlePart.base &&
          !isN3dsPackage(rom.filePath)) ...[
        const SizedBox(height: 6),
        Text(
          StorageStrings.playStartsGame,
          style: context.ui.body.copyWith(
              fontSize: 13, height: 18 / 13, color: context.ui.muted),
        ),
      ],
    ];
  }

  final _playKey = GlobalKey();

  int _discNo(int i) => discNumber(_discs[i].fileName) ?? i + 1;

  // The discs, under the Play button and as wide.
  Future<void> _chooseDisc() async {
    final ui = context.ui;
    final box = _playKey.currentContext!.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height + 4),
        ancestor: overlay);
    final picked = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(
          at & Size(box.size.width, 0), Offset.zero & overlay.size),
      constraints: BoxConstraints.tightFor(width: box.size.width),
      initialValue: _selected,
      items: [
        for (var i = 0; i < _discs.length; i++)
          PopupMenuItem(
            value: i,
            height: 44,
            child: Row(
              children: [
                Icon(Icons.album_outlined, size: 18, color: ui.text),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(GameActionStrings.disc(_discNo(i)),
                      style: ui.body),
                ),
                if (i == _selected) Icon(Icons.check, size: 16, color: ui.text),
              ],
            ),
          ),
      ],
    );
    if (picked != null && mounted) _selectDisc(picked);
  }

  // Play (primary, beside Favorite). Narrower than two labels need (half a
  // phone), they stack.
  Widget _playRow() {
    final ui = context.ui;
    final choose = _multiDisc && !_isTitle;
    final button = UiButton(
      icon: Icons.play_arrow,
      label: choose
          ? GameActionStrings.playDisc(_discNo(_selected))
          : GameActionStrings.playLabel,
      corners: choose
          ? ui.roundMd.copyWith(
              topRight: Radius.zero, bottomRight: Radius.zero)
          : null,
      // Same launch path as the tile context menu (emulator lookup,
      // set-emulator prompt, error snack) so both surfaces behave identically.
      onPressed: () => RomActions(
        rom: rom,
        store: widget.store ?? PlaylistStore(),
      ).handle(context, 'play'),
    );
    final play = !choose
        ? button
        : Row(
            key: _playKey,
            children: [
              Expanded(child: button),
              const SizedBox(width: 1),
              UiButton(
                leading: Icon(Icons.expand_more, size: 18, color: ui.onPrimary),
                padding: 10,
                tooltip: GameActionStrings.chooseDisc,
                corners: ui.roundMd
                    .copyWith(topLeft: Radius.zero, bottomLeft: Radius.zero),
                onPressed: _chooseDisc,
              ),
            ],
          );
    if (widget.store == null) return play;
    final favorite = UiButton(
      variant: UiButtonVariant.secondary,
      leading: Icon(
        _isFavorite ? Icons.favorite : Icons.favorite_border,
        size: 16,
        color: _isFavorite ? ui.favoriteFill : ui.text,
      ),
      label: _isFavorite ? GameStrings.favorited : GameStrings.favorite,
      onPressed: _toggleFavorite,
    );
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < 240) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [play, const SizedBox(height: 8), favorite],
          );
        }
        return Row(
          children: [
            Expanded(child: play),
            const SizedBox(width: 8),
            favorite,
          ],
        );
      },
    );
  }

  // What is known about the game, label and value.
  List<(String, String)> _metaRows() {
    final s = _scraped;
    final released = raOrScraped(rom.released, s?.releaseDate);
    final rows = <(String, String?)>[
      (GameStrings.developer, raOrScraped(rom.developer, s?.developer)),
      (GameStrings.publisher, raOrScraped(rom.publisher, s?.publisher)),
      (GameStrings.genre, raOrScraped(rom.genre, s?.genre)),
      (
        GameStrings.released,
        switch (parseReleaseDate(released)) {
          final d? => GameStrings.shortDate(d),
          null => released,
        },
      ),
      (GameStrings.players, s?.players),
      (GameStrings.rating, s?.rating),
      (
        GameStrings.setCreated,
        rom.setCreated != null ? GameStrings.shortDate(rom.setCreated!) : null,
      ),
      (
        GameStrings.setUpdated,
        rom.setUpdated != null ? GameStrings.shortDate(rom.setUpdated!) : null,
      ),
    ];
    return [
      for (final (label, value) in rows)
        if (value != null && value.isNotEmpty) (label, value),
    ];
  }

  Widget _buildMetaRows() {
    final ui = context.ui;
    return Container(
      margin: EdgeInsets.only(top: _gap(20)),
      padding: EdgeInsets.only(top: _gap(16)),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: _factsTable(_metaRows()),
    );
  }

  Widget _factsTable(List<(String, String)> rows) {
    final ui = context.ui;
    final labelStyle = ui.body.copyWith(color: ui.muted);
    // A 104px label gutter leaves nothing for the value in a column that is
    // half a phone wide, so below that the label moves above its value.
    return LayoutBuilder(
      builder: (context, c) {
        final stacked = c.maxWidth < 240;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3.5),
                child: stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: labelStyle),
                          Text(value, style: ui.body),
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 104,
                            child: Text(label, style: labelStyle),
                          ),
                          Expanded(child: Text(value, style: ui.body)),
                        ],
                      ),
              ),
          ],
        );
      },
    );
  }

  // The file name, then its size and folder.
  String get _fileLocation => _locationOf(rom);
  String _locationOf(RomResult file) {
    final dir = p.dirname(file.filePath);
    final size = file.fileSizeLabel;
    return size == null || !playView.folderDetails ? dir : GameStrings.fileLocation(size, dir);
  }

  // [single] names the one file. Several discs fold away under one line, and
  // the tiles at the top lead to the files of a Switch or 3DS game.
  Widget _files(Widget single) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          !_multiDisc
              ? single
              : _isTitle
                  ? const SizedBox.shrink()
                  : _discFiles(),
          if (!gamingMode && isSwitchFile(rom.fileName))
            SwitchFilesSection(
              paths: [for (final d in _discs) d.filePath],
              gap: _gap(14),
              onChanged: _filesChanged,
            ),
        ],
      );

  bool _filesOpen = false;

  Widget _discFiles() {
    final ui = context.ui;
    final muted = ui.body
        .copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);
    final strong = ui.body.copyWith(fontWeight: FontWeight.w600);
    final sizes = [for (final d in _discs) ?d.fileSize];
    void toggle() => setState(() => _filesOpen = !_filesOpen);
    return Container(
      margin: EdgeInsets.only(top: _gap(16)),
      padding: EdgeInsets.only(top: _gap(8)),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _filesOpen,
            child: UiFocusable(
              onPressed: toggle,
              borderRadius: ui.roundMd,
              flourish: FocusFlourish.none,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: toggle,
                child: SizedBox(
                  height: context.controlHeight,
                  child: Row(
                    children: [
                      Text(StorageStrings.files, style: strong),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          [
                            StorageStrings.fileCount(_discs.length),
                            if (playView.folderDetails &&
                                sizes.length == _discs.length)
                              formatBytes(sizes.fold(0, (a, b) => a + b)),
                          ].join(', '),
                          style: muted,
                        ),
                      ),
                      Icon(_filesOpen ? Icons.expand_less : Icons.expand_more,
                          size: 18, color: ui.text),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_filesOpen)
            for (final (i, d) in _discs.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: _fileLines(
                  i == _selected
                      ? GameActionStrings.discStarts(_discNo(i))
                      : GameActionStrings.disc(_discNo(i)),
                  d,
                ),
              ),
        ],
      ),
    );
  }

  // What a file is, its name, and its size and folder.
  Widget _fileLines(String label, RomResult file) {
    final ui = context.ui;
    final small = ui.body.copyWith(fontSize: 13, height: 18 / 13);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: ui.body.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(file.fileName, style: small),
        Text(_locationOf(file), style: small.copyWith(color: ui.muted)),
      ],
    );
  }

  // The files behind a tile, each with what can be done with it.
  Future<void> _openPart(TitlePart part, List<RomResult> files) async {
    final labels = titlePartLabels([for (final f in files) f.filePath]);
    final installs = Future.wait([
      for (final f in files)
        switch (n3dsFile(f.filePath)) {
          final file? when isN3dsPackage(f.filePath) => n3dsInstallState(file),
          _ => Future<N3dsInstall?>.value(),
        },
    ]);
    // Closed first: what it does can close or change the page.
    final picked = await showDialog<(String, RomResult)>(
      context: context,
      builder: (dialog) => UiDialog(
        title: switch (part) {
          TitlePart.base => StorageStrings.filesGame,
          TitlePart.update => StorageStrings.filesUpdate,
          TitlePart.dlc => StorageStrings.filesDlc,
        },
        width: 520,
        child: FutureBuilder(
          future: installs,
          builder: (_, found) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, f) in files.indexed)
                _partFile(
                  dialog,
                  part == TitlePart.base && files.length == 1
                      ? StorageStrings.filesGame
                      : labels[i],
                  f,
                  found.data?[i],
                  first: i == 0,
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final (choice, file) = picked;
    choice == 'delete'
        ? await _confirmDelete(file)
        : await RomActions(
            rom: file,
            store: widget.store ?? PlaylistStore(),
          ).handle(context, choice);
  }

  Widget _partFile(BuildContext dialog, String label, RomResult file,
      N3dsInstall? install, {required bool first}) {
    final ui = context.ui;
    Widget action(String choice, IconData icon, String text,
            {bool danger = false}) =>
        _ActionRow(
          icon: icon,
          label: text,
          danger: danger,
          onTap: () => Navigator.pop(dialog, (choice, file)),
        );
    return Container(
      padding: EdgeInsets.only(top: first ? 0 : 12, bottom: 12),
      decoration: first
          ? null
          : BoxDecoration(border: Border(top: BorderSide(color: ui.hairline))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fileLines(label, file),
          if (_installLine(file, install) case final line?)
            Text(line, style: ui.body.copyWith(fontSize: 13)),
          // The game's own stands on the page already.
          if (!identical(file, rom))
            if (_n3dsNotice(file, install) case final notice?)
              Padding(padding: const EdgeInsets.only(top: 8), child: notice),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              if (!gamingMode) ...[
                if (!Platform.isAndroid)
                  IntrinsicWidth(
                    child: action('reveal', Icons.folder_open_outlined,
                        GameActionStrings.reveal),
                  ),
                IntrinsicWidth(
                  child: action(
                      'copy', Icons.copy, GameActionStrings.copyPath),
                ),
              ],
              if (playView.delete)
                IntrinsicWidth(
                  child: action(
                      'delete', Icons.delete_outline, deleteActionLabel,
                      danger: true),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _filesChanged(List<String> paths) {
    final left = _discs.where((d) => paths.contains(d.filePath)).toList();
    // The game got another name: this page is of a file that is gone.
    if (left.isEmpty) {
      // The list of waiting jobs can be open on top of it.
      final page = ModalRoute.of(context)!;
      return page.isCurrent
          ? Navigator.pop(context)
          : Navigator.removeRoute(context, page);
    }
    for (final d in left) {
      d.fileSize = File(d.filePath).lengthSync();
    }
    setState(() {
      _discs
        ..clear()
        ..addAll(left);
      _selected = 0;
    });
  }

  Widget _fileBlock() {
    final ui = context.ui;
    return Container(
      margin: EdgeInsets.only(top: _gap(16)),
      padding: EdgeInsets.only(top: _gap(14)),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            rom.fileName,
            style: ui.body.copyWith(fontSize: 13, height: 18 / 13),
          ),
          const SizedBox(height: 3),
          Text(
            _fileLocation,
            style: ui.body.copyWith(
              fontSize: 13,
              height: 18 / 13,
              color: ui.muted,
            ),
          ),
        ],
      ),
    );
  }

  // [withFetch] adds Fetch/Sync, which the two
  // column layout keeps in the progress header and on the art instead.
  List<(String, IconData, String)> _actions({
    required bool withFetch,
  }) {
    final canOpenRa = rom.status == RomStatus.supported && rom.gameId != null;
    return [
      if (!gamingMode)
        ('cover', Icons.image_outlined, CoverStrings.title),
      ('google', Icons.search, GameActionStrings.searchGoogle),
      if (canOpenRa) ('ra', Icons.open_in_new, GameActionStrings.openRaPage),
      if (!gamingMode) ...[
        if (!Platform.isAndroid)
          ('reveal', Icons.folder_open_outlined, GameActionStrings.reveal),
        ('copy', Icons.copy, GameActionStrings.copyPath),
      ],
      if (Platform.isWindows)
        (
          'shortcut',
          Icons.desktop_windows_outlined,
          GameActionStrings.desktopShortcutShort,
        ),
      if (Platform.isAndroid)
        (
          'shortcut',
          Icons.add_to_home_screen,
          GameActionStrings.homeScreenShortcutLabel,
        ),
      if (widget.store != null)
        ('playlist', Icons.playlist_add, GameActionStrings.addToPlaylistShort),
      if (withFetch && _showFetch)
        (
          'fetch',
          rom.status == RomStatus.supported
              ? Icons.sync
              : Icons.cloud_download_outlined,
          _fetchLabel,
        ),
    ];
  }

  // The actions, two to a row.
  Widget _actionGrid({required bool withFetch}) {
    // The two columns are the layout without Fetch here.
    final items = _actions(withFetch: withFetch);
    return LayoutBuilder(
      builder: (context, c) {
        final half = (c.maxWidth - 8) / 2;
        final width = half < 140 ? c.maxWidth : half;
        return Wrap(
          spacing: 8,
          runSpacing: 2,
          children: [
            for (final (choice, icon, label) in items)
              SizedBox(
                width: width,
                child: _ActionRow(
                  icon: icon,
                  label: label,
                  onTap: () => _handle(choice),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _deleteAction({bool tall = false}) => _ActionRow(
    tall: tall,
    icon: Icons.delete_outline,
    label: Platform.isAndroid
        ? GameActionStrings.delete
        : GameActionStrings.moveToRecycleBin,
    danger: true,
    onTap: () => _handle('delete'),
  );

  // The icon and the pictures it can be picked from. Kiosk keeps the large
  // cover: it is for playing, not for changing things.
  Widget _iconSlot({bool compact = false}) => GameIconSlot(
    rom: rom,
    scraped: _scraped,
    romPaths: [for (final d in _discs) d.filePath],
    side: context.isLandscapePhone
        ? 112
        : compact
        ? 136
        : 160,
    compact: compact,
    fallback: _noArt(160),
    onChanged: () => setState(() => _coverChanged = true),
  );

  // Kiosk: the box art in a 212px square with a zoom button on it,
  // and the title and in-game screens and any imported images stacked beside
  // it.
  Widget _artRow() {
    final ui = context.ui;
    final shots = _thumbTiles(width: null, height: null, fit: BoxFit.contain);
    final zoom = _boxArtProvider();
    final side = context.isLandscapePhone
        ? 112.0
        : _short
        ? 160.0
        : 212.0;
    final box = Container(
      width: side,
      height: side,
      decoration: BoxDecoration(color: ui.surfaceAlt, borderRadius: ui.roundSm),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: Center(child: _buildBoxArt(height: side)),
          ),
          if (zoom != null)
            Positioned(
              right: 6,
              bottom: 6,
              child: Tooltip(
                message: GameStrings.zoomBoxArt,
                child: UiButton(
                  icon: Icons.zoom_in,
                  variant: UiButtonVariant.secondary,
                  height: 30,
                  padding: 7,
                  onPressed: () => showImageViewer(context, zoom),
                ),
              ),
            ),
        ],
      ),
    );
    // Every image shares the space beside the box, so the art never grows past
    // the box and pushes the actions out of the dialog. Many rows would make
    // each a thin strip.
    final perRow = switch (shots.length) { <= 2 => 1, <= 6 => 2, _ => 3 };
    return Padding(
      padding: EdgeInsets.only(bottom: _gap(22)),
      child: SizedBox(
        height: side,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            box,
            if (shots.isNotEmpty) ...[
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    for (var i = 0; i < shots.length; i += perRow)
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: [
                            for (final shot in shots.skip(i).take(perRow))
                              Expanded(
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: ui.surface,
                                    borderRadius: ui.roundSm,
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: shot,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // What the zoom button enlarges: the user's pick, RA box art, else imported
  // box art.
  ImageProvider? _boxArtProvider() {
    if (_scraped?.chosenCover == null &&
        !rom.isLocalOnly &&
        rom.boxArt != null) {
      return CachedNetworkImageProvider(
        raImageUrl(rom.boxArt!),
        cacheManager: raCacheManager,
      );
    }
    final path = _scraped?.cover;
    return path == null ? null : FileImage(File(path));
  }

  Widget _buildBoxArt({double height = 160}) {
    final ui = context.ui;
    if (_scraped?.chosenCover case final chosen?) {
      return _localImage(chosen, height: height);
    }
    if (rom.isLocalOnly || rom.boxArt == null) {
      return _scrapedBoxArt(height) ?? _noArt(height);
    }
    return RaImage(
      url: raImageUrl(rom.boxArt!),
      height: height,
      fit: BoxFit.contain,
      zoomable: true,
      error: Container(
        height: height,
        color: ui.trough,
        child: Icon(Icons.broken_image, size: 64, color: ui.muted),
      ),
    );
  }

  // No picture of the game: its console, or a plain icon for a matched one.
  Widget _noArt(double height) {
    final ui = context.ui;
    final plain = Icon(Icons.videogame_asset, size: 64, color: ui.muted);
    return Container(
      height: height,
      color: ui.trough,
      padding: const EdgeInsets.all(24),
      child: rom.isLocalOnly
          ? Image.asset(
              ConsoleImage.assetOrGeneric(rom.consoleId),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => plain,
            )
          : plain,
    );
  }

  // Imported box art from disk, used only when RA supplies none. Returns null
  // when there's no scraped box art so callers fall back to the console asset /
  // placeholder.
  Widget? _scrapedBoxArt(double height) {
    final path = _scraped?.cover;
    if (path == null) return null;
    return _localImage(path, height: height);
  }

  // One imported image from disk, tap-to-zoom like RA art (RaImage handles only
  // URLs, so local files wire the shared viewer themselves).
  Widget _localImage(
    String path, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
    double errorIconSize = 64,
  }) => UiFocusZoom(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showImageViewer(context, FileImage(File(path))),
      child: Image.file(
        File(path),
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => Container(
          width: width,
          height: height,
          color: context.ui.trough,
          child: Icon(
            Icons.broken_image,
            size: errorIconSize,
            color: context.ui.muted,
          ),
        ),
      ),
    ),
  );

  // RA title/in-game screenshots, then imported Skraper images (every
  // imported type except box art, shown above, and video, not rendered), each
  // tap-to-zoom.
  List<Widget> _thumbTiles({
    required double? width,
    required double? height,
    required BoxFit fit,
  }) {
    final ui = context.ui;
    final s = _scraped;
    final scrapedKeys = [
      for (final k in s?.otherImages ?? const <String>[])
        // RetroAchievements' own title screen is the same picture.
        if (k != 'title' || rom.imageTitle == null) k,
    ];
    return [
      for (final shot in [rom.imageTitle, rom.imageIngame].whereType<String>())
        RaImage(
          url: raImageUrl(shot),
          width: width,
          height: height,
          fit: fit,
          zoomable: true,
          error: Container(
            width: width,
            height: height,
            color: ui.trough,
            child: Icon(Icons.broken_image, size: 32, color: ui.muted),
          ),
        ),
      for (final k in scrapedKeys)
        _localImage(
          s!.images[k]!,
          width: width,
          height: height,
          // Cut-out pictures: filling the tile would cut their ends off.
          fit: const {'marquee', 'box3d', 'media', 'support'}.contains(k)
              ? BoxFit.contain
              : fit,
          errorIconSize: 32,
        ),
    ];
  }

  // The single column's strip of 120x90 thumbnails, wrapping to more rows.
  Widget _buildThumbnails() {
    final tiles = _thumbTiles(width: 120, height: 90, fit: BoxFit.cover);
    if (tiles.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Wrap(spacing: 8, runSpacing: 8, children: tiles),
    );
  }

  // Whether a 3DS update or DLC is in the emulator.
  String? _installLine(RomResult rom, N3dsInstall? install) {
    if (titlePart(rom.filePath) == TitlePart.base) return null;
    return switch (install) {
      N3dsInstall.current => N3dsStrings.gameInstalled,
      N3dsInstall.older => N3dsStrings.fileOlder,
      N3dsInstall.none => N3dsStrings.fileNotInstalled,
      null => null,
    };
  }

  // Why a 3DS file won't start in an emulator, and what to do.
  Widget? _n3dsNotice(RomResult rom, N3dsInstall? install) {
    final file = n3dsFile(rom.filePath);
    if (file == null) return null;
    final (title, body) = switch (file.content) {
      N3dsContent.encrypted => (
        N3dsStrings.encrypted,
        N3dsStrings.encryptedBody,
      ),
      N3dsContent.mislabelled => (
        N3dsStrings.mislabelled,
        isN3dsPackage(rom.filePath)
            ? N3dsStrings.mislabelledPackageBody
            : gamingMode
            ? N3dsStrings.mislabelledKioskBody
            : N3dsStrings.mislabelledBody,
      ),
      N3dsContent.readable
          when isN3dsPackage(rom.filePath) &&
              install == N3dsInstall.current =>
        file.part == TitlePart.base
            ? (N3dsStrings.gameInstalled, N3dsStrings.gameInstalledBody)
            : (null, null),
      N3dsContent.readable when isN3dsPackage(rom.filePath) => (
        N3dsStrings.install,
        file.part == TitlePart.base
            ? N3dsStrings.installGameBody
            : N3dsStrings.installPartBody,
      ),
      _ => (null, null),
    };
    if (title == null || body == null) return null;
    return _Notice(key: const Key('n3dsNotice'), title: title, body: body);
  }

  // Why no achievement can be earned with this file, and what to do about it.
  Widget _versionNotice() {
    final ui = context.ui;
    final result = _versionResult;
    return _Notice(
      key: const Key('versionNotice'),
      title: RomVersionStrings.title,
      body: switch (rom.version) {
        RomVersion.untested => RomVersionStrings.untestedBody,
        RomVersion.needsPatch => RomVersionStrings.needsPatchBody,
        _ => RomVersionStrings.wrongBody,
      },
      children: [
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            UiButton(
              variant: UiButtonVariant.secondary,
              icon: Icons.open_in_new,
              label: RomVersionStrings.seeVersions,
              tooltip: RomVersionStrings.seeVersionsHelp,
              onPressed: _openVersions,
            ),
            if (playView.scan)
              UiButton(
                variant: UiButtonVariant.secondary,
                icon: Icons.refresh,
                label: _checkingVersion
                    ? RomStatusStrings.checking
                    : RomVersionStrings.checkAgain,
                tooltip: RomVersionStrings.checkAgainHelp,
                onPressed: _checkingVersion ? null : _checkVersion,
              ),
          ],
        ),
        if (result != null) ...[
          const SizedBox(height: 8),
          Text(result, style: ui.body.copyWith(color: ui.muted)),
        ],
      ],
    );
  }

  String? get _awardLabel => raAwardLabel(rom.highestAward);

  // "Your progress", the award, last played, Sync progress and the close
  // button, over the right column.
  Widget _progressHeader() {
    final ui = context.ui;
    final award = _awardLabel;
    // Two runs: the title and award at the left, the rest at the right edge;
    // a narrow column wraps the second under the first. The close button stays
    // out of the wrap, so it keeps the corner either way.
    final runs = Wrap(
      alignment: WrapAlignment.spaceBetween,
      runAlignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 14,
      runSpacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              GameStrings.yourProgress,
              style: ui.body.copyWith(
                fontSize: 18,
                height: 24 / 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (award != null) ...[
              const SizedBox(width: 14),
              Icon(Icons.emoji_events, size: 16, color: ui.progress),
              const SizedBox(width: 6),
              Text(
                award,
                style: ui.body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: ui.navSelectedFg,
                ),
              ),
            ],
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rom.lastPlayed != null)
              Text(
                GameStrings.lastPlayed(GameStrings.shortDate(rom.lastPlayed!)),
                style: ui.body.copyWith(color: ui.muted),
              ),
            if (_showFetch && !context.isLandscapePhone) ...[
              const SizedBox(width: 14),
              UiButton(
                variant: UiButtonVariant.secondary,
                icon: Icons.sync,
                label: _fetchLabel,
                tooltip: _fetchHelp,
                onPressed: () => _handle('fetch'),
              ),
            ],
          ],
        ),
      ],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: runs,
          ),
        ),
        // Half a sideways phone has no room for the labelled button.
        if (_showFetch && context.isLandscapePhone)
          Row(
            children: [
              PhoneIconButton(
                icon: Icons.sync,
                tooltip: _fetchLabel,
                onPressed: () => _handle('fetch'),
              ),
              const _CloseButton(),
            ],
          )
        else ...[
          const SizedBox(width: 18),
          const _CloseButton(),
        ],
      ],
    );
  }

  // The big progress bar and count, what is left to master, the three set
  // figures and the achievements.
  List<Widget> _progressColumn({required bool sidePanel}) {
    final ui = context.ui;
    final list = _achievements;
    final effort = list == null ? 0 : masteryEffort(list);
    final strong = ui.body.copyWith(fontWeight: FontWeight.w600);
    final soft = ui.body.copyWith(color: ui.muted);
    final phone = _isPhone(context);
    if (rom.wrongVersion) {
      return [
        if (!sidePanel) ...[_versionNotice(), const SizedBox(height: 18)],
        if ((rom.achievementCount ?? 0) > 0) ...[
          Text(
            RomVersionStrings.withSupported(rom.achievementCount!),
            style: strong,
          ),
          const SizedBox(height: 10),
        ],
        _achievementsSection(sidePanel: sidePanel),
      ];
    }
    return [
      if (!sidePanel)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(GameStrings.yourProgress, style: _heading(ui)),
        ),
      if (RomProgress.hasProgress(rom)) ...[
        _MasteryPulse(
          // Keyed per disc so switching to a finished one replays it.
          key: ValueKey(rom.filePath),
          play: rom.earnedAchievements! >= rom.achievementCount!,
          child: Row(
            children: [
              Expanded(
                child: UiProgressBar.count(
                  earned: rom.earnedAchievements!,
                  total: rom.achievementCount!,
                  height: phone ? 16 : 22,
                ),
              ),
              SizedBox(width: phone ? 12 : 16),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '${rom.earnedAchievements}'),
                    TextSpan(
                      text: '/${rom.achievementCount}',
                      style: TextStyle(
                        color: ui.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                style: ui.body.copyWith(
                  fontSize: phone ? 28 : 34,
                  height: phone ? 34 / 28 : 38 / 34,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 28,
          runSpacing: 4,
          children: [
            if (rom.earnedAchievements! < rom.achievementCount!)
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: GameStrings.achievementsToGo(
                        rom.achievementCount! - rom.earnedAchievements!,
                      ),
                      style: strong,
                    ),
                    const TextSpan(text: GameStrings.forMastery),
                  ],
                ),
                style: soft,
              )
            else if (RomProgress.masteryHint(rom) case final hint?)
              Text(hint, style: strong),
            if (effort > 0)
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: GameStrings.effortPrefix),
                    TextSpan(
                      text: GameStrings.effortPoints(groupedCount(effort)),
                      style: strong,
                    ),
                    const TextSpan(text: GameStrings.effortSuffix),
                  ],
                ),
                style: soft,
              ),
          ],
        ),
        SizedBox(height: phone ? 12 : 22),
      ],
      if (phone && _showFetch) ...[
        UiButton(
          variant: UiButtonVariant.secondary,
          icon: Icons.sync,
          label: _fetchLabel,
          tooltip: _fetchHelp,
          onPressed: () => _handle('fetch'),
        ),
        const SizedBox(height: 16),
      ],
      _statsStrip(),
      SizedBox(height: phone ? 18 : 22),
      _achievementsSection(sidePanel: sidePanel),
    ];
  }

  // Achievements, points earned and players, between two hairlines.
  Widget _statsStrip() {
    final ui = context.ui;
    final phone = _isPhone(context) || context.isLandscapePhone;
    final list = _achievements;
    final points = list == null || list.isEmpty ? null : pointsEarned(list);
    // Only the figures RA has sent; an unknown one is left out, not shown as 0.
    final cells = <(InlineSpan, String)>[
      if (rom.achievementCount case final n?)
        (TextSpan(text: groupedCount(n)), GameStrings.achievements),
      if (points != null)
        (
          TextSpan(
            children: [
              TextSpan(text: groupedCount(points.earned)),
              TextSpan(
                text: '/${groupedCount(points.total)}',
                style: TextStyle(color: ui.muted, fontWeight: FontWeight.w500),
              ),
            ],
          ),
          GameStrings.pointsEarned,
        )
      else if ((rom.points ?? 0) > 0)
        (TextSpan(text: groupedCount(rom.points!)), GameStrings.points),
      if (rom.numPlayersCasual case final n?)
        (
          TextSpan(text: groupedCount(n)),
          phone ? GameStrings.playersOnRaShort : GameStrings.playersOnRa,
        ),
    ];
    if (cells.isEmpty) return const SizedBox.shrink();
    Widget cell(int i) => Container(
      padding: EdgeInsets.only(left: i == 0 ? 0 : (phone ? 14 : 20)),
      decoration: i == 0
          ? null
          : BoxDecoration(
              border: Border(left: BorderSide(color: ui.hairline)),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            cells[i].$1,
            style: ui.body.copyWith(
              fontSize: phone ? 20 : 22,
              height: phone ? 26 / 20 : 28 / 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            cells[i].$2,
            style: ui.body.copyWith(fontSize: phone ? 12 : 13, color: ui.muted),
          ),
        ],
      ),
    );
    return Container(
      padding: EdgeInsets.symmetric(vertical: phone ? 14 : 16),
      decoration: BoxDecoration(
        border: Border.symmetric(horizontal: BorderSide(color: ui.hairline)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < cells.length; i++)
            // On a phone each figure takes its own width and stays on one
            // line, shrinking before it would break.
            phone
                ? Flexible(
                    child: FittedBox(fit: BoxFit.scaleDown, child: cell(i)),
                  )
                : Expanded(child: cell(i)),
        ],
      ),
    );
  }

  Widget _achievementsSection({required bool sidePanel}) {
    final ui = context.ui;
    if (_achievementsLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final error = _achievementsError;
    if (error != null) {
      return Text(error, style: ui.body.copyWith(color: ui.muted));
    }
    final list = _achievements;
    if (list == null || list.isEmpty) {
      // The side column is a panel of its own, so it needs something to show.
      return sidePanel
          ? Text(
              GameStrings.noAchievementsInSet,
              style: ui.body.copyWith(color: ui.muted),
            )
          : const SizedBox.shrink();
    }
    return AchievementPanel(
      key: ValueKey((rom.filePath, rom.version)),
      achievements: list,
      players: rom.numPlayersCasual,
      locked: rom.wrongVersion,
    );
  }
}

/// One action of the details: a 34px icon and label row, red when it deletes.
class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  /// The phone form: 48px under a hairline, icon and text larger.
  final bool tall;

  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
    this.tall = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final color = danger ? ui.danger : ui.text;
    return UiFocusZoom(
      child: InkWell(
        onTap: onTap,
        borderRadius: ui.roundMd,
        child: Container(
          height: tall ? 48 : 34,
          padding: EdgeInsets.symmetric(horizontal: tall ? 0 : 8),
          decoration: tall
              ? BoxDecoration(
                  border: Border(top: BorderSide(color: ui.hairline)),
                )
              : null,
          child: Row(
            children: [
              Icon(
                icon,
                size: tall ? 20 : 16,
                color: danger ? color : ui.muted,
              ),
              SizedBox(width: tall ? 14 : 9),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.body.copyWith(
                    color: color,
                    fontWeight: danger ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The amber box for something about the file that needs attention.
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.title,
    required this.body,
    this.children = const [],
  });

  final String title;
  final String body;

  /// What goes under the text, buttons say.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(ui.warning.withValues(alpha: 0.1), ui.surface),
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.warning.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 20, color: ui.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: ui.body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: ui.warning,
                  ),
                ),
                const SizedBox(height: 4),
                Text(body, style: ui.body),
                ...children,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The 34px close button of the two column frame.
class _CloseButton extends StatelessWidget {
  /// On a picture it needs a ground of its own.
  final bool onArt;
  const _CloseButton({this.onArt = false});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: MaterialLocalizations.of(context).closeButtonTooltip,
      child: UiFocusZoom(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            width: 34,
            height: 34,
            alignment: onArt ? Alignment.center : Alignment.centerRight,
            decoration: BoxDecoration(
              color: onArt ? ui.surfaceAlt : null,
              borderRadius: ui.roundMd,
            ),
            child: Icon(Icons.close, size: 18, color: ui.text),
          ),
        ),
      ),
    );
  }
}

/// A one-shot scale pulse over a finished set's progress, played once when the
/// dialog opens on it. Skipped when the platform asks for no animations.
class _MasteryPulse extends StatefulWidget {
  final bool play;
  final Widget child;

  const _MasteryPulse({super.key, required this.play, required this.child});

  @override
  State<_MasteryPulse> createState() => _MasteryPulseState();
}

class _MasteryPulseState extends State<_MasteryPulse>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: UiMotion.slow,
  );
  late final _scale = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.06), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.06, end: 1.0), weight: 2),
  ]).animate(CurvedAnimation(parent: _controller, curve: UiMotion.curve));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // MediaQuery isn't readable in initState; start here, once.
    if (!_controller.isAnimating && !_controller.isCompleted) _maybePlay();
  }

  // A refresh that finishes the set while the dialog is open pulses too.
  @override
  void didUpdateWidget(_MasteryPulse old) {
    super.didUpdateWidget(old);
    if (!old.play) _maybePlay();
  }

  void _maybePlay() {
    if (widget.play && !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: _scale,
    alignment: Alignment.centerLeft,
    child: widget.child,
  );
}
