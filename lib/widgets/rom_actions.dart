import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import 'package:flutter/services.dart';
import '../services/ra_image_cache.dart';
import 'package:path/path.dart' as p;
import '../models/rom_result.dart';
import '../services/android_emulators.dart';
import '../services/app_mode.dart';
import '../services/file_actions.dart';
import '../services/icon_service.dart';
import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/log_service.dart';
import '../services/cartridge_trim.dart';
import '../services/scan_run.dart';
import '../services/console_map.dart';
import 'confirm_recycle_dialog.dart';
import 'game_detail_dialog.dart';
import 'positioned_menu.dart';
import 'ra_image.dart';
import '../services/emulator_store.dart';
import '../services/scan_settings.dart';
import '../services/scraper/scraped_store.dart';
import '../services/shortcut_art.dart';
import '../services/member_key.dart';
import '../services/playlist_store.dart';
import 'play_with_dialog.dart';
import 'playlist_picker.dart';
import 'rom_thumb.dart';
import 'set_emulator_dialog.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';
import '../theme/ui_tokens.dart';

/// Fallback status icon when a ROM has no box art.
Widget romStatusIcon(RomResult rom) => switch (rom.status) {
  RomStatus.notFetched => const Icon(
    Icons.cloud_download_outlined,
    color: Colors.grey,
  ),
  RomStatus.checking => const SizedBox(
    width: 24,
    height: 24,
    child: CircularProgressIndicator(strokeWidth: 2),
  ),
  // Neutral on purpose: a green check in place of a cover read as "done".
  RomStatus.supported => const Icon(Icons.image_outlined, color: Colors.grey),
  RomStatus.unsupported => const Icon(Icons.cancel, color: Colors.red),
  RomStatus.unsupportedFormat => const Icon(
    Icons.warning_amber,
    color: Colors.orange,
  ),
  RomStatus.error => const Icon(
    Icons.report_gmailerrorred,
    color: Colors.blueGrey,
  ),
  RomStatus.localOnly => const Icon(Icons.videogame_asset, color: Colors.grey),
};

/// Context menu + action handling for a ROM tile, shared by both tiles.
/// [onDismissDuplicate] is only offered when non-null.
class RomActions {
  final RomResult rom;
  final PlaylistStore store;
  final VoidCallback? onDeleted;
  final VoidCallback? onExcluded;
  final VoidCallback? onPlaylistChanged;
  final VoidCallback? onFetch;
  final VoidCallback? onDismissDuplicate;
  final bool isSelected;
  final void Function(String action)? onSelectionAction;
  // All files this tile stands for (a multi-disc set). Null → just [rom].
  // Delete/exclude act on the whole set.
  final List<String>? groupPaths;

  /// Opens the page of a tile that stands for several files, with all of them.
  /// Null: [rom] is the only one.
  final VoidCallback? onDetail;

  const RomActions({
    required this.rom,
    required this.store,
    this.onDeleted,
    this.onExcluded,
    this.onPlaylistChanged,
    this.onFetch,
    this.onDismissDuplicate,
    this.isSelected = false,
    this.onSelectionAction,
    this.groupPaths,
    this.onDetail,
  });

  /// What can't be done while the file is out of reach.
  static const _needFile = {
    'play',
    'play_with',
    'shortcut',
    'reveal',
    'untrim',
    'delete',
  };

  List<String> get _paths => groupPaths ?? [rom.filePath];

