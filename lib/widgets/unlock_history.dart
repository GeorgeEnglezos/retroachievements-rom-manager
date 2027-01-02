import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/ra_service.dart' show RecentUnlock;
import '../services/recent_unlocks.dart';
import '../theme/ui_tokens.dart';
import 'ra_image.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_section_title.dart';
import '../strings.dart';

/// Home's "Recent unlocks": the section title, then a card of the latest
/// achievements (badge, name, points, game and time), all the same height until
/// one is clicked open to read its description. Loads its own data once from RA and is always visible: a spinner while loading and a
/// short message when there is nothing to show.
///
/// ponytail: self-loads on mount; there's no push from RA, so a just-earned
/// achievement appears next time Home is opened. Fine for a read-only panel.
class UnlockHistory extends StatefulWidget {
  /// Fill the parent's height, scrolling inside the card (Home's side column).
  /// Off (phones): every unlock, scrolling with the page.
  final bool fillHeight;

  /// Off where the page draws the title itself.
  final bool showTitle;

  /// The most to list; null lists all that loaded.
  final int? limit;

  /// The badges with their points instead of a list.
  final bool badges;

  /// Test seam: skips the network and renders these directly.
  final List<RecentUnlock>? preview;

  const UnlockHistory({
    super.key,
    this.fillHeight = false,
    this.showTitle = true,
    this.limit,
    this.badges = false,
    this.preview,
  });

  @override
  State<UnlockHistory> createState() => _UnlockHistoryState();
}

class _UnlockHistoryState extends State<UnlockHistory> {
  late final Future<List<RecentUnlock>> _future = widget.preview != null
      ? Future.value(widget.preview)
      : loadRecentUnlocks();

  // The unlock opened to its full text; one at a time.
  int? _open;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return FutureBuilder<List<RecentUnlock>>(
      future: _future,
      builder: (context, snap) {
        final Widget body;
        if (snap.connectionState == ConnectionState.waiting) {
          body = const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        } else {
          var unlocks = snap.data ?? const <RecentUnlock>[];
          if (widget.limit case final n?) unlocks = unlocks.take(n).toList();
          if (unlocks.isEmpty) {
            body = Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                snap.hasError
                    ? HomeStrings.unlocksLoadFailed
                    : HomeStrings.noUnlocks,
                style: ui.body.copyWith(fontSize: 13, color: ui.muted),
              ),
            );
          } else if (widget.badges) {
            final wall = _BadgeWall(unlocks: unlocks);
            body = widget.fillHeight ? Expanded(child: wall) : wall;
          } else {
            final list = ListView.separated(
              shrinkWrap: !widget.fillHeight,
              physics: widget.fillHeight
                  ? null
                  : const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              itemCount: unlocks.length,
              separatorBuilder: (_, _) =>
                  Container(height: 1, color: ui.hairline),
              itemBuilder: (_, i) => _UnlockRow(
                unlock: unlocks[i],
                open: _open == i,
                onToggle: () =>
                    setState(() => _open = _open == i ? null : i),
              ),
            );
            body = widget.fillHeight ? Expanded(child: list) : list;
          }
        }
        final card = Container(
          decoration: BoxDecoration(
            color: ui.surface,
            border: Border.all(color: ui.hairline),
            borderRadius: ui.roundLg,
          ),
          padding: widget.fillHeight
              ? const EdgeInsets.fromLTRB(18, 6, 18, 10)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize:
                widget.fillHeight ? MainAxisSize.max : MainAxisSize.min,
            children: [body],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: widget.fillHeight ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (widget.showTitle) ...[
              const UiSectionTitle(HomeStrings.recentUnlocks),
              const SizedBox(height: 10),
            ],
            widget.fillHeight ? Expanded(child: card) : card,
          ],
        );
      },
    );
  }
}

