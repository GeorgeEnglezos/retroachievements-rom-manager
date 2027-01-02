import 'package:material_ui/material_ui.dart';

import '../models/folder_stats.dart' show compactCount, formatBytes;
import '../services/home_dashboard.dart';
import '../theme/ui_tokens.dart';
import '../strings.dart';

/// The Home dashboard's at-a-glance counts. On a wide window the tiles size to
/// their content and wrap; on a phone ([narrow]) they lock to two equal columns
/// so the strip reads as a grid instead of a ragged flow.
class DashboardStatStrip extends StatelessWidget {
  final DashboardStats stats;
  final bool narrow;

  /// Landscape phone: one horizontal row that scrolls sideways, instead of a
  /// grid that wraps onto a second line the short screen can't spare.
  final bool landscape;

  const DashboardStatStrip({
    super.key,
    required this.stats,
    this.narrow = false,
    this.landscape = false,
  });

  static const _gap = 14.0;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final tiles = <({String value, String label, Color? color})>[
      (value: '${stats.totalGames}', label: HomeStrings.statGames, color: null),
      (value: '${stats.mastered}', label: HomeStrings.statMastered, color: ui.accentGames),
      (
        value: compactCount(stats.achievementsEarned),
        label: HomeStrings.statAchievements,
        color: null
      ),
      (
        value: formatBytes(stats.totalSizeBytes),
        label: HomeStrings.statLibrarySize,
        color: null
      ),
      (value: '${stats.systems}', label: HomeStrings.statSystems, color: null),
    ];

    if (landscape) {
      // One scrolling row of content-sized pills; never a second line.
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(width: _gap),
                DashboardStatTile(
                    value: tiles[i].value,
                    label: tiles[i].label,
                    color: tiles[i].color),
              ],
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(top: narrow ? 16 : 20),
      child: LayoutBuilder(builder: (context, c) {
        // Two columns on a phone, and the odd tile out spans the full row so
        // the block ends square instead of half-empty.
        final half = (c.maxWidth - _gap) / 2;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (var i = 0; i < tiles.length; i++)
              DashboardStatTile(
                value: tiles[i].value,
                label: tiles[i].label,
                color: tiles[i].color,
                width: !narrow
                    ? null
                    : (i == tiles.length - 1 && tiles.length.isOdd
                        ? c.maxWidth
                        : half),
              ),
          ],
        );
      }),
    );
  }
}

/// One count in [DashboardStatStrip]. A null [width] sizes to content.
class DashboardStatTile extends StatelessWidget {
  final String value;
  final String label;
  final Color? color;
  final double? width;

  /// A larger number, for Home's own section.
  final bool large;

  const DashboardStatTile({
    super.key,
    required this.value,
    required this.label,
    this.color,
    this.width,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      width: width,
      constraints:
          width == null ? const BoxConstraints(minWidth: 150) : null,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: ui.surface,
        borderRadius: ui.roundLg,
        border: Border.all(
          color: color != null
              ? Color.alphaBlend(color!.withValues(alpha: 0.4), ui.border)
              : ui.border,
          width: ui.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui.display.copyWith(fontSize: large ? 34 : 26, color: color ?? ui.text)),
          const SizedBox(height: 2),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: ui.muted)),
        ],
      ),
    );
  }
}
