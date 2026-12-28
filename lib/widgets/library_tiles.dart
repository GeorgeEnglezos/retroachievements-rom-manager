import 'package:flutter/material.dart';

import '../models/folder_stats.dart';
import '../services/console_map.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'folder_card.dart' show ConsoleLogoPlate;
import 'ui/ui_card.dart';
import 'ui/ui_progress_bar.dart';

// The desktop Library's pieces (board Y-04, build A): plain bold section
// titles, the short shortcut tiles and the big-logo system cards. Phones keep
// FolderRow and the chips; a phone on its side keeps the flip FolderCard.

/// A Library section title: the bold name and a grey note on its baseline.
class LibrarySectionTitle extends StatelessWidget {
  final String title;
  final String? note;

  const LibrarySectionTitle(this.title, {super.key, this.note});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: title,
              style: ui.body.copyWith(
                fontSize: 16,
                height: 22 / 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (note != null) ...[
              const WidgetSpan(child: SizedBox(width: 8)),
              TextSpan(
                text: note,
                style: ui.body.copyWith(fontSize: 13, color: ui.muted),
              ),
            ],
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// The small dark "..." button a card shows on hover. Reports where it was
/// pressed so the menu opens there.
class CardMenuButton extends StatelessWidget {
  final String tooltip;
  final ValueChanged<Offset> onPressed;

  const CardMenuButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTapDown: (d) => onPressed(d.globalPosition),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: ui.primary,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Icon(Icons.more_horiz, size: 16, color: ui.onPrimary),
        ),
      ),
    );
  }
}

/// Shows [button] over [child] while the mouse is on it.
class _HoverMenu extends StatefulWidget {
  final Widget child;
  final Widget? button;
  final Alignment alignment;

  const _HoverMenu({
    required this.child,
    required this.button,
    required this.alignment,
  });

  @override
  State<_HoverMenu> createState() => _HoverMenuState();
}

class _HoverMenuState extends State<_HoverMenu> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    if (widget.button == null) return widget.child;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Stack(
        children: [
          widget.child,
          if (_hover)
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Align(alignment: widget.alignment, child: widget.button),
              ),
            ),
        ],
      ),
    );
  }
}

/// One shortcut (All games, a playlist): icon and name over the game count,
/// with a "..." menu on hover when [onMenu] is set (custom playlists).
class ShortcutTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String count;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onMenu;

  const ShortcutTile({
    super.key,
    required this.icon,
    required this.label,
    required this.count,
    required this.onTap,
    this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final card = UiCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      flourish: FocusFlourish.none,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: ui.text),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Text(
              count,
              maxLines: 1,
              style: ui.body.copyWith(fontSize: 13, color: ui.muted),
            ),
          ),
        ],
      ),
    );
    return _HoverMenu(
      alignment: Alignment.bottomRight,
      button: onMenu == null
          ? null
          : CardMenuButton(
              tooltip: LibraryStrings.actionsFor(label),
              onPressed: onMenu!,
            ),
      child: card,
    );
  }
}

/// A system (one folder, or a combined console group) on the desktop
/// Library: the logo chip, the name, "folder, size", and the share of games
/// with achievements as a segmented bar with its count. A system RA does not
/// cover says so instead. The "..." menu shows on hover.
class SystemCard extends StatelessWidget {
  /// The card's height in the Library grid, and the widest it grows there.
  static const double height = 96;
  static const double maxWidth = 340;

  /// The raw folder name (or names), shown on the second line.
  final String name;
  final String displayName;
  final FolderStats? stats;
  final int? consoleId;
  final String? subtitle;
  final bool favorite;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onMenu;

  const SystemCard({
    super.key,
    required this.name,
    required this.displayName,
    required this.stats,
    required this.consoleId,
    this.subtitle,
    this.favorite = false,
    required this.onTap,
    this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final s = stats;
    final supported = ConsoleMap.isRaSupported(consoleId);
    final small = ui.body.copyWith(
      fontSize: 13,
      height: 16 / 13,
      color: ui.muted,
    );
    final sub = [
      name,
      ?subtitle,
      if (!supported && s != null) LibraryStrings.gameCount(s.titles),
      if (s != null) formatBytes(s.totalSizeBytes),
    ].join(', ');
    final Widget status;
    if (!supported) {
      status = Text(
        LibraryStrings.noAchievementsToEarn,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: small,
      );
    } else if (s == null || s.lastScanned == null || s.totalGames == 0) {
      status = Text(
        s == null ? CommonStrings.loading : LibraryStrings.notScannedYet,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: small,
      );
    } else {
      status = UiProgressBar.count(
        earned: s.gamesWithAchievements,
        total: s.totalGames,
        count: '${s.gamesWithAchievements}/${s.totalGames}',
      );
    }
    final card = UiCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      flourish: FocusFlourish.none,
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              ConsoleLogoPlate(consoleId: consoleId, width: 104, height: 72),
              if (favorite)
                Positioned(
                  left: -4,
                  top: -4,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: ui.surface,
                      shape: BoxShape.circle,
                    ),
                    // The board's heart takes the palette's favorite ink.
                    child: Icon(
                      Icons.favorite,
                      size: 14,
                      color: ui.favoriteFill,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  // Room for the hover "..." button.
                  padding: const EdgeInsets.only(right: 24),
                  child: Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(
                      height: 18 / 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
                const SizedBox(height: 3),
                status,
              ],
            ),
          ),
        ],
      ),
    );
    return _HoverMenu(
      alignment: Alignment.topRight,
      button: onMenu == null
          ? null
          : CardMenuButton(
              tooltip: LibraryStrings.actionsFor(name),
              onPressed: onMenu!,
            ),
      child: card,
    );
  }
}
