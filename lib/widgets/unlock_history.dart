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

  /// Test seam: skips the network and renders these directly.
  final List<RecentUnlock>? preview;

  const UnlockHistory({super.key, this.fillHeight = false, this.preview});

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
          final unlocks = snap.data ?? const <RecentUnlock>[];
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
            const UiSectionTitle(HomeStrings.recentUnlocks),
            const SizedBox(height: 10),
            widget.fillHeight ? Expanded(child: card) : card,
          ],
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
