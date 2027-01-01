import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/folder_stats.dart' show formatBytes;
import '../models/rom_result.dart';
import '../services/app_mode.dart';
import '../services/play_view.dart';
import '../services/switch_grouping.dart' show isSwitchFile;
import '../services/switch_keys.dart';
import '../services/switch_sets.dart';
import '../services/title_parts.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_focusable.dart';

/// The game, its update and its DLC as three tiles: which of them are there,
/// as files of their own or inside the game's file. For a Switch or 3DS game.
class TitleTiles extends StatefulWidget {
  final List<RomResult> files;

  /// A tile was pressed: shows the files behind it.
  final void Function(TitlePart part, List<RomResult> files) onOpen;

  // Replaced by tests; the app reads the real file.
  final Future<SwitchHolds?> Function(String path) look;

  const TitleTiles({
    super.key,
    required this.files,
    required this.onOpen,
    this.look = _look,
  });

  @override
  State<TitleTiles> createState() => _TitleTilesState();
}

/// With the user's own keys file, when there is one.
Future<SwitchHolds?> _look(String path) async =>
    switchHolds(path, keysPath: await switchKeysPath());

class _TitleTilesState extends State<TitleTiles> {
  /// What the game's file says is in it. Null while that is not known.
  SwitchHolds? _holds;
  bool _reading = false, _unreadable = false;
  List<String> _paths = const [];

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(TitleTiles old) {
    super.didUpdateWidget(old);
    if (!listEquals(_paths, _now)) _read();
  }

  List<String> get _now => [for (final f in widget.files) f.filePath];

  Future<void> _read() async {
    final paths = _paths = _now;
    _holds = null;
    _unreadable = false;
    final game = paths
        .where((f) =>
            isSwitchFile(p.basename(f)) && titlePart(f) == TitlePart.base)
        .firstOrNull;
    _reading = game != null;
    if (game == null) return;
    final holds = await widget.look(game);
    if (!mounted || !identical(paths, _paths)) return;
    setState(() {
      _reading = false;
      _holds = holds;
      _unreadable = holds == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final holds = _holds;
    final unknown = holds?.unknown ?? 0;
    List<RomResult> of(TitlePart part) =>
        [for (final f in widget.files) if (titlePart(f.filePath) == part) f];

    String about(TitlePart part, List<RomResult> files) {
      if (files.isEmpty) {
        final inside = switch (part) {
          TitlePart.base => null,
          TitlePart.update when holds?.update ?? false =>
            StorageStrings.updateInside(holds!.version),
          TitlePart.dlc when (holds?.dlc ?? 0) > 0 =>
            StorageStrings.dlcInside(holds!.dlc),
          _ => null,
        };
        if (inside != null) return inside;
        if (part == TitlePart.base) return StorageStrings.noneHere;
        if (_reading) return '';
        return unknown > 0 || _unreadable
            ? StorageStrings.notKnown
            : StorageStrings.noneHere;
      }
      final sizes = [for (final f in files) ?f.fileSize];
      final version = part == TitlePart.update
          ? titlePartLabels([files.last.filePath])
              .single
              .substring(RomStatusStrings.partUpdate.length)
              .trim()
          : '';
      final details = [
        if (version.isNotEmpty) version,
        if (files.length > 1 || !playView.folderDetails)
          StorageStrings.fileCount(files.length),
        if (playView.folderDetails && sizes.length == files.length)
          formatBytes(sizes.fold(0, (a, b) => a + b)),
      ];
      return details.isEmpty
          ? StorageStrings.fileCount(files.length)
          : details.join(', ');
    }

    Widget tile(TitlePart part, String name, IconData icon) {
      final files = of(part);
      final there = files.isNotEmpty ||
          (part == TitlePart.update && (holds?.update ?? false)) ||
          (part == TitlePart.dlc && (holds?.dlc ?? 0) > 0);
      final color = there ? ui.text : ui.muted;
      final open = files.isEmpty ? null : () => widget.onOpen(part, files);
      final body = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: there ? ui.surface : null,
          borderRadius: ui.roundMd,
          border: Border.all(
              color: there ? ui.border : ui.hairline, width: ui.borderWidth),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body
                        .copyWith(fontWeight: FontWeight.w600, color: color),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              about(part, files),
              style: ui.body
                  .copyWith(fontSize: 13, height: 18 / 13, color: ui.muted),
            ),
          ],
        ),
      );
      if (open == null) return MergeSemantics(child: body);
      return Tooltip(
        message: StorageStrings.seeFiles,
        child: Semantics(
          button: true,
          child: UiFocusable(
            onPressed: open,
            borderRadius: ui.roundMd,
            flourish: FocusFlourish.none,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: open,
              child: body,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, (part, name, icon)) in const [
                (
                  TitlePart.base,
                  StorageStrings.filesGame,
                  Icons.videogame_asset_outlined,
                ),
                (
                  TitlePart.update,
                  StorageStrings.filesUpdate,
                  Icons.arrow_circle_up,
                ),
                (
                  TitlePart.dlc,
                  StorageStrings.filesDlc,
                  Icons.card_giftcard,
                ),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: tile(part, name, icon)),
              ],
            ],
          ),
        ),
        if (unknown > 0) ...[
          const SizedBox(height: 6),
          Text(
            [
              StorageStrings.alsoHolds(unknown),
              if (!gamingMode) StorageStrings.keysCanTell,
            ].join(' '),
            style:
                ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted),
          ),
        ],
      ],
    );
  }
}
