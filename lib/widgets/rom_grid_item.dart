import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/rom_result.dart';
import '../models/rom_tags.dart' show romRegions;
import '../services/hotness.dart';
import '../services/member_key.dart';
import '../services/app_mode.dart';
import '../services/play_view.dart';
import '../services/playlist_store.dart';
import '../services/rom_tap.dart';
import '../theme/ui_tokens.dart';
import 'game_cover.dart';
import 'game_detail_dialog.dart';
import 'ui/ui_card.dart';
import 'ui/ui_focusable.dart';
import 'rom_actions.dart';
import 'rom_badges.dart';
import 'rom_progress.dart';
import 'rom_thumb.dart';
import '../strings.dart';

/// Lays chips out left to right at their own width and paints only those that
/// fit whole; the rest are left out rather than cut mid-chip.
class _WholeChips extends FlowDelegate {
  const _WholeChips();

  static const _gap = 6.0;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints(maxHeight: constraints.maxHeight);

  @override
  void paintChildren(FlowPaintingContext context) {
    var x = 0.0;
    for (var i = 0; i < context.childCount; i++) {
      final size = context.getChildSize(i)!;
      if (x + size.width > context.size.width) return;
      final y = (context.size.height - size.height) / 2;
      context.paintChild(i, transform: Matrix4.translationValues(x, y, 0));
      x += size.width + _gap;
    }
  }

  @override
  bool shouldRepaint(_WholeChips oldDelegate) => false;
}

/// Touch-first platforms, where nothing hovers: the games grid keeps a tile's
/// file line on show there. Read from the theme so a test can pick one.
bool isTouchPlatform(BuildContext context) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };

/// The one game tile, shared by Home and the library grid.
///
/// The library grid ([lean] false, the default) is the full-featured tile: a
/// [UiCard] with the achievement numbers + chips, a muted status/size line, and
/// the accent favorite fill, plus tap, the context menu, and multi-select.
/// Home passes [lean] true for the bare, framed cover with just the numbers and
/// console (its clean shelf), keeping the same behavior. Progress reads the way
/// Home shows it either way: a trophy or a strip on the art.
class RomGridItem extends StatelessWidget {
  final RomResult rom;
  final PlaylistStore store;
  final VoidCallback? onDeleted;
  final VoidCallback? onExcluded;
  final VoidCallback? onPlaylistChanged;
  final VoidCallback? onFetch;
  final bool isSelected;
  final bool isSelectMode;
  final void Function({required bool isShift})? onSelectToggle;
  final void Function(String action)? onSelectionAction;
  // Non-null for a multi-disc listing: opens the group dialog instead of the
  // single-ROM one, and [discCount] renders a disc badge.
  final VoidCallback? onOpen;
  final int? discCount;
  final List<String>? groupPaths;
  // Home's lean shelf: bare framed art, numbers + console, no card/chips/status.
  final bool lean;
  // The games grid's own tile (see _listingTile): bar, tags, status, hover
  // menu and file line. Home leaves this off for its clean shelf.
  final bool listingExtras;
  // Fixed cell size (Home's square shelf). Null lets the art fill the grid cell.
  final double? height;
  final double? width;

  const RomGridItem({
    super.key,
    required this.rom,
    required this.store,
    this.onDeleted,
    this.onExcluded,
    this.onPlaylistChanged,
    this.onFetch,
    this.isSelected = false,
    this.isSelectMode = false,
    this.onSelectToggle,
    this.onSelectionAction,
    this.onOpen,
    this.discCount,
    this.groupPaths,
    this.lean = false,
    this.listingExtras = false,
    this.height,
    this.width,
  });

  RomActions get _actions => RomActions(
    rom: rom,
    store: store,
    onDeleted: onDeleted,
    onExcluded: onExcluded,
    onPlaylistChanged: onPlaylistChanged,
    onFetch: onFetch,
    isSelected: isSelected,
    onSelectionAction: onSelectionAction,
    groupPaths: groupPaths,
  );

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (listingExtras) return _listingTile(context, ui);
    final displayTitle = listingTitle(rom.gameTitle, rom.fileName);
    final fileName = !gamingMode && displayTitle != rom.fileName
        ? rom.fileName
        : null;