  Future<void> showContextMenu(BuildContext context, Offset position) async {
    final canOpenRa = rom.status == RomStatus.supported && rom.gameId != null;
    // "Play with…" is offered only when this console has more than one added
    // emulator: with one there is nothing to choose and Play already uses it.
    final consoleId = await _consoleId();
    final alternatives = consoleId == null
        ? const <Emulator>[]
        : await EmulatorStore.emulatorsForConsole(consoleId);
    if (!context.mounted) return;
    final ui = context.ui;
    // Board Y-17: the game at the top, then the actions in groups (play;
    // file and web; library; exclude and delete) between hairlines. Gaming
    // mode leaves out everything that curates or edits the library.
    final groups = <List<PopupMenuEntry<String>>>[
      [
        // The only way into the dialog once a click is set to launch.
        if (canOpenDetail(rom))
          _item(
            ui,
            'detail',
            Icons.info_outline,
            GameActionStrings.gameDetails,
          ),
        // Beta: only a handful of emulators have been tested end to end.
        _item(
          ui,
          'play',
          Icons.play_arrow_outlined,
          GameActionStrings.playLabel,
          beta: true,
        ),
        if (alternatives.length > 1)
          _item(
            ui,
            'play_with',
            Icons.playlist_play,
            GameActionStrings.playWithMenu,
          ),
        if (Platform.isWindows)
          _item(
            ui,
            'shortcut',
            Icons.desktop_windows_outlined,
            GameActionStrings.desktopShortcutLabel,
            beta: true,
          ),
        if (Platform.isAndroid)
          _item(
            ui,
            'shortcut',
            Icons.add_to_home_screen,
            GameActionStrings.homeScreenShortcutLabel,
            beta: true,
          ),
      ],
      [
        if (!gamingMode) ...[
          _item(
            ui,
            'reveal',
            Icons.folder_open_outlined,
            GameActionStrings.reveal,
          ),
          _item(ui, 'copy', Icons.copy, GameActionStrings.copyPath),
        ],
        _item(ui, 'google', Icons.search, GameActionStrings.searchGoogle),
        if (canOpenRa)
          _item(ui, 'ra', Icons.open_in_new, GameActionStrings.openRaPage),
      ],
      [
        if (!gamingMode &&
            rom.status != RomStatus.checking &&
            !rom.isLocalOnly &&
            onFetch != null)
          rom.status == RomStatus.supported
              ? _item(ui, 'fetch', Icons.sync, GameActionStrings.syncProgress)
              : _item(
                  ui,
                  'fetch',
                  Icons.cloud_download_outlined,
                  GameActionStrings.fetch,
                ),
        if (rom.status == RomStatus.unsupported)
          _item(
            ui,
            'why_unsupported',
            Icons.help_outline,
            GameActionStrings.whyUnsupported,
          ),
        if (!gamingMode &&
            rom.duplicateGroupId != null &&
            onDismissDuplicate != null)
          _item(
            ui,
            'dismiss_dup',
            Icons.do_not_disturb_on_outlined,
            GameActionStrings.notDuplicate,
          ),
        _item(
          ui,
          'playlist',
          Icons.playlist_add,
          GameActionStrings.addToPlaylist,
        ),
      ],
      if (!gamingMode)
        [
          if (!ScanRun.busy && trimmedSpace(rom.filePath) > 0)
            _item(ui, 'untrim', Icons.unfold_more, StorageStrings.putSpaceBack),
          _item(ui, 'exclude', Icons.block, GameActionStrings.exclude),
          _item(
            ui,
            'delete',
            Icons.delete_outline,
            Platform.isAndroid
                ? GameActionStrings.delete
                : GameActionStrings.moveToRecycleBin,
            danger: true,
          ),
        ],
    ];
    final choice = await showPositionedMenu<String>(context, position, [
      _MenuHeader(rom: rom),
      for (final g in groups.where((g) => g.isNotEmpty)) ...[
        const PopupMenuDivider(height: 9),
        ...g,
      ],
    ]);
    if (choice == null || !context.mounted) return;
    await handle(context, choice);
  }

