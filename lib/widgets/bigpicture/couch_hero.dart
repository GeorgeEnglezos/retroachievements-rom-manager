import 'package:material_ui/material_ui.dart';

import '../../models/folder_stats.dart' show groupedCount;
import '../../models/rom_result.dart';
import '../../services/game_art.dart';
import '../../services/scraper/scraped_store.dart';
import '../../theme/ui_tokens.dart';
import '../positioned_menu.dart';
import '../rom_thumb.dart';
import '../ui/ui_button.dart';
import '../ui/marquee_text.dart';
import '../ui/ui_focusable.dart';
import '../ui/ui_progress_bar.dart';
import '../ui/ui_section_title.dart';
import '../../strings.dart';

/// One of Home's two featured games under its section [title]: the in-game
/// screenshot behind a dark left-to-right fade, the name, console and player
/// count, the achievement bar with its count, then Play and Details, with the
/// three-dot menu (not interested) in the card's top right corner.
/// Right-click or long-press opens the same menu.
class CouchHero extends StatelessWidget {
  final RomResult rom;
  final String title;
  final VoidCallback onPlay;
  final VoidCallback onDetails;
  // Dismiss this game so the next candidate takes its place here.
  final VoidCallback onIgnore;

  const CouchHero({
    super.key,
    required this.rom,
    required this.title,
    required this.onPlay,
    required this.onDetails,
    required this.onIgnore,
  });

  // The drawn text column: everything readable sits in the faded left part.
  // 330 on the board's 1440 window, growing with a wider card up to 480 so a
  // long name isn't cut while half the card stands empty.
  static double textWidthFor(double cardInner) =>
      (cardInner * 0.6).clamp(330.0, 480.0);

  // What the name leaves free on the right for the corner menu button: its
  // 32px plus the gap beside it.
  static const double _menuRoom = 36;

  Future<void> _showMenu(BuildContext context, Offset position) async {
    final choice = await showPositionedMenu<String>(context, position, const [
      PopupMenuItem(
        value: 'ignore',
        child: UiFocusZoom(child: Text(HomeStrings.notInterested)),
      ),
    ]);
    if (choice != 'ignore' || !context.mounted) return;
    onIgnore();
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final name = gameDisplayName(rom.gameTitle, rom.fileName);
    final total = rom.achievementCount ?? 0;
    final earned = rom.earnedAchievements ?? 0;
    final players = rom.numPlayersCasual ?? 0;
    final meta = [
      ?rom.consoleName,
      if (players > 0) HomeStrings.players(groupedCount(players)),
    ].join(CommonStrings.listSep);
    final content = LayoutBuilder(builder: (context, c) {
      final textWidth = textWidthFor(c.maxWidth);
      final nameStyle = ui.body.copyWith(
          fontSize: 24,
          height: 30 / 24,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.24,
          color: kOnScrim);
      return SizedBox(
        height: 164,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Room on the right for the menu button in the card's corner; a
            // longer name may run past the text column up to it.
            Padding(
              padding: const EdgeInsets.only(right: _menuRoom),
              child: GestureDetector(
                onTap: onDetails,
                child: MarqueeText(name, style: nameStyle),
              ),
            ),
            if (meta.isNotEmpty)
              Text(meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.body.copyWith(color: kOnScrimMuted)),
            const Spacer(),
            if (total > 0)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: textWidth),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: UiProgressBar.count(
                          earned: earned,
                          total: total,
                          height: 16,
                          color: ui.progress,
                          trough: kOnScrim.withValues(alpha: 0.25),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text.rich(
                        TextSpan(
                          text: '$earned',
                          children: [
                            TextSpan(
                              text: '/$total',
                              style: TextStyle(
                                  color: kOnScrimMuted,
                                  fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                        style: ui.mono.copyWith(
                            fontSize: 22,
                            height: 26 / 22,
                            fontWeight: FontWeight.w700,
                            color: kOnScrim),
                      ),
                    ],
                  ),
                ),
              ),
            Row(
              children: [
                _PlayButton(onPressed: onPlay),
                const SizedBox(width: 8),
                UiButton(
                    label: HomeStrings.details,
                    height: 36,
                    onPressed: onDetails),
              ],
            ),
          ],
        ),
      );
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiSectionTitle(title),
        const SizedBox(height: 10),
        // No zoom: it only tells the name to roll while the card is hovered or
        // one of its buttons has the focus.
        UiFocusZoom(
          scale: 1,
          child: GestureDetector(
            onSecondaryTapDown: (d) => _showMenu(context, d.globalPosition),
            onLongPressStart: (d) => _showMenu(context, d.globalPosition),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: kScrim,
                border: Border.all(color: ui.hairline),
                borderRadius: ui.roundLg,
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ListenableBuilder(
                      listenable: gamePictureChanges,
                      builder: (_, _) => ArtImage(
                        sources: wideArt(
                          rom,
                          ScrapedStore.instance.get(rom.filePath),
                          gameArtListenable.value,
                        ),
                        size: null,
                        decodeWidth: 1200,
                        fitOf: (_) => BoxFit.cover,
                        fallback: const SizedBox.shrink(),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            kScrim,
                            kScrim,
                            kScrim.withValues(alpha: 0.5),
                            kScrim.withValues(alpha: 0.18),
                          ],
                          stops: const [0, 0.45, 0.78, 1],
                        ),
                      ),
                    ),
                  ),
                  Padding(padding: const EdgeInsets.all(18), child: content),
                  // Level with the name's first line, the same inset as the
                  // padding's top, so it sits in the corner.
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Builder(
                      builder: (context) => _MoreButton(
                        onPressed: () {
                          final box = context.findRenderObject() as RenderBox;
                          _showMenu(context,
                              box.localToGlobal(box.size.bottomLeft(Offset.zero)));
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The light Play button that sits on the dark fade.
class _PlayButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _PlayButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiFocusable(
      onPressed: onPressed,
      borderRadius: ui.roundMd,
      flourish: FocusFlourish.none,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(color: kOnScrim, borderRadius: ui.roundMd),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.play_arrow, size: 16, color: kScrim),
              const SizedBox(width: 8),
              Text(HomeStrings.play,
                  style: ui.labelCaps.copyWith(fontSize: 14, color: kScrim)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The 32px three-dot button at the end of the name line.
class _MoreButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _MoreButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: HomeStrings.moreTooltip,
      child: UiFocusable(
        onPressed: onPressed,
        borderRadius: ui.roundMd,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          onTap: onPressed,
          child: Container(
            width: 32,
            height: 32,
            decoration:
                BoxDecoration(color: ui.primary, borderRadius: ui.roundMd),
            child: Icon(Icons.more_horiz, size: 18, color: ui.onPrimary),
          ),
        ),
      ),
    );
  }
}