    if (lean) {
      return UiFocusable(
        onPressed: () => _onTap(context),
        borderRadius: ui.roundMd, // matches GameCover's framed-art corners
        focusScale: uiTilePop, // square tile: zoom + tilt
        flourish: FocusFlourish.tilt,
        showShadow: false, // blurred lift shadow reads as a muddy halo here
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _onTap(context),
          onSecondaryTapDown: (d) =>
              _actions.showContextMenu(context, d.globalPosition),
          onLongPressStart: (d) =>
              _actions.showContextMenu(context, d.globalPosition),
          child: GameCover(
            rom: rom,
            height: height,
            width: width,
            fileName: fileName,
            artOverlays: [
              ?discBadge(discCount, ui, fileName: rom.fileName),
              ?dupBadge(rom, ui),
            ],
            corner: isSelectMode ? _selectionDot(ui) : null,
            meta: _leanMeta(ui),
          ),
        ),
      );
    }

    final isFavorite = store.isFavorite(
      memberKeyFor(gameId: rom.gameId, filePath: rom.filePath),
    );
    // Favorite cards are accent-filled, so their labels flip to ui.favoriteInk
    // (the ground colour) to read against the fill.
    final fg = isFavorite ? ui.favoriteInk : null;
    final subline = _subline(ui);
    return GestureDetector(
      onSecondaryTapDown: (d) =>
          _actions.showContextMenu(context, d.globalPosition),
      onLongPressStart: (d) =>
          _actions.showContextMenu(context, d.globalPosition),
      child: UiCard(
        padding: EdgeInsets.zero,
        color: isFavorite ? ui.favoriteFill : null,
        focusScale: uiTilePop, // square tile: zoom + tilt
        flourish: FocusFlourish.tilt,
        showShadow: false, // blurred lift shadow reads as a muddy halo here
        onTap: () => _onTap(context),
        child: GameCover(
          rom: rom,
          framedArt: false,
          foreground: fg,
          textPadding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          fileName: fileName,
          artOverlays: [
            ?discBadge(discCount, ui, fileName: rom.fileName),
            ?dupBadge(rom, ui),
          ],
          corner: isSelectMode ? _selectionDot(ui) : null,
          meta: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              GameMetaRow(rom: rom, numberColor: fg, trailing: _chips(ui)),
              if (subline != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    subline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: fg ?? _sublineColor(ui),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _onTap(BuildContext context) {
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (ctrl || shift || isSelectMode) {
      onSelectToggle?.call(isShift: shift);
    } else if (onOpen != null && romTapListenable.value != RomTapAction.play) {
      // A screen-supplied open (Home shelves, big picture) still wins while
      // clicks open details; on Play the launch takes over.
      onOpen!();
    } else {
      openRomOnTap(
        context,
        rom,
        store: store,
        onDeleted: onDeleted,
        onPlaylistChanged: onPlaylistChanged,
        onFetch: onFetch,
      );
    }
  }

  /// The games grid tile, as drawn: the square icon, the name on two lines,
  /// then the tags and the segmented bar with its count (or the status where
  /// there is no set). A check marks a selected tile. Hover or focus brings up
  /// the "..." game menu and, over the art's foot, the file name and size;
  /// touch screens have no hover, so they keep that line under the name.
  Widget _listingTile(BuildContext context, UiTokens ui) {
    final touch = isTouchPlatform(context);
    final showFile = !gamingMode;
    final title = listingTitle(rom.gameTitle, rom.fileName);
    final status = gamingMode ? null : romStatusText(rom);
    final total = rom.achievementCount ?? 0;
    final noAch = noAchBadge(rom);
    final chips = [?noAch, ...tagBadges(rom.fileName)];
    final mastered = total > 0 && (rom.earnedAchievements ?? 0) >= total;
    // After the tags: the bar, or the status where there is no set. The NO
    // ACH tag already says what "No achievements" would.
    final Widget? trailing = total > 0 && playView.achievementCount
        ? RomMiniBar(rom: rom)
        : status == null || noAch != null
        ? null
        : Text(
            status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.body.copyWith(
              fontSize: 12,
              height: 16 / 12,
              color: _sublineColor(ui),
            ),
          );
    return UiFocusable(
      onPressed: () => _onTap(context),
      borderRadius: ui.roundSm,
      focusScale: uiTilePop, // square tile: zoom + tilt
      flourish: FocusFlourish.tilt,
      showShadow: false,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _onTap(context),
        onSecondaryTapDown: (d) =>
            _actions.showContextMenu(context, d.globalPosition),
        onLongPressStart: (d) =>
            _actions.showContextMenu(context, d.globalPosition),
        child: Builder(
          builder: (context) {
            final lit = UiFocusable.litOf(context);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: Stack(
                    fit: StackFit.expand,
                    clipBehavior: Clip.none,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: ColoredBox(
                          color: ui.surfaceAlt,
                          child: RomThumb(
                            rom: rom,
                            size: null,
                            raArt: rom.thumbArt ?? rom.boxArt,
                          ),
                        ),
                      ),
                      if (isSelected)
                        Positioned(
                          left: -4,
                          top: -4,
                          right: -4,
                          bottom: -4,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(color: ui.primary, width: 2),
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        top: 6,
                        left: 6,
                        right: 36,
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            ?_hotTag(ui),
                            ?discBadge(discCount, ui, fileName: rom.fileName),
                            ?dupBadge(rom, ui),
                          ],
                        ),
                      ),
                      if (isSelected)
                        Positioned(top: 6, right: 6, child: _checkMark(ui))
                      else if (lit)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: RomMoreButton(
                            filled: true,
                            onOpen: (pos) =>
                                _actions.showContextMenu(context, pos),
                          ),
                        )
                      else if (mastered)
                        Positioned(top: 6, right: 6, child: _trophy(ui)),
                      if (lit && !touch && showFile)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: _fileOverlay(ui),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(
                      fontSize: 13,
                      height: 17 / 13,
                      fontWeight: FontWeight.w500,
                      decoration: lit ? TextDecoration.underline : null,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                SizedBox(
                  height: 16,
                  child: Row(
                    children: [
                      // Tags take at most a third of the line (all of it when
                      // nothing follows), whole tags only: one that doesn't
                      // fit is left out, never drawn as a cut sliver.
                      if (chips.isNotEmpty)
                        Flexible(
                          child: Flow(
                            delegate: const _WholeChips(),
                            children: chips,
                          ),
                        ),
                      if (trailing != null) ...[
                        if (chips.isNotEmpty) const SizedBox(width: 6),
                        Expanded(flex: 2, child: trailing),
                      ],
                    ],
                  ),
                ),
                if (touch && showFile)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _fileLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body.copyWith(
                        fontSize: 11,
                        height: 15 / 11,
                        color: ui.muted,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// "16.8 MB, USA": the size and the regions in the file name.
  String get _detailLine =>
      [?rom.fileSizeLabel, ...romRegions(rom.fileName)].join(', ');

  /// The touch tile's line under the name: the file name then its details.
  String get _fileLine => [
    rom.fileName,
    if (_detailLine.isNotEmpty) _detailLine,
  ].join(CommonStrings.dotSepWide);

  Widget _fileOverlay(UiTokens ui) => Container(
    key: const ValueKey('tile-file-overlay'),
    color: ui.primary,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: DefaultTextStyle.merge(
      style: ui.body.copyWith(
        fontSize: 12,
        height: 15 / 12,
        color: ui.onPrimary,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(rom.fileName, maxLines: 3, overflow: TextOverflow.ellipsis),
          if (_detailLine.isNotEmpty)
            Text(
              _detailLine,
              maxLines: 1,
              style: TextStyle(color: ui.onPrimary.withValues(alpha: 0.8)),
            ),
        ],
      ),
    ),
  );

  /// "Hot" over the art's corner: the set has a large active player base.
  Widget? _hotTag(UiTokens ui) => !isHotGame(rom) || !playView.hot
      ? null
      : Tooltip(
          message: GameStrings.hotTooltip(rom.numPlayersCasual),
          child: Container(
            height: 20,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: ui.primary,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              FolderStrings.hotToggle,
              style: ui.body.copyWith(
                fontSize: 12,
                height: 20 / 12,
                fontWeight: FontWeight.w600,
                color: ui.onPrimary,
              ),
            ),
          ),
        );

  Widget _checkMark(UiTokens ui) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(color: ui.primary, shape: BoxShape.circle),
    child: Icon(Icons.check, size: 14, color: ui.onPrimary),
  );

  Widget _trophy(UiTokens ui) => Container(
    width: 26,
    height: 26,
    decoration: BoxDecoration(
      color: ui.accentGames,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Icon(Icons.emoji_events, size: 16, color: ui.background),
  );

  /// Home's meta line: `earned/total` in the mono/olive, then the console name.
  /// The numbers drop when the set has none, so an unmatched tile shows just its
  /// console.
  Widget _leanMeta(UiTokens ui) {
    final total = rom.achievementCount ?? 0;
    final earned = rom.earnedAchievements ?? 0;
    final console = rom.consoleName ?? '';
    return Row(
      children: [
        if (total > 0 && playView.achievementCount)
          Text(
            CommonStrings.fraction(earned, total),
            style: ui.mono.copyWith(fontSize: 11, color: ui.accentGames),
          ),
        Expanded(
          child: Text(
            total > 0 && playView.achievementCount
                ? FolderStrings.consoleAfterCount(console)
                : console,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: ui.muted),
          ),
        ),
      ],
    );
  }

  /// The muted line under the meta row: the fetch status (only where there is
  /// one to report) then the file size. Cleaning only, like the list tile's.
  String? _subline(UiTokens ui) {
    if (gamingMode) return null;
    final size = rom.fileSizeLabel;
    final status = romStatusText(rom);
    final parts = [?status, ?size];
    return parts.isEmpty ? null : parts.join(CommonStrings.dotSepWide);
  }

  Color _sublineColor(UiTokens ui) =>
      rom.status == RomStatus.error ? ui.warning : ui.muted;

  Widget _selectionDot(UiTokens ui) => IgnorePointer(
    child: Container(
      // Same colors as the list tile's selection dot.
      decoration: BoxDecoration(
        color: isSelected ? ui.accent : ui.text.withValues(alpha: 0.5),
        shape: BoxShape.circle,
      ),
      child: Icon(
        isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
        color: Colors.white,
        size: 22,
      ),
    ),
  );

  // No achBadge here: GameMetaRow already shows the count as `earned/total`,
  // and the height-capped meta row would clip a trailing "N ACH" chip anyway.
  List<Widget> _chips(UiTokens ui) => [
    ?hotBadge(rom),
    ?noAchBadge(rom),
    ...tagBadges(rom.fileName),
  ];
}