  PopupMenuItem<String> _item(
    UiTokens ui,
    String value,
    IconData icon,
    String label, {
    bool beta = false,
    bool danger = false,
  }) {
    final color = danger ? ui.danger : ui.text;
    return PopupMenuItem(
      value: value,
      height: 34,
      child: UiFocusZoom(
        child: Row(
          children: [
            Icon(icon, size: 16, color: danger ? color : ui.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: ui.body.copyWith(
                  color: color,
                  fontWeight: danger ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (beta)
              Text(
                GameActionStrings.betaTag,
                style: ui.body.copyWith(fontSize: 12, color: ui.muted),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> handle(BuildContext context, String choice) async {
    if (isSelected &&
        onSelectionAction != null &&
        (choice == 'delete' || choice == 'playlist' || choice == 'exclude')) {
      onSelectionAction!(choice);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    void snack(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    if (_needFile.contains(choice) &&
        !await Library.instance.isReachable(rom.filePath)) {
      snack(LibraryFolderStrings.needsFile(libraryFolderAround(rom.filePath)));
      unawaited(Library.instance.refreshMissingSystems());
      return;
    }
    if (!context.mounted) return;

    switch (choice) {
      case 'detail' when onDetail != null:
        onDetail!();
      case 'detail':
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
      case 'play':
        await _play(context, snack);
      case 'play_with':
        await _playWith(context, snack);
      case 'shortcut':
        if (Platform.isAndroid) {
          await _createAndroidShortcut(context, snack);
        } else {
          await _createShortcut(context, snack);
        }
      case 'reveal':
        if (!await FileActions.revealInExplorer(rom.filePath)) {
          snack(GameActionStrings.revealFailed);
        }
      case 'copy':
        await Clipboard.setData(ClipboardData(text: rom.filePath));
        snack(GameActionStrings.pathCopied);
      case 'fetch':
        onFetch?.call();
      case 'google':
        if (!await FileActions.openUrl(
          FileActions.googleSearchUrl(rom.filePath),
        )) {
          snack(GameActionStrings.browserFailed);
        }
      case 'ra':
        if (rom.gameId != null &&
            !await FileActions.openUrl(FileActions.raGameUrl(rom.gameId!))) {
          snack(GameActionStrings.browserFailed);
        }
      case 'untrim':
        // Many GB for a big cartridge.
        snack(StorageStrings.puttingSpaceBack);
        try {
          await untrimCartridge(rom.filePath);
          await Library.instance.replaceFile(
              rom.filePath, rom.filePath, await File(rom.filePath).length());
          snack(StorageStrings.spaceBack);
        } catch (e) {
          LogService.error('RomActions/untrim', 'Failed', err: e);
          snack(StorageStrings.spaceBackFailed);
        }
      case 'why_unsupported':
        await _showWhyUnsupported(context);
      case 'dismiss_dup':
        onDismissDuplicate?.call();
      case 'playlist':
        await PlaylistPicker.show(
          context,
          store,
          memberKeyFor(gameId: rom.gameId, version: rom.version, filePath: rom.filePath),
        );
        onPlaylistChanged?.call();
      case 'delete':
        await _confirmDelete(context, messenger);
      case 'exclude':
        await ScanSettings.addExcludedFiles(_paths);
        onExcluded?.call();
        snack(GameActionStrings.excluded(rom.fileName));
    }
  }

  // Launch via the console's emulator; unknown console -> OS default.
  // No emulator yet -> offer to set one and retry.
  Future<void> _play(BuildContext context, void Function(String) snack) async {
    final consoleId = await _consoleId();
    if (consoleId == null) {
      LogService.info(
        'RomActions/launch',
        'Launch ${rom.fileName}: unknown console, using OS default app',
      );
      if (!await FileActions.launchWithDefaultApp(rom.filePath)) {
        snack(GameActionStrings.launchFailed);
      }
      return;
    }
    if (!context.mounted) return;
    if (Platform.isAndroid) {
      await _playAndroid(context, consoleId, snack);
      return;
    }
    final command = await _commandOrPrompt(context, consoleId);
    if (command == null) return;
    await _launchDesktop(command, consoleId, snack);
  }

  // Android: hand the ROM to the connected app via an intent.
  Future<void> _playAndroid(
    BuildContext context,
    int consoleId,
    void Function(String) snack,
  ) async {
    final emu = await _emulatorOrPrompt(context, consoleId);
    if (emu == null) return;
    await _launchAndroid(emu, consoleId, snack);
  }

  // Android: fire the intent for [emu] and report the outcome.
  Future<void> _launchAndroid(
    Emulator emu,
    int consoleId,
    void Function(String) snack,
  ) async {
    final err = await AndroidEmulators.launchRomLogged(
      package: emu.exePath,
      kindId: emu.kindId,
      consoleId: consoleId,
      romPath: rom.filePath,
      subject: '${rom.fileName} in ${emu.name}',
      logContext: 'RomActions/launch',
    );
    if (err != null) snack(GameActionStrings.openInFailed(emu.name, err));
  }

  // The console's connected emulator, offering to set one when it has none.
  Future<Emulator?> _emulatorOrPrompt(
    BuildContext context,
    int consoleId,
  ) async {
    final existing = await EmulatorStore.connectedEmulator(consoleId);
    if (existing != null) return existing;
    if (!context.mounted) return null;
    if (!await showSetEmulatorDialog(context, consoleId)) return null;
    return EmulatorStore.connectedEmulator(consoleId);
  }

  // Launch this one game in an emulator the user picks, using the catalog's
  // args for the pair. The console's own connection is left alone.
  Future<void> _playWith(
    BuildContext context,
    void Function(String) snack,
  ) async {
    final consoleId = await _consoleId();
    if (consoleId == null) {
      snack(GameActionStrings.unknownConsole);
      return;
    }
    final choices = await EmulatorStore.emulatorsForConsole(consoleId);
    if (!context.mounted) return;
    final emu = await showPlayWithDialog(
      context,
      choices,
      ConsoleMap.nameFor(consoleId) ?? GameActionStrings.thisSystem,
    );
    if (emu == null) return;
    if (Platform.isAndroid) {
      await _launchAndroid(emu, consoleId, snack);
      return;
    }
    final command = await EmulatorStore.commandForEmulator(emu, consoleId);
    if (command == null) {
      snack(GameActionStrings.noLaunchCommand(emu.name));
      return;
    }
    await _launchDesktop(command, consoleId, snack, emulatorName: emu.name);
  }

  // Desktop: run [command] for this ROM and report the outcome.
  // [emulatorName] is set only when the user picked the emulator themselves.
  Future<void> _launchDesktop(
    String command,
    int consoleId,
    void Function(String) snack, {
    String? emulatorName,
  }) async {
    final inEmu = emulatorName == null ? '' : ' in $emulatorName';
    LogService.info(
      'RomActions/launch',
      'Launch ${rom.fileName} (console $consoleId)$inEmu via: $command',
    );
    if (!await FileActions.launchWithTemplate(command, rom.filePath)) {
      LogService.error(
        'RomActions/launch',
        'Launch failed for ${rom.fileName}$inEmu via: $command',
      );
      snack(GameActionStrings.launchFailed);
    }
  }

  // This ROM's console: the scanned id, else its folder's mapping.
  Future<int?> _consoleId() async =>
      rom.consoleId ??
      await ScanSettings.consoleIdForFolder(p.dirname(rom.filePath));

  // Launch command for [consoleId], prompting to set an emulator if missing.
  Future<String?> _commandOrPrompt(BuildContext context, int consoleId) async {
    final existing = await EmulatorStore.commandFor(consoleId);
    if (existing != null) return existing;
    if (!context.mounted) return null;
    final set = await showSetEmulatorDialog(context, consoleId);
    if (!set) return null;
    return EmulatorStore.commandFor(consoleId);
  }

  // Android: pins a home-screen shortcut that relaunches this ROM through the
  // app (re-grants the file URI, rebuilds the intent).
  Future<void> _createAndroidShortcut(
    BuildContext context,
    void Function(String) snack,
  ) async {
    final consoleId = await _consoleId();
    if (consoleId == null) {
      snack(GameActionStrings.unknownConsole);
      return;
    }
    if (!context.mounted) return;
    final emu = await _emulatorOrPrompt(context, consoleId);
    if (emu == null) return;
    final err = await AndroidEmulators.createShortcut(
      package: emu.exePath,
      label: p.basenameWithoutExtension(rom.filePath),
      kindId: emu.kindId,
      consoleId: consoleId,
      romPath: rom.filePath,
      iconPath: await _shortcutIcon(ico: false),
    );
    snack(
      err == null
          ? GameActionStrings.homeShortcutAdded
          : GameActionStrings.shortcutFailed(err),
    );
  }

  // Windows-only: Desktop .lnk that opens this ROM in its console's emulator.
  Future<void> _createShortcut(
    BuildContext context,
    void Function(String) snack,
  ) async {
    if (!Platform.isWindows) {
      snack(GameActionStrings.desktopShortcutsWindowsOnly);
      return;
    }
    final consoleId = await _consoleId();
    if (consoleId == null) {
      snack(GameActionStrings.unknownConsole);
      return;
    }
    if (!context.mounted) return;
    final command = await _commandOrPrompt(context, consoleId);
    if (command == null) return;

    // .lnk target = emulator exe, argument = ROM (re-quoted if spaced).
    final filled = command
        .replaceAll('{file.path}', rom.filePath)
        .replaceAll('{file.dir}', p.dirname(rom.filePath));
    final tokens = FileActions.tokenizeCommand(filled);
    if (tokens.isEmpty) {
      snack(GameActionStrings.launchCommandFailed);
      return;
    }
    final args = tokens
        .sublist(1)
        .map((t) => t.contains(' ') ? '"$t"' : t)
        .join(' ');
    final lnk = await FileActions.createEmulatorShortcut(
      shortcutName: p.basenameWithoutExtension(rom.filePath),
      targetPath: tokens.first,
      arguments: args,
      iconPath: await _shortcutIcon(ico: true),
    );
    snack(
      lnk == null
          ? GameActionStrings.desktopShortcutFailed
          : GameActionStrings.desktopShortcutCreated,
    );
  }

  // The game's best picture as a square icon file, in the order set in
  // Settings. Null leaves the shortcut with its default icon.
  Future<String?> _shortcutIcon({required bool ico}) async {
    await ScrapedStore.instance.load();
    final sources = shortcutArt(
      rom,
      ScrapedStore.instance.get(rom.filePath),
      shortcutArtListenable.value,
    );
    for (final (:file, :raPath) in sources) {
      try {
        final png = file != null
            ? File(file)
            : await raCacheManager.getSingleFile(raImageUrl(raPath!));
        if (!png.existsSync()) continue;
        // Named after the picture too: Windows keeps showing the old icon for
        // a file name it has already seen.
        final key = md5.convert(
          utf8.encode([rom.filePath, file ?? raPath].join('|')),
        );
        final icon = await IconService.writeIcon(png, key: '$key', ico: ico);
        if (icon != null) return icon.path;
      } catch (_) {
        // Couldn't be fetched: the next one may.
      }
    }
    return null;
  }

  // Explains no-match causes and links the console's supported-games list.
  Future<void> _showWhyUnsupported(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => UiDialog(
        title: GameActionStrings.whyUnsupported,
        actions: [
          UiButton(
            label: GameActionStrings.close,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          UiButton(
            label: GameActionStrings.openSupportedList,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
        child: const Text(GameActionStrings.whyUnsupportedBody),
      ),
    );
    if (open != true) return;
    if (!await FileActions.openUrl(
      FileActions.raSupportedListUrl(rom.consoleId ?? rom.hashConsoleId),
    )) {
      messenger.showSnackBar(
        const SnackBar(content: Text(GameActionStrings.browserFailed)),
      );
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    ScaffoldMessengerState messenger,
  ) async {
    final paths = _paths;
    final prompt = deleteConfirmMessage(
      name: rom.fileName,
      discs: paths.length,
    );
    final ok = await confirmRecycleDialog(context, prompt);
    if (!ok) return;
    var any = false;
    for (final path in paths) {
      if (await Library.instance.deleteRom(path)) any = true;
    }
    if (any) {
      onDeleted?.call();
      messenger.showSnackBar(SnackBar(content: Text(deletedConfirmation)));
    } else {
      messenger.showSnackBar(
        const SnackBar(content: Text(GameActionStrings.deleteFailed)),
      );
    }
  }
}

/// The game menu's header: its icon, title and "console, N of M earned".
/// Not selectable.
class _MenuHeader extends PopupMenuEntry<String> {
  final RomResult rom;

  const _MenuHeader({required this.rom});

  @override
  double get height => 52;

  @override
  bool represents(String? value) => false;

  @override
  State<_MenuHeader> createState() => _MenuHeaderState();
}

class _MenuHeaderState extends State<_MenuHeader> {
  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final rom = widget.rom;
    final art = rom.thumbArt;
    final sub = GameActionStrings.menuProgress(
      rom.consoleName,
      rom.wrongVersion ? null : rom.earnedAchievements,
      rom.achievementCount,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 6),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 36,
            child: ScrapedStore.instance.get(rom.filePath)?.chosenCover != null
                ? RomThumb(rom: rom, size: 36)
                : art == null
                ? Center(child: romStatusIcon(rom))
                : RaImage(
                    url: raImageUrl(art),
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    borderRadius: ui.roundSm,
                    error: Center(child: romStatusIcon(rom)),
                  ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  gameDisplayName(rom.gameTitle, rom.fileName),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.body.copyWith(fontWeight: FontWeight.w600),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
