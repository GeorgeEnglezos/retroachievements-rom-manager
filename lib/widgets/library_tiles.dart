import 'package:material_ui/material_ui.dart';

import '../models/folder_stats.dart';
import '../services/play_view.dart';
import '../services/console_map.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'folder_card.dart' show ConsoleLogoPlate;
import 'phone_header.dart' show PhoneIconButton;
import 'ui/ui_card.dart';
import 'ui/ui_progress_bar.dart';

// The Library's pieces: plain bold section titles, the shortcut tiles, the
// desktop's big-logo system cards (board Y-04, build A) and the phone's rows.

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
    if (!context.hasSideMenuLayout) return _phone(ui);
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

  Widget _phone(UiTokens ui) => UiCard(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    borderColor: ui.hairline,
    flourish: FocusFlourish.none,
    child: Row(
      children: [
        Icon(icon, size: 18, color: ui.text),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.body.copyWith(
                    height: 18 / 14, fontWeight: FontWeight.w600),
              ),
              Text(
                count,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.body.copyWith(
                    fontSize: 12, height: 16 / 12, color: ui.muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A system's third line: the share of games with achievements as a bar with
/// its count, or why there is none.
class _SystemStatus extends StatelessWidget {
  final FolderStats? stats;
  final bool offline;
  final bool supported;
  final TextStyle style;

  const _SystemStatus(
      {required this.stats,
      required this.offline,
      required this.supported,
      required this.style});

  @override
  Widget build(BuildContext context) {
    if (offline) {
      // Shrinks a little rather than cutting the count off.
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          LibraryStrings.notConnectedGames(stats?.titles ?? 0),
          style: style.copyWith(color: context.ui.warning),
        ),
      );
    }
    final s = stats;
    final scanned = s != null && s.lastScanned != null && s.totalGames > 0;
    if (supported && scanned) {
      return UiProgressBar.count(
        earned: s.matchedTitles,
        total: s.titles,
        count: '${s.matchedTitles}/${s.titles}',
      );
    }
    return Text(
      !supported
          ? LibraryStrings.noAchievementsToEarn
          : s == null
              ? CommonStrings.loading
              : LibraryStrings.notScannedYet,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// The phone's [SystemCard]: a flat row over a hairline, with the "..." button
/// always there since touch has no hover.
class SystemRow extends StatelessWidget {
  /// The raw folder name, left out when it only repeats [displayName].
  final String name;
  final String displayName;
  final FolderStats? stats;
  final int? consoleId;
  final String? subtitle;

  /// The library folder it is in, when there are several.
  final String? place;

  /// Its library folder can't be reached right now.
  final bool offline;
  final bool favorite;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onMenu;

  const SystemRow({
    super.key,
    required this.name,
    required this.displayName,
    required this.stats,
    required this.consoleId,
    this.subtitle,
    this.place,
    this.offline = false,
    this.favorite = false,
    required this.onTap,
    this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final s = stats;
    final small =
        ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);
    final details = playView.folderDetails;
    final sub = [
      if (!details)
        ...const <String>[]
      else if (place != null)
        WizardStrings.folderIn(name, place!)
      else if (name != displayName)
        name,
      if (details) ?subtitle,
      if (details && s != null) LibraryStrings.gameCount(s.titles),
      if (details && s != null) formatBytes(s.totalSizeBytes),
    ].join(CommonStrings.listSep);
    return UiFocusZoom(
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: ui.hairline)),
          ),
          child: Row(
            children: [
              Opacity(
                opacity: offline ? 0.45 : 1,
                child: ConsoleLogoPlate(
                    consoleId: consoleId, width: 72, height: 50),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.body.copyWith(
                                height: 18 / 14, fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (favorite) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.favorite,
                              size: 14, color: ui.favoriteFill),
                        ],
                      ],
                    ),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: small,
                      ),
                    const SizedBox(height: 3),
                    _SystemStatus(
                      stats: s,
                      offline: offline,
                      supported: ConsoleMap.isRaSupported(consoleId),
                      style: small,
                    ),
                  ],
                ),
              ),
              // The menu opens at the button.
              Builder(
                builder: (context) => PhoneIconButton(
                  icon: Icons.more_horiz,
                  size: 18,
                  color: ui.muted,
                  tooltip: LibraryStrings.actionsFor(displayName),
                  onPressed: onMenu == null
                      ? null
                      : () => onMenu!((context.findRenderObject()! as RenderBox)
                          .localToGlobal(Offset.zero)),
                ),
              ),
            ],
          ),
        ),
      ),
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

  /// The library folder it is in, when there are several.
  final String? place;

  /// Its library folder can't be reached right now.
  final bool offline;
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
    this.place,
    this.offline = false,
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
      place == null ? name : WizardStrings.folderIn(name, place!),
      ?subtitle,
      if (!supported && s != null) LibraryStrings.gameCount(s.titles),
      if (s != null) formatBytes(s.totalSizeBytes),
    ].join(', ');
    final details = playView.folderDetails;
    final status = _SystemStatus(
        stats: s, offline: offline, supported: supported, style: small);
    final card = UiCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      flourish: FocusFlourish.none,
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Opacity(
                opacity: offline ? 0.45 : 1,
                child: ConsoleLogoPlate(
                    consoleId: consoleId, width: 104, height: 72),
              ),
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
                      color: offline ? ui.muted : null,
                    ),
                  ),
                ),
                if (details) ...[
                  const SizedBox(height: 3),
                  Tooltip(
                    // A path rarely fits here.
                    message: place ?? '',
                    child: Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                  ),
                ],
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
