import 'package:material_ui/material_ui.dart';

import '../models/folder_stats.dart' show groupedCount;
import '../services/achievement_stats.dart';
import '../services/ra_service.dart' show Achievement;
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ra_image.dart';
import 'ui/ui_badge.dart';
import 'ui/ui_button.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_segmented.dart';
import 'ui/ui_sheet.dart';

/// The label for a marked RetroAchievements type, or null for a standard
/// achievement. RA marks the achievements that finish a game as `progression`
/// (steps required) plus a `win_condition` (the finale); earning all of them is
/// what awards the "beaten" badge. `missable` is one a playthrough can put out
/// of reach. Pure and top-level so the set of RA type strings that count stays
/// unit-testable.
String? achievementTypeLabel(String? type) => switch (type) {
  'win_condition' => GameStrings.winCondition,
  'progression' => GameStrings.progression,
  'missable' => GameStrings.missable,
  _ => null,
};

/// How a badge is framed by its type (board Y-03): the win condition in a
/// heavy ink ring, progression grey, missable red, a standard one dashed.
({Color color, double width, bool dashed}) _ring(String? type, UiTokens ui) =>
    switch (type) {
      'win_condition' => (color: ui.text, width: 3, dashed: false),
      'progression' => (color: ui.border, width: 2, dashed: false),
      'missable' => (color: ui.danger, width: 2, dashed: false),
      _ => (color: ui.border, width: 1, dashed: true),
    };

// media.retroachievements.org badge (locked variant when unearned).
String _badgeUrl(Achievement a) =>
    'https://media.retroachievements.org/Badge/'
    '${a.badgeName}${a.isEarned ? '' : '_lock'}.png';

/// The "Achievements" section of the game details: a Grid/List switch, the
/// type legend, the first [kAchievementPreview] (earned first) with a
/// "Show all" for the rest, and the card of the one clicked, which carries how
/// many players earned it. [players] is the game's player count, for the
/// card's percent.
class AchievementPanel extends StatefulWidget {
  final List<Achievement> achievements;
  final int? players;

  /// Can't be earned with this file: a plain list behind padlocks, without the
  /// earned count, the switch and the legend.
  final bool locked;

  const AchievementPanel({
    super.key,
    required this.achievements,
    required this.players,
    this.locked = false,
  });

  @override
  State<AchievementPanel> createState() => _AchievementPanelState();
}

