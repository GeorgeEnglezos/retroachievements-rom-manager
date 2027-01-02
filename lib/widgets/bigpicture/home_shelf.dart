import 'package:material_ui/material_ui.dart';

import '../../models/rom_result.dart';
import '../../services/game_art.dart' show GamePicture;
import '../../services/play_view.dart' show listingTitle;
import '../../services/playlist_store.dart';
import '../../theme/ui_tokens.dart';
import '../rom_actions.dart';
import '../rom_thumb.dart';
import '../ui/marquee_text.dart';
import '../ui/ui_focusable.dart';
import '../ui/ui_progress_bar.dart';
import '../ui/ui_section_title.dart';
import '../../strings.dart';

/// One of Home's rows: a section title, then [HomeTile]s. On the desktop as
/// many as fit the width, and the rest of the bucket simply isn't shown;
/// [scrolls] (phones) slides them sideways instead, out to the screen edge. Renders nothing when [games] is empty.
class HomeShelf extends StatelessWidget {

  /// Null where the page draws it.
  final String? title;
  final List<RomResult> games;
  final PlaylistStore store;
  final void Function(RomResult rom) onOpen;
  final bool scrolls;

  /// The game count of Home's shortest row. Every row shows that many, so the
  /// columns line up and all rows end flush (see [columnsFor]).
  final int? shortestRow;

  const HomeShelf({
    super.key,
    required this.title,
    required this.games,
    required this.store,
    required this.onOpen,
    this.scrolls = false,
    this.shortestRow,
  });

  static const double gap = 16;

  // Tiles grow at most to this; past it a short row leaves its end empty.
  static const double _maxTile = 140;

  /// How many tiles of [tile] width fit [width], at least one.
  static int tilesFor(double width, [double tile = HomeTile.naturalSize]) =>
      ((width + gap) / (tile + gap)).floor().clamp(1, 1 << 30);

  /// The columns every row shares: as many as the [shortest] row has games,
  /// within what the smallest and largest tile allow.
  static int columnsFor(double width, int shortest) =>
      shortest.clamp(tilesFor(width, _maxTile), tilesFor(width));

  @override
  Widget build(BuildContext context) {
    if (games.isEmpty) return const SizedBox.shrink();
    if (scrolls) return _scrolling(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) ...[
          UiSectionTitle(title),
          const SizedBox(height: 10),
        ],
        LayoutBuilder(
          builder: (context, c) {
            final columns =
                columnsFor(c.maxWidth, shortestRow ?? games.length);
            final shown = games.take(columns).toList();
            // Tiles stretch to end flush with the row (board Y-01).
            final size = (c.maxWidth - gap * (columns - 1)) / columns;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < shown.length; i++) ...[
                  if (i > 0) const SizedBox(width: gap),
                  HomeTile(
                    rom: shown[i],
                    size: size,
                    store: store,
                    onOpen: () => onOpen(shown[i]),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _scrolling(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title case final title?) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: UiSectionTitle(title),
        ),
        const SizedBox(height: 10),
      ],
      SizedBox(
        height: HomeTile.naturalSize + HomeTile.under(context),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: games.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, i) => HomeTile(
            rom: games[i],
            store: store,
            onOpen: () => onOpen(games[i]),
          ),
        ),
      ),
    ],
  );
}

/// A [size] wide Home tile (104 unless its row stretches it): the RA icon (a trophy on a mastered set), the name, the
/// console and a mini achievement bar with its count. Hover or focus shows the
/// game-actions button; right-click and long-press open the same menu.
class HomeTile extends StatelessWidget {
  final RomResult rom;
  final PlaylistStore store;
  final VoidCallback onOpen;
  final double size;

  /// The type of picture to show where the game has one.
  final GamePicture? picture;

  /// Stands under the name instead of the system.
  final String? line;

  const HomeTile({
    super.key,
    required this.rom,
    required this.store,
    required this.onOpen,
    this.size = HomeTile.naturalSize,
    this.picture,
    this.line,
  });

  static const double naturalSize = 104;

  /// How tall what stands under the art is: the fixed gaps and the bar, and
  /// the two lines of text, each a whole number of pixels tall.
  static double under(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return 28 + text.scale(17).ceilToDouble() + text.scale(16).ceilToDouble();
  }

  void _menu(BuildContext context, Offset at) =>
      RomActions(rom: rom, store: store).showContextMenu(context, at);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final total = rom.achievementCount ?? 0;
    final earned = rom.earnedAchievements ?? 0;
    final mastered = total > 0 && earned >= total;
    return UiFocusable(
      onPressed: onOpen,
      borderRadius: ui.roundSm,
      flourish: FocusFlourish.none,
      showShadow: false,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        onSecondaryTapDown: (d) => _menu(context, d.globalPosition),
        onLongPressStart: (d) => _menu(context, d.globalPosition),
        child: SizedBox(
          width: size,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: size,
                height: size,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: ui.roundSm,
                        child: ColoredBox(
                          color: ui.surfaceAlt,
                          child: RomThumb(
                              rom: rom, size: null, picture: picture),
                        ),
                      ),
                    ),
                    if (mastered)
                      Positioned(
                        top: 4,
                        left: 4,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                              color: ui.accentGames,
                              borderRadius: ui.roundSm),
                          child: Icon(Icons.emoji_events,
                              size: 15, color: ui.background),
                        ),
                      ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Builder(
                        builder: (context) => UiFocusable.litOf(context)
                            ? _TileMenuButton(onPressed: () {
                                final box =
                                    context.findRenderObject() as RenderBox;
                                _menu(
                                    context,
                                    box.localToGlobal(
                                        box.size.bottomLeft(Offset.zero)));
                              })
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              MarqueeText(listingTitle(rom.gameTitle, rom.fileName),
                  style: ui.body.copyWith(
                      fontSize: 13, height: 17 / 13, fontWeight: FontWeight.w500)),
              const SizedBox(height: 1),
              Text(line ?? rom.consoleName ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.body.copyWith(
                      fontSize: 12, height: 16 / 12, color: ui.muted)),
              if (total > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: SizedBox(
                    height: 16,
                    child: UiProgressBar.count(
                      earned: earned,
                      total: total,
                      // A small icon on Home has room for the bar only.
                      count: size < naturalSize &&
                              size < MediaQuery.textScalerOf(context).scale(64)
                          ? null
                          : CommonStrings.fraction(earned, total),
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

class _TileMenuButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _TileMenuButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: HomeStrings.gameActionsTooltip,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(color: ui.primary, borderRadius: ui.roundMd),
          child: Icon(Icons.more_horiz, size: 16, color: ui.onPrimary),
        ),
      ),
    );
  }
}
