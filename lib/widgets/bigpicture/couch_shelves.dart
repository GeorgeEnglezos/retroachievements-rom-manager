import 'package:flutter/material.dart';

import '../../models/folder_stats.dart' show groupedCount;
import '../../models/rom_result.dart';
import '../../services/couch_rows.dart';
import '../../theme/ui_tokens.dart';
import '../folder_card.dart' show ConsoleLogo, ConsoleLogoPlate;
import '../phone_header.dart' show PhoneGroupTitle;
import '../rom_thumb.dart';
import '../ui/console_card.dart';
import '../ui/ui_card.dart';
import '../ui/ui_focusable.dart';
import '../../strings.dart';

// The right panel lists a system's hottest few; the rest aren't worth a longer
// scroll for a "what to play next" glance.
const int _maxGames = 20;

// _selected sentinel for the "All consoles" tile (the overall top list).
const int _overallIndex = -1;

/// The Play next tab: a grid of console folders (plus an "All consoles" tile)
/// on the left; activating one (left-click / Enter / controller A) lists its
/// top games on the right. A phone slides the consoles along the top and gives
/// the list the full width. "All consoles" is picked to start with. Games
/// arrive already sorted (see [playNextRows]).
class ConsoleBrowser extends StatefulWidget {
  final List<CouchRow> rows;
  final CouchRow overall;
  final void Function(RomResult rom) onOpen;
  final String emptyMessage;

  const ConsoleBrowser({
    super.key,
    required this.rows,
    required this.overall,
    required this.onOpen,
    this.emptyMessage = HomeStrings.nothingHere,
  });

  @override
  State<ConsoleBrowser> createState() => _ConsoleBrowserState();
}

class _ConsoleBrowserState extends State<ConsoleBrowser> {
  int _selected = _overallIndex;

  @override
  void didUpdateWidget(ConsoleBrowser old) {
    super.didUpdateWidget(old);
    // A reload (deleted game, toggled Owned/All) can shrink the list; fall
    // back to the overall list from a now-out-of-range console.
    if (_selected >= widget.rows.length) _selected = _overallIndex;
  }

  CouchRow get _selectedRow =>
      _selected == _overallIndex ? widget.overall : widget.rows[_selected];

  @override
  Widget build(BuildContext context) {
    if (widget.rows.isEmpty) return CouchEmpty(message: widget.emptyMessage);
    if (!context.hasSideMenuLayout) return _phone();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: 3, child: _grid()),
        Expanded(
          flex: 2,
          child: _GamesPanel(row: _selectedRow, onOpen: widget.onOpen),
        ),
      ],
    );
  }

  // The tiles in order: "All consoles", then one per console.
  int get _tileCount => widget.rows.length + 1;

  _ConsoleTile _tile(int i) {
    final index = i == 0 ? _overallIndex : i - 1;
    final row = i == 0 ? widget.overall : widget.rows[index];
    return _ConsoleTile(
      // Already the Library tile's label (see loadMatchedGames).
      name: row.title,
      consoleId: i == 0 || row.games.isEmpty ? null : row.games.first.consoleId,
      icon: i == 0
          ? Icons.grid_view
          // Games no known console claims sit under a folder glyph.
          : row.title == PlayNextRowStrings.other
              ? Icons.folder_outlined
              : null,
      gameCount: row.games.length,
      selected: _selected == index,
      onSelect: () => setState(() => _selected = index),
    );
  }

  Widget _phone() {
    final ui = context.ui;
    final row = _selectedRow;
    // The name's two lines and the count grow with the system's text size.
    final tileHeight = 68 + MediaQuery.textScalerOf(context).scale(48);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: tileHeight + 16,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              itemCount: _tileCount,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => SizedBox(width: 104, child: _tile(i)),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: PhoneGroupTitle(row.title,
              note: PlayNextStrings.topByPlayers(_maxGames)),
        ),
        SliverList.builder(
          itemCount: row.games.length.clamp(0, _maxGames),
          itemBuilder: (_, i) => _GameRow(
              rank: i + 1, rom: row.games[i], onOpen: widget.onOpen),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          sliver: SliverToBoxAdapter(
            child: Text(
              PlayNextStrings.footnote,
              style: ui.body.copyWith(
                  fontSize: 13, height: 18 / 13, color: ui.muted),
            ),
          ),
        ),
      ],
    );
  }

  Widget _grid() {
    final ui = context.ui;
    return CustomScrollView(
      clipBehavior: Clip.none,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(29, 20, 24, 0),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 140,
              mainAxisExtent: 124,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: _tileCount,
            itemBuilder: (_, i) => _tile(i),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(29, 16, 24, 20),
          sliver: SliverToBoxAdapter(
            child: Text(
              PlayNextStrings.footnote,
              style: ui.body.copyWith(color: ui.muted),
            ),
          ),
        ),
      ],
    );
  }
}

/// One console folder in the grid. Focusable (D-pad/keyboard) and clickable via
/// [ConsoleCard]; the selected one wears a 2px primary edge.
class _ConsoleTile extends StatelessWidget {
  final String name;
  final int? consoleId;
  // When set, shown instead of a console logo (the "All consoles" tile).
  final IconData? icon;
  final int gameCount;
  final bool selected;
  final VoidCallback onSelect;