class _AchievementPanelState extends State<AchievementPanel> {
  late bool _list = widget.locked;
  bool _showAll = false;
  Achievement? _selected;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final phone = MediaQuery.sizeOf(context).width < kBreakCompact;
    final all = widget.achievements;
    final preview = previewAchievements(all);
    final shown = _showAll
        ? previewAchievements(all, limit: all.length).shown
        : preview.shown;
    final earned = all.where((a) => a.isEarned).length;
    final note = !_showAll && preview.earnedHidden > 0
        ? GameStrings.earnedShown(preview.earnedShown, earned)
        : GameStrings.earnedOfTotal(earned, all.length);
    final selected = _selected;
    final muted = ui.body.copyWith(color: ui.muted);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.locked) ...[
          Row(
            children: [
              Text(
                GameStrings.achievements,
                style: ui.body.copyWith(
                  fontSize: 18,
                  height: 24 / 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: phone
                    ? const SizedBox()
                    : Text(
                        note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
              ),
              UiSegmented<bool>(
                value: _list,
                onChanged: (v) => setState(() => _list = v),
                segments: const [
                  (value: false, label: GameStrings.grid, icon: null),
                  (value: true, label: GameStrings.list, icon: null),
                ],
              ),
            ],
          ),
          if (phone)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                GameStrings.shownTapOne(shown.length, all.length),
                style: muted.copyWith(fontSize: 13),
              ),
            ),
          SizedBox(height: phone ? 8 : 10),
          const _Legend(),
          SizedBox(height: phone ? 12 : 16),
        ],
        if (_list)
          Column(
            children: [
              for (final a in shown)
                _BadgeRow(
                  achievement: a,
                  locked: widget.locked,
                  onTap: () => _select(a),
                ),
            ],
          )
        else
          LayoutBuilder(
            builder: (context, c) {
              // Whole columns fill the width edge to edge, as on the board.
              // A phone always gets six, sized to fit.
              final tile = phone
                  ? ((c.maxWidth - 5 * 8) / 6).floorToDouble()
                  : AchievementBadge.extent;
              final cols = ((c.maxWidth + 8) / (tile + 8)).floor().clamp(1, 99);
              final gap = cols == 1
                  ? 0.0
                  : (c.maxWidth - cols * tile) / (cols - 1);
              return Wrap(
                spacing: gap,
                runSpacing: phone ? 8 : 14,
                children: [
                  for (final a in shown)
                    AchievementBadge(
                      achievement: a,
                      size: tile,
                      selected: identical(a, selected),
                      onTap: () => _select(a),
                    ),
                ],
              );
            },
          ),
        if (selected != null) ...[
          const SizedBox(height: 20),
          _AchievementCard(achievement: selected, players: widget.players),
        ],
        if (preview.truncated && !_showAll && phone) ...[
          const SizedBox(height: 12),
          UiButton(
            variant: UiButtonVariant.secondary,
            label: GameStrings.showAll(all.length),
            onPressed: () => setState(() => _showAll = true),
          ),
        ] else if (preview.truncated && !_showAll) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.only(top: 16),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: ui.hairline)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    GameStrings.moreInFullSet(
                      preview.earnedHidden,
                      preview.lockedHidden,
                    ),
                    style: ui.body.copyWith(color: ui.muted),
                  ),
                ),
                const SizedBox(width: 12),
                UiButton(
                  variant: UiButtonVariant.secondary,
                  label: GameStrings.showAll(all.length),
                  onPressed: () => setState(() => _showAll = true),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // A phone shows the card in a sheet: under the grid it would open out of
  // sight.
  void _select(Achievement a) {
    if (MediaQuery.sizeOf(context).width < kBreakCompact) {
      showUiSheet<void>(
        context,
        (_) => UiSheet(
          title: a.title,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: _AchievementCard(
              achievement: a,
              players: widget.players,
              titled: false,
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _selected = identical(_selected, a) ? null : a);
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Wrap(
      spacing: 20,
      runSpacing: 6,
      children: [
        for (final (type, label) in [
          ('win_condition', GameStrings.winCondition),
          ('progression', GameStrings.progression),
          ('missable', GameStrings.missable),
          (null, GameStrings.noType),
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomPaint(
                size: const Size.square(12),
                painter: _RingPainter(ring: _ring(type, ui), radius: 3),
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: ui.body.copyWith(fontSize: 13, color: ui.muted),
              ),
            ],
          ),
      ],
    );
  }
}

/// One badge in the grid: the 64px image framed by its type ring, dimmed while
/// locked, a soft halo while it is the one whose card is open.
class AchievementBadge extends StatelessWidget {
  final Achievement achievement;
  final bool selected;
  final VoidCallback onTap;

  /// The tile's square, ring included.
  final double size;
  static const extent = 72.0;

  const AchievementBadge({
    super.key,
    required this.achievement,
    required this.selected,
    required this.onTap,
    this.size = extent,
  });

  @override
  Widget build(BuildContext context) {
    final a = achievement;
    return Tooltip(
      message: GameStrings.badgeTooltip(a.title, a.points),
      child: UiFocusZoom(
        child: GestureDetector(
          // Opaque: a badge still loading paints nothing to hit.
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox.square(
            dimension: size,
            child: Center(
              child: _RingedBadge(a, size: size - 8, halo: selected),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingedBadge extends StatelessWidget {
  final Achievement achievement;
  final double size;
  final bool halo;

  const _RingedBadge(this.achievement, {required this.size, this.halo = false});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final a = achievement;
    final image = RaImage(
      url: _badgeUrl(a),
      width: size,
      height: size,
      fit: BoxFit.cover,
      borderRadius: BorderRadius.circular(4),
      error: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: ui.trough,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Icon(Icons.emoji_events, size: size / 2, color: ui.muted),
      ),
    );
    return CustomPaint(
      foregroundPainter: _RingPainter(
        ring: _ring(a.type, ui),
        radius: 4,
        offset: 2,
        halo: halo ? ui.navSelectedBg : null,
      ),
      child: a.isEarned ? image : Opacity(opacity: 0.5, child: image),
    );
  }
}

/// Strokes a rounded ring [offset] px outside the box, solid or dashed, with
/// an optional wide [halo] around it.
class _RingPainter extends CustomPainter {
  final ({Color color, double width, bool dashed}) ring;
  final double radius;
  final double offset;
  final Color? halo;

  const _RingPainter({
    required this.ring,
    required this.radius,
    this.offset = 0,
    this.halo,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).inflate(offset + ring.width / 2);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    if (halo != null) {
      canvas.drawRRect(
        rrect.inflate(ring.width / 2 + 3),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..color = halo!,
      );
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ring.width
      ..color = ring.color;
    if (!ring.dashed) {
      canvas.drawRRect(rrect, paint);
      return;
    }
    for (final metric in (Path()..addRRect(rrect)).computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 6) {
        canvas.drawPath(metric.extractPath(d, d + 3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.ring != ring || old.halo != halo || old.radius != radius;
}

class _BadgeRow extends StatelessWidget {
  final Achievement achievement;
  final VoidCallback onTap;
  final bool locked;

  const _BadgeRow({
    required this.achievement,
    required this.onTap,
    required this.locked,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final a = achievement;
    final type = achievementTypeLabel(a.type);
    return UiFocusZoom(
      child: InkWell(
        onTap: onTap,
        borderRadius: ui.roundMd,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Opacity(
            opacity: a.isEarned || locked ? 1 : 0.5,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (locked)
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: ui.trough,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Icon(Icons.lock_outline, size: 20, color: ui.muted),
                  )
                else
                  _RingedBadge(a, size: 40),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 2,
                        children: [
                          Text(
                            a.title,
                            style: ui.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (type != null)
                            UiBadge(
                              label: type,
                              color: _ring(a.type, ui).color,
                            ),
                        ],
                      ),
                      if (a.description.isNotEmpty)
                        Text(
                          a.description,
                          style: ui.body.copyWith(
                            fontSize: 13,
                            color: ui.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  locked
                      ? GameStrings.pointsLong(a.points)
                      : GameStrings.pointsShort(a.points),
                  style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The card of the clicked achievement: badge, title and type, points at the
/// right, the description, then when it was earned and by how many players.
class _AchievementCard extends StatelessWidget {
  final Achievement achievement;
  final int? players;

  /// Off where the frame around it already names the achievement.
  final bool titled;

  const _AchievementCard({
    required this.achievement,
    required this.players,
    this.titled = true,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final a = achievement;
    final type = achievementTypeLabel(a.type);
    final when = a.isEarned
        ? GameStrings.earnedCardDate(GameStrings.shortDate(a.dateEarned!))
        : GameStrings.notEarnedYet;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          ui.navSelectedBg.withValues(alpha: 0.35),
          ui.surface,
        ),
        borderRadius: ui.roundLg,
        border: Border.all(color: ui.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(5),
            child: _RingedBadge(a, size: 72),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    if (titled)
                      Flexible(
                        child: Text(
                          a.title,
                          style: ui.body.copyWith(
                            fontSize: 17,
                            height: 22 / 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (type != null) ...[
                      if (titled) const SizedBox(width: 10),
                      Text(
                        type,
                        style: ui.body.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const Spacer(),
                    Text(
                      GameStrings.pointsLong(a.points),
                      style: ui.body.copyWith(
                        fontWeight: FontWeight.w700,
                        color: ui.navSelectedFg,
                      ),
                    ),
                  ],
                ),
                if (a.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(a.description, style: ui.body),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    when +
                        GameStrings.earnedByPlayers(
                          groupedCount(a.numAwarded),
                          earnedPercent(a.numAwarded, players),
                        ),
                    style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
