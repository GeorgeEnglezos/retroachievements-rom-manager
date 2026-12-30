import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import '../models/folder_stats.dart' show achievementFraction, kNearMasteryRatio;
import '../models/rom_result.dart';
import '../services/play_view.dart';
import '../services/ra_service.dart' show RaAward;
import '../theme/ui_tokens.dart';
import 'ui/ui_progress_bar.dart';

/// Achievement progress bar + label, shared by tiles and the detail dialog.
/// Only meaningful when [hasProgress] is true.
class RomProgress extends StatelessWidget {
  final RomResult rom;
  final double barHeight;
  final double labelSize;
  final FontWeight labelWeight;

  /// Puts the label beside the bar instead of under it, so a list row spends
  /// one line on progress rather than two.
  final bool inline;

  /// Overrides the award-derived bar/label colour. Favorite rows pass
  /// ui.favoriteInk so the bar reads against the favorite fill like the row's
  /// other labels, instead of an award hue that clashes with it.
  final Color? colorOverride;

  const RomProgress({
    super.key,
    required this.rom,
    this.barHeight = 6,
    this.labelSize = 9,
    this.labelWeight = FontWeight.w500,
    this.inline = false,
    this.colorOverride,
  });

  /// True when the ROM has a known achievement total to show progress against.
  static bool hasProgress(RomResult rom) {
    final total = rom.achievementCount;
    return rom.earnedAchievements != null && total != null && total > 0;
  }

  /// A short, actionable mastery line, or null when there's nothing useful to
  /// say (no progress data, or set not started). Turns the bar into a decision
  /// surface: how close mastery is and how many are left.
  static String? masteryHint(RomResult rom) {
    if (!hasProgress(rom)) return null;
    final earned = rom.earnedAchievements!;
    final total = rom.achievementCount!;
    if (earned >= total) {
      // RA "completed" is all-achievements softcore, distinct from a hardcore
      // mastery; don't call it mastered.
      return rom.highestAward == RaAward.completed
          ? GameStrings.completedSet
          : GameStrings.masteredSet;
    }
    if (earned == 0) return null;
    final remaining = total - earned;
    if (achievementFraction(earned, total) >= kNearMasteryRatio) {
      return GameStrings.closeToMastery(remaining);
    }
    return GameStrings.achievementsToGo(remaining);
  }

  /// The progress label and colour.
  /// The RA award is authoritative when present: it distinguishes a hardcore
  /// mastery from a softcore completion, and marks "beaten" (game finished but
  /// not every achievement earned). Falls back to the count when absent.
  static (String, Color) _labelAndColor(RomResult rom, UiTokens ui) {
    final earned = rom.earnedAchievements ?? 0;
    final total = rom.achievementCount ?? 0;
    return switch (rom.highestAward ?? RaAward.none) {
      RaAward.mastered => (GameStrings.mastered, ui.warning),
      RaAward.completed => (GameStrings.completed, ui.warning),
      RaAward.beatenHardcore ||
      RaAward.beatenSoftcore => (GameStrings.beaten, ui.accentGames),
      RaAward.none when total > 0 && earned >= total =>
        (GameStrings.mastered, ui.warning),
      RaAward.none when earned == 0 => (GameStrings.notStarted, ui.muted),
      RaAward.none => (GameStrings.progressCount(earned, total), ui.supported),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final (label, color) = _labelAndColor(rom, ui);

    final barColor = colorOverride ?? color;
    final bar = UiProgressBar.count(
      earned: rom.earnedAchievements ?? 0,
      total: rom.achievementCount ?? 0,
      height: barHeight,
      color: barColor,
      // On a favorite fill the palette trough vanishes; a faint wash of the ink
      // keeps the track visible.
      trough: colorOverride?.withValues(alpha: 0.25),
    );
    final text = Text(label,
        style: TextStyle(
            fontSize: labelSize, color: barColor, fontWeight: labelWeight));

    if (inline) {
      return Row(
        children: [
          Expanded(child: bar),
          const SizedBox(width: 10),
          text,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: double.infinity, child: bar),
        const SizedBox(height: 3),
        text,
      ],
    );
  }
}

/// The listing's mini bar: a segmented bar of the set and the `earned/total`
/// count beside it (grey before the first unlock), as every game tile and row
/// draws it. Empty when the game has no set or play mode hides the count.
class RomMiniBar extends StatelessWidget {
  final RomResult rom;

  /// False keeps just the count (a phone row has no room for the bar).
  final bool showBar;

  /// Fixed width for the count, right aligned, so the bars of a list line up.
  final double? countWidth;

  /// Bar and count ink override (a favorite row's favoriteInk).
  final Color? color;

  final double countSize;

  const RomMiniBar({
    super.key,
    required this.rom,
    this.showBar = true,
    this.countWidth,
    this.color,
    this.countSize = 12,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final total = rom.achievementCount ?? 0;
    if (total <= 0 || rom.wrongVersion || !playView.achievementCount) {
      return const SizedBox.shrink();
    }
    final earned = rom.earnedAchievements ?? 0;
    final phone = !context.hasSideMenuLayout;
    final count = Text(
      CommonStrings.fraction(earned, total),
      maxLines: 1,
      textAlign: TextAlign.right,
      style: ui.mono.copyWith(
        fontSize: countSize,
        height: 16 / countSize,
        fontWeight: FontWeight.w700,
        color: color ?? (earned == 0 && !phone ? ui.muted : ui.text),
      ),
    );
    final counter = countWidth == null
        ? count
        : SizedBox(width: countWidth, child: count);
    if (!showBar) return counter;
    final gap = phone ? 6.0 : 8.0;
    Widget row(Widget counter) => Row(
      children: [
        Expanded(
          child: UiProgressBar.count(
            earned: earned,
            total: total,
            height: 10,
            color: color,
          ),
        ),
        SizedBox(width: gap),
        counter,
      ],
    );
    if (!phone) return row(counter);
    // On a small cover with large text the count shrinks to leave the bar a
    // few pixels.
    return LayoutBuilder(
      builder: (context, box) => row(
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.max(0, box.maxWidth - gap - 8),
          ),
          child: FittedBox(fit: BoxFit.scaleDown, child: counter),
        ),
      ),
    );
  }
}
