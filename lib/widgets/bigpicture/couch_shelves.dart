import 'package:flutter/material.dart';

import '../../models/folder_stats.dart' show groupedCount;
import '../../models/rom_result.dart';
import '../../services/couch_rows.dart';
import '../../theme/ui_tokens.dart';
import '../folder_card.dart' show ConsoleLogo;
import '../rom_thumb.dart';
import '../ui/console_card.dart';
import '../ui/ui_focusable.dart';
import '../../strings.dart';

// The right panel lists a system's hottest few; the rest aren't worth a longer
// scroll for a "what to play next" glance.
const int _maxGames = 20;

// _selected sentinel for the "All consoles" tile (the overall top list).
const int _overallIndex = -1;

/// The Play next tab: a grid of console folders (plus an "All consoles" tile)
/// on the left; activating one (left-click / Enter / controller A) lists its
/// top games on the right. "All consoles" is picked to start with. Games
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

  Widget _grid() {
    final ui = context.ui;
    final wide = context.hasSideMenuLayout;
    return CustomScrollView(
      clipBehavior: Clip.none,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(wide ? 29 : 16, 20, wide ? 24 : 16, 0),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 140,
              mainAxisExtent: 124,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            // One extra leading tile: "All consoles".
            itemCount: widget.rows.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) {
                return _ConsoleTile(
                  name: widget.overall.title,
                  icon: Icons.grid_view,
                  gameCount: widget.overall.games.length,
                  selected: _selected == _overallIndex,
                  onSelect: () => setState(() => _selected = _overallIndex),
                );
              }
              final idx = i - 1;
              final row = widget.rows[idx];
              final consoleId = row.games.isEmpty
                  ? null
                  : row.games.first.consoleId;
              return _ConsoleTile(
                // Already the Library tile's label (see loadMatchedGames).
                name: row.title,
                consoleId: consoleId,
                // Games no known console claims sit under a folder glyph.
                icon: row.title == PlayNextRowStrings.other
                    ? Icons.folder_outlined
                    : null,
                gameCount: row.games.length,
                selected: idx == _selected,
                onSelect: () => setState(() => _selected = idx),
              );
            },
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(wide ? 29 : 16, 16, wide ? 24 : 16, 20),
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
  Widget build(BuildContext context) {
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
      padding: context.hasSideMenuLayout
          ? const EdgeInsets.fromLTRB(24, 20, 24, 0)
          : const EdgeInsets.fromLTRB(12, 16, 12, 0),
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
          child: LayoutBuilder(
            builder: (context, box) {
              // A phone's narrow panel drops the rank and puts the players
              // under the console.
              final compact = box.maxWidth < 320;
              return SizedBox(
                height: 56,
                child: Row(
                  children: [
                    if (!compact) ...[
                      SizedBox(
                        width: 20,
                        child: Text(
                          '$rank',
                          textAlign: TextAlign.right,
                          style: ui.mono.copyWith(
                            fontWeight: FontWeight.w700,
                            color: ui.muted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: RomThumb(rom: rom, size: 48, raArt: rom.thumbArt),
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
                            style: ui.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (rom.consoleName != null)
                            Text(
                              rom.consoleName!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.body.copyWith(
                                fontSize: 13,
                                color: ui.muted,
                              ),
                            ),
                          if (compact && players > 0)
                            Text(
                              HomeStrings.players(groupedCount(players)),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.mono.copyWith(
                                fontSize: 12,
                                color: ui.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!compact && players > 0) ...[
                      const SizedBox(width: 12),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: groupedCount(players),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const TextSpan(text: ' '),
                            TextSpan(
                              text: PlayNextStrings.players,
                              style: TextStyle(color: ui.muted),
                            ),
                          ],
                        ),
                        style: ui.mono,
                      ),
                    ],
                  ],
                ),
              );
            },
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