/// Badges with their points, as many as fit the width: two lines of them, or
/// as many lines as fit when it is given a height.
class _BadgeWall extends StatelessWidget {
  final List<RecentUnlock> unlocks;
  const _BadgeWall({required this.unlocks});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return LayoutBuilder(
      builder: (context, c) {
        // Four across, fewer only where four badges have no room.
        final columns = (c.maxWidth / 130)
            .floor()
            .clamp((c.maxWidth / 52).floor().clamp(1, 4), 10);
        final width = c.maxWidth / columns;
        // The points under a badge, with the gap over them.
        final label = 6 + MediaQuery.textScalerOf(context).scale(18);
        var side = (width - 12).clamp(40.0, 72.0);
        var lines = 2;
        if (c.hasBoundedHeight) {
          // As many lines as fit with badges a little smaller, then badges as
          // large as those lines allow. One line always fits.
          final room = c.maxHeight - 29 + 14;
          lines = (room / (math.min(side, 56) + label + 14))
              .floor()
              .clamp(1, 1 << 20);
          side = side.clamp(24.0, math.max(24.0, room / lines - 14 - label));
        }
        return Padding(
          // As tall as the list of four games it is often next to.
          padding: const EdgeInsets.only(top: 14, bottom: 15),
          child: Wrap(
            runSpacing: 14,
            children: [
              for (final u in unlocks.take(columns * lines))
                SizedBox(
                  width: width,
                  child: Tooltip(
                    message: CommonStrings.withHint(u.title, u.gameTitle),
                    child: Column(
                      children: [
                        RaImage(
                          url: u.badgeUrl,
                          width: side,
                          height: side,
                          fit: BoxFit.cover,
                          borderRadius: ui.roundMd,
                          placeholder: ColoredBox(color: ui.surfaceAlt),
                          error: ColoredBox(
                            color: ui.surfaceAlt,
                            child: Icon(Icons.emoji_events, color: ui.muted),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          HomeEditStrings.points(u.points),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                              fontSize: 13,
                              height: 18 / 13,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _UnlockRow extends StatelessWidget {
  final RecentUnlock unlock;
  final bool open;
  final VoidCallback onToggle;

  const _UnlockRow({
    required this.unlock,
    required this.open,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final overflow = open ? null : TextOverflow.ellipsis;
    final row = Padding(
      padding: EdgeInsets.symmetric(vertical: context.hasSideMenuLayout ? 8 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RaImage(
            url: unlock.badgeUrl,
            width: 40,
            height: 40,
            fit: BoxFit.cover,
            borderRadius: ui.roundSm,
            placeholder: ColoredBox(color: ui.surfaceAlt),
            error: ColoredBox(
              color: ui.surfaceAlt,
              child: Icon(Icons.emoji_events, color: ui.muted, size: 20),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(unlock.title,
                          maxLines: open ? null : 1,
                          overflow: overflow,
                          style: ui.body.copyWith(
                              height: 18 / 14, fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 8),
                    Text('${unlock.points}',
                        style: ui.body.copyWith(
                            fontWeight: FontWeight.w600, color: ui.accent)),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                          HomeStrings.unlockLine(unlock.gameTitle, unlock.date),
                          maxLines: open ? null : 1,
                          overflow: overflow,
                          style: ui.body.copyWith(
                              fontSize: 12, height: 16 / 12, color: ui.muted)),
                    ),
                    const SizedBox(width: 8),
                    Icon(open ? Icons.expand_less : Icons.expand_more,
                        size: 16, color: ui.muted),
                  ],
                ),
                if (open && unlock.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(unlock.description,
                        style: ui.body.copyWith(fontSize: 13, height: 17 / 13)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      expanded: open,
      child: UiFocusable(
        onPressed: onToggle,
        borderRadius: ui.roundSm,
        focusScale: 1,
        flourish: FocusFlourish.none,
        showShadow: false,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onToggle,
          child: row,
        ),
      ),
    );
  }
}
