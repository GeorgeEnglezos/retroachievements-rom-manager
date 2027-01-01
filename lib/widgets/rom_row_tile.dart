import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/rom_result.dart';
import '../models/rom_row.dart';
import '../services/disc_formats.dart';
import '../services/member_key.dart';
import '../services/app_mode.dart';
import '../services/play_view.dart';
import '../services/playlist_store.dart';
import '../services/rom_name.dart';
import '../services/rom_tap.dart';
import '../theme/ui_tokens.dart';
import 'game_detail_dialog.dart';
import 'ui/marquee_text.dart';
import 'ui/ui_focusable.dart';
import 'rom_actions.dart';
import 'rom_badges.dart';
import 'ui/ui_checkbox.dart';
import 'rom_progress.dart';
import 'rom_thumb.dart';
import 'row_display.dart';
import '../strings.dart';

/// The column sizes line up in, on every Storage row and the total above them.
double storageSizeWidth(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(context.hasSideMenuLayout ? 84 : 72);

/// A single list-row tile that renders any [RomRow], gating each visual element
/// on the [RowDisplay] preset. Decoupled from [RomResult] (it reads a
/// [RomRow]) so the storage screen can reuse the same tile.
///
/// A game row is one flat 52px line: the select box, the 40px icon, the name
/// with its tags over the file name, the size, the segmented bar with its
/// count, and the "..." game menu. Storage rows are 44px with their share of
/// the level as a bar behind them. On a phone a game row is 64px with the tags
/// and the file name on one line, and a long press starts the selection.
class RomRowTile extends StatelessWidget {
  /// Side of a game row's icon.
  static const _rowArt = 40.0;

  final RomRow row;
  final RowDisplay display;
  final PlaylistStore store;
  final bool isSelected;
  final bool isSelectMode;
  final void Function({required bool isShift})? onSelectToggle;
  final void Function(String action)? onSelectionAction;
  final VoidCallback? onDeleted;
  final VoidCallback? onExcluded;
  final VoidCallback? onPlaylistChanged;
  final VoidCallback? onFetch;
  final VoidCallback? onDismissDuplicate;
  final Color? groupColor;

  /// Drawn in the thumbnail slot instead of the row's own art. Storage rows use
  /// it for the console logo / matched-game icon they resolve themselves.
  final Widget? leading;

  const RomRowTile({
    super.key,
    required this.row,
    required this.display,
    required this.store,
    this.leading,
    this.isSelected = false,
    this.isSelectMode = false,
    this.onSelectToggle,
    this.onSelectionAction,
    this.onDeleted,
    this.onExcluded,
    this.onPlaylistChanged,
    this.onFetch,
    this.onDismissDuplicate,
    this.groupColor,
  });

  RomActions get _actions => RomActions(
    rom: row.rom!,
    store: store,
    onDeleted: onDeleted,
    onExcluded: onExcluded,
    onPlaylistChanged: onPlaylistChanged,
    onFetch: onFetch,
    onDismissDuplicate: onDismissDuplicate,
    isSelected: isSelected,
    onSelectionAction: onSelectionAction,
    groupPaths: row.groupPaths,
    onDetail: row.groupPaths == null ? null : row.onTap,
  );

  @override
  Widget build(BuildContext context) =>
      display.isStorage ? _storageCard(context) : _gameRow(context);

  bool get _isFavorite =>
      row.rom != null &&
      store.isFavorite(
        memberKeyFor(
          gameId: row.rom!.gameId,
          version: row.rom!.version,
          filePath: row.rom!.filePath,
        ),
      );

  Widget _withMenu(BuildContext context, Widget body) {
    if (row.rom == null) return body;
    final actions = _actions;
    // On a phone a long press selects; the menu is on the "..." button.
    final select = context.hasSideMenuLayout ? null : onSelectToggle;
    return GestureDetector(
      onSecondaryTapDown: (d) =>
          actions.showContextMenu(context, d.globalPosition),
      onLongPress: select == null ? null : () => select(isShift: false),
      onLongPressStart: select != null
          ? null
          : (d) => actions.showContextMenu(context, d.globalPosition),
      child: body,
    );
  }

  /// Below this a game row has no room for the size and the bar.
  static const _compactRowWidth = 560.0;

  Widget _gameRow(BuildContext context) {
    final ui = context.ui;
    final phone = !context.hasSideMenuLayout;
    final rom = row.rom;
    final isFavorite = _isFavorite;
    // Favorite rows are accent-filled, so their labels flip to ui.favoriteInk
    // (the ground colour) to read against the fill.
    final fg = isFavorite ? ui.favoriteInk : null;
    final chips = phone ? const <Widget>[] : _chips(ui);
    final title = MarqueeText(
      phone && rom != null ? phoneTitle(row.title, rom.fileName) : row.title,
      style: ui.body.copyWith(
        fontWeight: FontWeight.w600,
        height: 18 / 14,
        color: fg,
      ),
    );
    final select = phone && !isSelectMode ? null : onSelectToggle;
    // A narrow row (a phone, or a desktop list squeezed by the menu and the
    // filter panel) drops the size and the bar; the count stays.
    final body = LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < _compactRowWidth;
        final gap = phone ? 12.0 : 14.0;
        final sizeLabel = gamingMode || compact ? null : row.sizeLabel;
        // The row doesn't zoom (it would spill past the list's card), so a
        // focused or hovered row takes the raised fill instead.
        final lit = UiFocusable.litOf(context);
        return Container(
          constraints: BoxConstraints(minHeight: phone ? 64 : 52),
          padding: phone
              ? const EdgeInsets.fromLTRB(16, 8, 4, 8)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          // Never null: a Container without a colour drops its ColoredBox, so
          // lighting the row would rebuild everything in it, mid-click included.
          color: isSelected
              ? ui.surfaceAlt
              : isFavorite
              ? ui.favoriteFill
              : lit
              ? ui.surfaceAlt
              : Colors.transparent,
          child: Row(
            children: [
              if (select != null) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      select(isShift: HardwareKeyboard.instance.isShiftPressed),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: UiCheckbox(checked: isSelected),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              _buildLeading(ui, size: phone ? 44 : _rowArt, showDot: false),
              SizedBox(width: gap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Chips ride beside the title; a long name pushes them to the
                    // next run instead of overflowing.
                    if (chips.isEmpty)
                      title
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [title, ...chips],
                      ),
                    if (phone) ?_phoneLine(ui, fg) else ?_secondLine(ui, fg),
                  ],
                ),
              ),
              if (row.scoreLabel != null) ...[
                SizedBox(width: gap),
                Text(
                  row.scoreLabel!,
                  style: ui.mono.copyWith(fontSize: 13, color: fg),
                ),
              ],
              if (sizeLabel != null) ...[
                SizedBox(width: gap),
                SizedBox(
                  width: 80,
                  child: Text(
                    sizeLabel,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    style: ui.body.copyWith(color: fg ?? ui.muted),
                  ),
                ),
              ],
              if (rom != null && rom.wrongVersion) ...[
                if ((rom.achievementCount ?? 0) > 0 &&
                    playView.achievementCount) ...[
                  SizedBox(width: gap),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.35),
                    child: Text(
                      RomVersionStrings.achievements(rom.achievementCount!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body.copyWith(
                        fontSize: 13,
                        height: 18 / 13,
                        color: fg ?? ui.muted,
                      ),
                    ),
                  ),
                ],
              ] else if (rom != null && phone && compact) ...[
                SizedBox(width: gap),
                if (rom.status == RomStatus.notFetched && !gamingMode)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.35),
                    child: Text(
                      romStatusText(rom)!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body.copyWith(
                        fontSize: 13,
                        height: 18 / 13,
                        color: fg ?? ui.muted,
                      ),
                    ),
                  )
                else
                  RomMiniBar(
                    rom: rom,
                    showBar: false,
                    countSize: 13,
                    color: fg,
                  ),
              ] else if (rom != null) ...[
                SizedBox(width: gap),
                SizedBox(
                  width: compact ? 48 : 190,
                  child: RomMiniBar(
                    rom: rom,
                    showBar: !compact,
                    countWidth: phone
                        ? MediaQuery.textScalerOf(context).scale(48)
                        : 48,
                    color: fg,
                  ),
                ),
              ],
              if (rom != null) ...[
                SizedBox(width: phone ? gap : 8),
                RomMoreButton(
                  onOpen: (pos) => _actions.showContextMenu(context, pos),
                ),
              ],
            ],
          ),
        );
      },
    );
    return _withMenu(
      context,
      UiFocusable(
        onPressed: () => _onTap(context),
        borderRadius: BorderRadius.zero,
        focusScale: 1,
        flourish: FocusFlourish.none,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(onTap: () => _onTap(context), child: body),
        ),
      ),
    );
  }

  /// The phone row's one line under the name: the tags that fit whole, then
  /// the file name (or why the game isn't matched) in what is left.
  Widget? _phoneLine(UiTokens ui, Color? fg) {
    final rom = row.rom;
    if (rom == null) return _secondLine(ui, fg);
    // "Not fetched" stands where the count would, so the line keeps the name.
    final Widget? text;
    if (!rom.wrongVersion &&
        (rom.status == RomStatus.supported ||
            rom.isLocalOnly ||
            rom.status == RomStatus.notFetched)) {
      text = gamingMode || rom.fileName == phoneTitle(row.title, rom.fileName)
          ? null
          : _greyLine(ui, rom.fileName, fg);
    } else {
      text = _secondLine(ui, fg);
    }
    final badges = [
      ?offlineBadge(rom, ui),
      ?hotBadge(rom),
      ?discBadge(row.discCount, ui, path: rom.filePath),
      if (display.showDupBadge) ?dupBadge(rom, ui),
      ?noAchBadge(rom),
      ...phoneTagBadges(rom.fileName, ui),
    ];
    if (badges.isEmpty) return text;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: LayoutBuilder(
        builder: (context, box) => SizedBox(
          height: math.max(
            18,
            MediaQuery.textScalerOf(context).scale(11) * 14 / 11 + 4,
          ),
          child: Row(
            children: [
              // One line high: a tag with no room wraps out of sight instead
              // of being cut.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth),
                // Their tooltips open on a long press, which selects here.
                child: IgnorePointer(
                  child: Wrap(
                    clipBehavior: Clip.hardEdge,
                    spacing: 6,
                    runSpacing: 6,
                    children: badges,
                  ),
                ),
              ),
              if (text != null)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: text,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _greyLine(UiTokens ui, String text, Color? fg, {bool warn = false}) =>
      Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ui.body.copyWith(
          fontSize: 13,
          height: 17 / 13,
          color: fg ?? (warn ? ui.warning : ui.muted),
        ),
      );

  /// The grey line under the name: the file name, or for a game that isn't
  /// matched the reason (in the warning colour for an error). Play mode hides
  /// both.
  Widget? _secondLine(UiTokens ui, Color? fg) {
    if (gamingMode) return null;
    final rom = row.rom;
    String? text;
    var warn = false;
    if (rom != null && rom.wrongVersion) {
      return VersionWarning(rom: rom, color: fg);
    }
    if (rom == null) {
      text = row.subtitle;
    } else if (rom.status == RomStatus.supported || rom.isLocalOnly) {
      text = row.subtitle != null && row.subtitle != row.title
          ? row.subtitle
          : null;
    } else {
      text = rom.status != RomStatus.unsupportedFormat
          ? romStatusText(rom)
          : DiscFormats.isNkit(rom.filePath)
          ? FolderStrings.nkitUnsupported
          : FolderStrings.compressedDiscNeedsDolphin;
      warn =
          rom.status == RomStatus.error ||
          rom.status == RomStatus.unsupportedFormat;
    }
    if (text == null || text.isEmpty) return null;
    return _greyLine(ui, text, fg, warn: warn);
  }

  /// A storage row: 44px, the item's share of the level drawn as a bar behind
  /// it, the size in bold, the 56x32 thumbnail, the name (and a grey note
  /// beside it), then a chevron.
  Widget _storageCard(BuildContext context) {
    final ui = context.ui;
    final isFavorite = _isFavorite;
    // Favorite rows are accent-filled, so their labels flip to ui.favoriteInk
    // (the ground colour) to read against the fill.
    final fg = isFavorite ? ui.favoriteInk : null;
    final fill = isSelected
        ? ui.accent.withValues(alpha: 0.12)
        : isFavorite
        ? ui.favoriteFill
        : null;
    final fraction = row.sizeFraction;
    // A matched ROM keeps its meta line under the name; a folder or file row
    // puts its note on the same line.
    final meta = row.rom == null ? null : _buildSubtitle(context, ui, fg);
    final note = row.rom == null ? row.subtitle : null;
    final title = Text(
      row.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: ui.body.copyWith(fontWeight: FontWeight.w600, color: fg),
    );
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
      child: Row(
        children: [
          if (groupColor != null) ...[
            Container(width: 4, height: 32, color: groupColor),
            const SizedBox(width: 8),
          ],
          if (row.sizeLabel != null) ...[
            SizedBox(
              width: storageSizeWidth(context),
              child: Text(
                row.sizeLabel!,
                textAlign: TextAlign.right,
                maxLines: 1,
                style: ui.mono.copyWith(fontWeight: FontWeight.w700, color: fg),
              ),
            ),
            SizedBox(width: context.hasSideMenuLayout ? 14 : 12),
          ],
          _buildLeading(ui, size: 56, height: 32, showDot: true),
          SizedBox(width: context.hasSideMenuLayout ? 14 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(child: title),
                    if (note != null && note.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                            fontSize: 13,
                            color: fg ?? ui.muted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                ?meta,
              ],
            ),
          ),
          if (row.scoreLabel != null) ...[
            const SizedBox(width: 12),
            Text(
              row.scoreLabel!,
              style: ui.mono.copyWith(fontSize: 13, color: fg),
            ),
          ],
          if (row.showChevron) ...[
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, size: 16, color: fg ?? ui.muted),
          ],
        ],
      ),
    );
    final body = Container(
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(color: fill, borderRadius: ui.roundMd),
      child: Stack(
        children: [
          if (fraction != null)
            Positioned.fill(
              top: 3,
              bottom: 3,
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: fraction.clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: ui.surfaceAlt,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ),
          content,
        ],
      ),
    );
    return _withMenu(
      context,
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: UiFocusable(
          onPressed: () => _onTap(context),
          borderRadius: ui.roundMd,
          flourish: FocusFlourish.none,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => _onTap(context),
              borderRadius: ui.roundMd,
              child: body,
            ),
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
    } else if (row.rom == null) {
      // Storage folders and other non-game rows: navigation only.
      row.onTap?.call();
    } else if (row.onTap != null &&
        romTapListenable.value != RomTapAction.play) {
      // A screen-supplied open (search hit, multi-disc group) still wins while
      // clicks open details; on Play the launch takes over.
      row.onTap!();
    } else {
      openRomOnTap(
        context,
        row.rom!,
        store: store,
        onDeleted: onDeleted,
        onPlaylistChanged: onPlaylistChanged,
        onFetch: onFetch,
      );
    }
  }

  /// The thumbnail slot. The storage card marks selection with a dot on it;
  /// a game row has its own check box instead.
  Widget _buildLeading(
    UiTokens ui, {
    required double size,
    double? height,
    required bool showDot,
  }) {
    Widget base;
    final rom = row.rom;
    if (leading != null) {
      base = SizedBox(width: size, height: height ?? size, child: leading);
    } else if (rom == null) {
      base = const SizedBox.shrink();
    } else if (display.isStorage) {
      base = romStatusIcon(rom);
    } else {
      base = ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: RomThumb(rom: rom, size: size, raArt: row.imageIcon),
      );
    }

    if (!isSelectMode || !showDot) return base;
    return SizedBox(
      width: size,
      height: height ?? size,
      child: Stack(
        children: [
          base,
          Positioned(
            bottom: 0,
            right: 0,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  color: isSelected
                      ? ui.accent
                      : ui.text.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isSelected
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: Colors.white,
                  size: 16,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The one mono line under the title. [parts] stay their own Text widgets
  /// rather than one joined string, so each remains findable, and they read as
  /// a single line either way.
  Widget? _metaLine(
    UiTokens ui,
    List<String?> parts, {
    Color? fg,
    Color? firstColor,
  }) {
    final shown = parts.whereType<String>().where((p) => p.isNotEmpty).toList();
    if (shown.isEmpty) return null;
    final style = TextStyle(fontSize: 11, color: fg ?? ui.muted);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) Text(CommonStrings.dotSepWide, style: style),
            Flexible(
              child: Text(
                shown[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: i == 0 && firstColor != null && fg == null
                    ? style.copyWith(color: firstColor)
                    : style,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget? _buildSubtitle(BuildContext context, UiTokens ui, Color? fg) {
    if (row.rom == null) {
      return row.subtitle != null
          ? Text(row.subtitle!, style: TextStyle(color: fg))
          : null;
    }

    final rom = row.rom!;
    // Size lives in the subtitle for ROM rows only; the storage screen draws its
    // own size column, which play mode never touches.
    final sizeLabel = gamingMode ? null : row.sizeLabel;

    // localOnly renders like a supported row minus RA data: filename title,
    // size, no achievements/progress and no "Not fetched" status text.
    if (!rom.wrongVersion &&
        (rom.status == RomStatus.supported || rom.isLocalOnly)) {
      final fileName =
          !gamingMode && row.subtitle != null && row.subtitle != row.title
          ? row.subtitle
          : null;
      // The same earned/total read the grid's GameMetaRow shows, inline in the
      // meta line alongside any progress bar below.
      final total = rom.achievementCount ?? 0;
      final achLabel = playView.achievementCount && total > 0
          ? CommonStrings.fraction(rom.earnedAchievements ?? 0, total)
          : null;
      return _metaLine(ui, [fileName, sizeLabel, achLabel], fg: fg);
    }

    // The row has the width for the fix, not just the diagnosis.
    final statusText = rom.status != RomStatus.unsupportedFormat
        ? romStatusText(rom)
        : DiscFormats.isNkit(rom.filePath)
        ? FolderStrings.nkitUnsupported
        : FolderStrings.compressedDiscNeedsDolphin;
    // Repair hints are no use in play mode, which hides every fix.
    if (statusText == null || gamingMode) return null;
    return _metaLine(
      ui,
      [statusText, sizeLabel],
      fg: fg,
      firstColor:
          rom.status == RomStatus.error ||
              rom.wrongVersion ||
              rom.status == RomStatus.unsupportedFormat
          ? ui.warning
          : null,
    );
  }

  List<Widget> _chips(UiTokens ui) {
    if (row.rom == null) return [];
    final rom = row.rom!;
    return [
      ?offlineBadge(rom, ui),
      ?discBadge(row.discCount, ui, path: rom.filePath),
      if (display.showDupBadge) ?dupBadge(rom, ui),
      ?hotBadge(rom),
      ?noAchBadge(rom),
      ...tagBadges(rom.fileName),
    ];
  }
}
