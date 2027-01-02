import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/folder_stats.dart' show groupedCount;
import '../../models/rom_result.dart';
import '../../models/scraped_game.dart';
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

  /// Null draws the card alone.
  final String? title;
  final VoidCallback onPlay;
  final VoidCallback onDetails;
  // Dismiss this game so the next candidate takes its place here.
  final VoidCallback? onIgnore;

  /// The card's height, its name and bar larger when [big].
  final double height;
  final bool big;

  /// Replaces the console and player line.
  final String? line;

  /// Takes the corner instead of the menu button.
  final Widget? corner;

  /// The achievement bar, and Play and Details.
  final bool showProgress;
  final bool showButtons;

  /// The type of picture behind it where the game has one.
  final GamePicture? picture;

  /// Shows another game in its place. Its button stays when [showButtons] is
  /// off.
  final VoidCallback? onAnother;

  const CouchHero({
    super.key,
    required this.rom,
    required this.title,
    required this.onPlay,
    required this.onDetails,
    this.onIgnore,
    this.height = naturalHeight,
    this.big = false,
    this.line,
    this.corner,
    this.showProgress = true,
    this.showButtons = true,
    this.picture,
    this.onAnother,
  });

  /// 164 of content, 18 of padding around it and the 1px border.
  static const double naturalHeight = 202;

  // The drawn text column: everything readable sits in the faded left part.
  // 330 on the board's 1440 window, growing with a wider card up to 480 so a
  // long name isn't cut while half the card stands empty.
  static double textWidthFor(double cardInner) =>
      (cardInner * 0.6).clamp(330.0, 480.0);

  // What the name leaves free on the right for the corner menu button: its
  // 32px plus the gap beside it.
  static const double _menuRoom = 36;

  List<ArtSource> _typed(ScrapedGame? scraped) => switch (picture) {
        null => const [],
        final type => artOfType(type, rom, scraped),
      };

  /// Whether its picture is a box, an icon or a cut-out shape, which stands
  /// whole on the right: filling the card would show a slice of it.
  bool _stands(ScrapedGame? scraped) =>
      (picture == GamePicture.boxArt ||
          picture == GamePicture.icon ||
          (picture?.whole ?? false)) &&
      _typed(scraped).isNotEmpty;

  Future<void> _showMenu(BuildContext context, Offset position) async {
    if (onIgnore == null) return;
    final choice = await showPositionedMenu<String>(context, position, const [
      PopupMenuItem(
        value: 'ignore',
        child: UiFocusZoom(child: Text(HomeStrings.notInterested)),
      ),
    ]);
    if (choice != 'ignore' || !context.mounted) return;
    onIgnore?.call();
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final name = gameDisplayName(rom.gameTitle, rom.fileName);
    final total = rom.achievementCount ?? 0;
    final earned = rom.earnedAchievements ?? 0;
    final players = rom.numPlayersCasual ?? 0;
    final wide = big && context.hasSideMenuLayout;
    final pad = wide ? 34.0 : 18.0;
    final meta = line ?? [
      ?rom.consoleName,
      if (players > 0) HomeStrings.players(groupedCount(players)),
    ].join(CommonStrings.listSep);
    final whole = _stands(ScrapedStore.instance.get(rom.filePath));
    final content = LayoutBuilder(builder: (context, c) {
      // Everything stays left of a picture that stands on the right.
      final textWidth = whole
          ? math.min(textWidthFor(c.maxWidth), c.maxWidth * 0.6)
          : textWidthFor(c.maxWidth);
      final nameStyle = ui.body.copyWith(
          fontSize: wide ? 40 : 24,
          height: wide ? 48 / 40 : 30 / 24,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.24,
          color: kOnScrim);
      return SizedBox(
        height: height - pad * 2 - 2,
        width: whole ? textWidth : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Room on the right for the menu button in the card's corner; a
            // longer name may run past the text column up to it.
            Padding(
              padding: EdgeInsets.only(
                  right: corner != null ? 130 : onIgnore == null ? 0 : _menuRoom),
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
            if (total > 0 && showProgress)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: textWidth),
                child: Padding(
                  padding: EdgeInsets.only(bottom: showButtons ? 14 : 0),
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
            if (showButtons || onAnother != null)
              // Three buttons and large text can be wider than a phone's
              // card: they shrink before one is cut off.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showButtons) ...[
                    _PlayButton(onPressed: onPlay),
                    const SizedBox(width: 8),
                    UiButton(
                        label: HomeStrings.details,
                        height: 36,
                        onPressed: onDetails),
                  ],
                  // Beside the two others only its icon fits a narrow card.
                  if (onAnother != null && showButtons)
                    const SizedBox(width: 8),
                  if (onAnother != null)
                    showButtons &&
                            (whole ? textWidth : c.maxWidth) <
                                300 +
                                    150 *
                                        MediaQuery.textScalerOf(context)
                                            .scale(1)
                        ? UiButton(
                            icon: Icons.casino_outlined,
                            tooltip: HomeEditStrings.pickAnother,
                            height: 36,
                            onPressed: onAnother)
                        : UiButton(
                            label: HomeEditStrings.pickAnother,
                            icon: Icons.casino_outlined,
                            height: 36,
                            onPressed: onAnother),
                ],
                ),
              ),
          ],
        ),
      );
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) ...[
          UiSectionTitle(title),
          const SizedBox(height: 10),
        ],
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
                      builder: (_, _) {
                        final scraped = ScrapedStore.instance.get(rom.filePath);
                        final typed = _typed(scraped);
                        final whole = _stands(scraped);
                        final art = ArtImage(
                          sources: [
                            ...typed,
                            ...wideArt(rom, scraped, gameArtListenable.value),
                          ],
                          size: null,
                          decodeWidth: 1200,
                          fitOf: (art) => whole && typed.contains(art)
                              ? BoxFit.contain
                              : BoxFit.cover,
                          fallback: const SizedBox.shrink(),
                        );
                        // Clear of the text it needs no fade.
                        if (whole) {
                          return Align(
                            alignment: Alignment.centerRight,
                            child: FractionallySizedBox(
                              widthFactor: 0.4,
                              heightFactor: 1,
                              child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: art),
                            ),
                          );
                        }
                        return DecoratedBox(
                          position: DecorationPosition.foreground,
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
                          child: SizedBox.expand(child: art),
                        );
                      },
                    ),
                  ),
                  Padding(padding: EdgeInsets.all(pad), child: content),
                  // Level with the name's first line, the same inset as the
                  // padding's top, so it sits in the corner.
                  if (corner != null)
                    Positioned(top: 16, right: 16, child: corner!)
                  else if (onIgnore != null)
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