  const _ConsoleTile({
    required this.name,
    this.consoleId,
    this.icon,
    required this.gameCount,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) =>
      context.hasSideMenuLayout ? _desktop(context) : _phone(context);

  // On the page's own colours: a row of white cards glares on a dark theme.
  Widget _phone(BuildContext context) {
    final ui = context.ui;
    return Semantics(
      selected: selected,
      child: Container(
        foregroundDecoration: selected
            ? BoxDecoration(
                borderRadius: ui.roundLg,
                border: Border.all(color: ui.primary, width: 2),
              )
            : null,
        child: UiCard(
        onTap: onSelect,
        flourish: FocusFlourish.none,
        borderColor: ui.hairline,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 9),
        child: Column(
          children: [
            SizedBox(
              height: 42,
              child: Center(
                child: icon != null
                    ? Icon(icon, size: 28, color: ui.text)
                    : ConsoleLogoPlate(
                        consoleId: consoleId, width: 84, height: 42),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Text(
                name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: ui.body.copyWith(
                    fontSize: 13, height: 16 / 13, fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              PlayNextStrings.gameCount(groupedCount(gameCount), gameCount),
              maxLines: 1,
              style: ui.body.copyWith(
                  fontSize: 12, height: 16 / 12, color: ui.muted),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _desktop(BuildContext context) {
    final ui = context.ui;
    return Container(
      foregroundDecoration: selected
          ? BoxDecoration(
              borderRadius: ui.roundLg,
              border: Border.all(color: ui.primary, width: 2),
            )
          : null,
      child: ConsoleCard(
        onTap: onSelect,
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
        focusScale: uiTilePop,
        child: Builder(
          builder: (context) {
            final ink = context.ui;
            return Column(
              children: [
                SizedBox(
                  height: 44,
                  child: Center(
                    child: icon != null
                        ? Icon(icon, size: 30, color: ink.text)
                        : SizedBox(
                            width: 96,
                            height: 40,
                            child: ConsoleLogo(consoleId: consoleId),
                          ),
                  ),
                ),
                const SizedBox(height: 4),
                // A long name takes what room is left and ellipsizes; the
                // count stays pinned to the bottom edge on every tile.
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: ink.body.copyWith(
                      fontSize: 13,
                      height: 17 / 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  PlayNextStrings.gameCount(groupedCount(gameCount), gameCount),
                  style: ink.body.copyWith(
                    fontSize: 12,
                    height: 16 / 12,
                    color: ink.muted,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The right panel: the selected system's hottest games as a ranked list.
class _GamesPanel extends StatelessWidget {
  final CouchRow row;
  final void Function(RomResult rom) onOpen;

  const _GamesPanel({required this.row, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final count = _maxGames.clamp(0, row.games.length);
    return Container(
      decoration: BoxDecoration(
        color: ui.surface,
        border: Border(left: BorderSide(color: ui.hairline)),
      ),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                row.title,
                style: ui.body.copyWith(
                  fontSize: 18,
                  height: 24 / 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                PlayNextStrings.topByPlayers(_maxGames),
                style: ui.body.copyWith(color: ui.muted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 16),
              clipBehavior: Clip.none,
              itemCount: count,
              itemBuilder: (_, i) =>
                  _GameRow(rank: i + 1, rom: row.games[i], onOpen: onOpen),
            ),
          ),
        ],
      ),
    );
  }
}

/// One ranked game: rank, cover icon, RA title over its console, player count.
class _GameRow extends StatelessWidget {
  final int rank;
  final RomResult rom;
  final void Function(RomResult rom) onOpen;

  const _GameRow({required this.rank, required this.rom, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final players = rom.numPlayersCasual ?? 0;
    final phone = !context.hasSideMenuLayout;
    void open() => onOpen(rom);
    return UiFocusable(
      onPressed: open,
      borderRadius: ui.roundMd,
      flourish: FocusFlourish.none,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: open,
          borderRadius: ui.roundMd,
          child: Container(
            height: phone ? 60 : 56,
            padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 0),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  child: Text(
                    '$rank',
                    textAlign: TextAlign.right,
                    style: ui.mono.copyWith(
                      fontSize: phone ? 13 : null,
                      fontWeight: FontWeight.w700,
                      color: ui.muted,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: RomThumb(
                      rom: rom, size: phone ? 44 : 48, raArt: rom.thumbArt),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rom.gameTitle ?? rom.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (rom.consoleName != null)
                        Text(
                          rom.consoleName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              ui.body.copyWith(fontSize: 13, color: ui.muted),
                        ),
                    ],
                  ),
                ),
                if (players > 0) ...[
                  const SizedBox(width: 12),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: groupedCount(players),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        // A phone stacks the word under the number.
                        TextSpan(text: phone ? '\n' : ' '),
                        TextSpan(
                          text: PlayNextStrings.players,
                          style: TextStyle(
                              fontSize: phone ? 12 : null, color: ui.muted),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.right,
                    style: ui.mono.copyWith(fontSize: phone ? 13 : null),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared centred message for an empty couch tab.
class CouchEmpty extends StatelessWidget {
  final String message;
  const CouchEmpty({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: ui.muted, fontSize: 16),
        ),
      ),
    );
  }
}
