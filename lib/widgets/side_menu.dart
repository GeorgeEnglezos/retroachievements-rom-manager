import 'package:material_ui/material_ui.dart';

import '../services/new_files_notice.dart';
import '../services/scan_progress.dart';
import '../services/side_menu.dart';
import '../services/update_check.dart';
import '../theme/ui_tokens.dart';
import '../strings.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_progress_bar.dart';
import 'update_banner.dart';

/// The desktop side menu: the Play and Maintenance groups, then pinned at the
/// bottom the notices, Settings with the version, and the author line. [nav] holds the destination indices the
/// current mode offers (see kShellDests); index 6 is Settings.
///
/// Shrunk with Ctrl+B ([iconsOnly]) it is a strip of the same icons under the
/// app's own, each naming itself on hover; a click on a notice opens it in full.
class SideMenu extends StatelessWidget {
  final List<(String, IconData)> dests;
  final List<int> nav;
  final int active;
  final ValueChanged<int> onSelect;
  final String version;
  final ReleaseUpdate? update;
  final VoidCallback onDismissUpdate;
  final bool iconsOnly;

  const SideMenu({
    super.key,
    required this.dests,
    required this.nav,
    required this.active,
    required this.onSelect,
    required this.version,
    required this.update,
    required this.onDismissUpdate,
    this.iconsOnly = false,
  });

  static const width = 230.0;
  static const iconsWidth = 60.0;
  static const _settings = 6;

  Widget _item(int i, {String? note}) => _MenuItem(
    label: dests[i].$1,
    icon: dests[i].$2,
    selected: i == active,
    onTap: () => onSelect(i),
    note: note,
    iconOnly: iconsOnly,
  );

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final play = nav.where((i) => i < 3).toList();
    final maintenance = nav.where((i) => i >= 3 && i < _settings).toList();
    final small = ui.body.copyWith(fontSize: 12, color: ui.menuMuted);
    // Material, not a filled box, so the items' hover and press ink shows.
    return Material(
      color: ui.menuBg,
      shape: Border(right: BorderSide(color: ui.hairline)),
      child: SizedBox(
        width: iconsOnly ? iconsWidth : width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (iconsOnly) const _AppIcon(),
            // The groups scroll when a short window can't fit them above the
            // pinned notices.
            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(horizontal: iconsOnly ? 10 : 12),
                children: [
                  if (iconsOnly)
                    const SizedBox(height: 10)
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 12, 0, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(ShellStrings.groupPlay, style: small),
                          ),
                          const _MenuToggle(),
                        ],
                      ),
                    ),
                  for (final i in play)
                    Padding(
                      padding: EdgeInsets.only(top: i == play.first ? 0 : 4),
                      child: _item(i),
                    ),
                  if (maintenance.isNotEmpty) ...[
                    if (iconsOnly)
                      Container(
                        height: 1,
                        margin: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 12,
                        ),
                        color: ui.hairline,
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 20, 10, 6),
                        child: Text(
                          ShellStrings.groupMaintenance,
                          style: small,
                        ),
                      ),
                    for (final i in maintenance)
                      Padding(
                        padding: EdgeInsets.only(
                          top: i == maintenance.first ? 0 : 4,
                        ),
                        child: _item(i),
                      ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: iconsOnly
                  ? const EdgeInsets.fromLTRB(8, 0, 8, 14)
                  : const EdgeInsets.fromLTRB(12, 0, 12, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SideMenuNotices(
                    update: update,
                    onDismissUpdate: onDismissUpdate,
                    iconsOnly: iconsOnly,
                  ),
                  if (nav.contains(_settings)) ...[
                    SizedBox(height: iconsOnly ? 6 : 14),
                    Container(height: 1, color: ui.hairline),
                    if (iconsOnly) const SizedBox(height: 6),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: iconsOnly ? 2 : 0,
                      ),
                      child: _item(
                        _settings,
                        note: version.isEmpty ? null : version,
                      ),
                    ),
                  ],
                  if (!iconsOnly)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
                      child: Text(ShellStrings.author, style: small),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Right of the icon strip and level with the icon, so a hint never covers the
/// next icon.
Offset _besideIcon(TooltipPositionContext c) => Offset(
  c.target.dx + c.targetSize.width / 2 + 8,
  c.target.dy - c.tooltipSize.height / 2,
);

/// The app's icon at the top of the shrunk menu, level with the page header. A
/// click expands the menu again.
class _AppIcon extends StatelessWidget {
  const _AppIcon();

  @override
  Widget build(BuildContext context) => Tooltip(
    message: ShellStrings.expandMenuTooltip,
    positionDelegate: _besideIcon,
    child: Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.ui.hairline)),
      ),
      child: UiFocusZoom(
        child: InkWell(
          onTap: toggleSideMenu,
          borderRadius: context.ui.roundMd,
          child: Center(
            child: Image.asset(
              'icon.png',
              width: 28,
              height: 28,
              cacheWidth: 112,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The button that shrinks the menu to icons; there [_AppIcon] expands it.
class _MenuToggle extends StatelessWidget {
  const _MenuToggle();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: ShellStrings.shrinkMenuTooltip,
      child: UiFocusZoom(
        child: InkWell(
          onTap: toggleSideMenu,
          borderRadius: ui.roundMd,
          child: Container(
            width: 36,
            height: 30,
            decoration: BoxDecoration(
              color: ui.surfaceAlt,
              borderRadius: ui.roundMd,
            ),
            // Flipped: the menu is on the left.
            child: Transform.flip(
              flipX: true,
              child: Icon(
                Icons.view_sidebar_outlined,
                size: 18,
                color: ui.menuInk,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One destination, 36px high. The selected one takes the palette's selected-menu
/// fill, and its small grey [note] (Settings' version) turns to the selected
/// ink to stay readable on it. With [iconOnly] just the icon shows and the
/// label moves to its tooltip.
class _MenuItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final String? note;
  final bool iconOnly;

  const _MenuItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.note,
    this.iconOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final fg = selected ? ui.navSelectedFg : ui.menuInk;
    final item = Semantics(
      button: true,
      selected: selected,
      label: iconOnly ? label : null,
      child: UiFocusZoom(
        child: InkWell(
          onTap: onTap,
          borderRadius: ui.roundMd,
          child: Container(
            height: iconOnly ? 40 : 36,
            padding: iconOnly
                ? null
                : const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: selected ? ui.navSelectedBg : Colors.transparent,
              borderRadius: ui.roundMd,
            ),
            child: iconOnly
                ? Icon(icon, size: 18, color: selected ? fg : ui.menuMuted)
                : Row(
                    children: [
                      Icon(icon, size: 16, color: selected ? fg : ui.menuMuted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                            color: fg,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (note != null)
                        Text(
                          note!,
                          style: ui.body.copyWith(
                            fontSize: 12,
                            color: selected ? fg : ui.menuMuted,
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
    if (!iconOnly) {
      final help = switch (label) {
        ShellStrings.navPlayNext => ShellStrings.playNextHelp,
        ShellStrings.navCull => ShellStrings.cullHelp,
        ShellStrings.navStorage => ShellStrings.storageHelp,
        ShellStrings.navLogs => ShellStrings.logsHelp,
        _ => null,
      };
      return help == null
          ? item
          : Tooltip(
              message: help,
              positionDelegate: _besideIcon,
              child: item,
            );
    }
    return Tooltip(
      message: note == null ? label : CommonStrings.withHint(label, note!),
      excludeFromSemantics: true,
      positionDelegate: _besideIcon,
      child: item,
    );
  }
}

/// The notices stacked above Settings: library update progress, the new-files
/// offer and a newer release. Each shows only while it is active; with none
/// the stack is absent. With [iconsOnly] each is a small icon and its number,
/// and a click opens the full notices beside the menu.
class SideMenuNotices extends StatelessWidget {
  final ReleaseUpdate? update;
  final VoidCallback onDismissUpdate;
  final bool iconsOnly;

  const SideMenuNotices({
    super.key,
    required this.update,
    required this.onDismissUpdate,
    this.iconsOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        ScanProgress.instance,
        newFilesNoticeListenable,
      ]),
      builder: (context, _) {
        final ui = context.ui;
        final scan = ScanProgress.instance;
        final newFiles = newFilesNoticeListenable.value;
        final notices = <Widget>[
          if (scan.running) _ScanNotice(scan: scan),
          if (newFiles != null)
            _LinkNotice(
              text: ShellStrings.newFilesNotice(newFiles.count),
              link: LibraryStrings.fetchAction,
              onLink: newFiles.onFetch,
            ),
          if (update != null)
            _LinkNotice(
              text: ShellStrings.versionOut(update!.version),
              link: ShellStrings.getUpdate,
              onLink: () => openReleasePage(context, update!),
              onDismiss: onDismissUpdate,
            ),
        ];
        if (notices.isEmpty) return const SizedBox.shrink();
        if (iconsOnly) return _icons(ui, scan, newFiles?.count);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < notices.length; i++)
                Container(
                  margin: EdgeInsets.only(top: i == 0 ? 0 : 14),
                  padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                  decoration: i == 0
                      ? null
                      : BoxDecoration(
                          border: Border(top: BorderSide(color: ui.hairline)),
                        ),
                  child: notices[i],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _icons(UiTokens ui, ScanProgress scan, int? newFiles) => MenuAnchor(
    style: MenuStyle(
      alignment: AlignmentDirectional.topEnd,
      backgroundColor: WidgetStatePropertyAll(ui.menuBg),
      side: WidgetStatePropertyAll(BorderSide(color: ui.hairline)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 6, vertical: 14),
      ),
    ),
    alignmentOffset: const Offset(12, 0),
    menuChildren: [
      SizedBox(
        width: SideMenu.width,
        child: SideMenuNotices(
          update: update,
          onDismissUpdate: onDismissUpdate,
        ),
      ),
    ],
    builder: (context, menu, _) {
      void toggle() => menu.isOpen ? menu.close() : menu.open();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scan.running)
            _NoticeIcon(
              icon: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  value: scan.value,
                  strokeWidth: 3,
                  color: ui.primary,
                  backgroundColor: ui.trough,
                ),
              ),
              number: scan.total > 0
                  ? CommonStrings.fraction(scan.done, scan.total)
                  : scan.short,
              tooltip: scan.onOpen == null
                  ? scan.title ?? ShellStrings.updatingLibrary
                  : '${scan.title}\n${scan.label}',
              onTap: scan.onOpen ?? toggle,
            ),
          if (newFiles != null)
            _NoticeIcon(
              icon: Icon(
                Icons.note_add_outlined,
                size: 20,
                color: ui.menuMuted,
              ),
              number: '$newFiles',
              tooltip: ShellStrings.newFilesNotice(newFiles).trim(),
              onTap: toggle,
            ),
          if (update != null)
            _NoticeIcon(
              icon: Icon(
                Icons.file_download_outlined,
                size: 20,
                color: ui.menuMuted,
              ),
              number: update!.version,
              tooltip: ShellStrings.versionOut(update!.version).trim(),
              onTap: toggle,
            ),
        ],
      );
    },
  );
}

/// One notice in the shrunk menu: [icon] over its [number].
class _NoticeIcon extends StatelessWidget {
  final Widget icon;
  final String? number;
  final String tooltip;
  final VoidCallback onTap;

  const _NoticeIcon({
    required this.icon,
    required this.number,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: tooltip,
      positionDelegate: _besideIcon,
      child: UiFocusZoom(
        child: InkWell(
          onTap: onTap,
          borderRadius: ui.roundMd,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                icon,
                if (number != null) ...[
                  const SizedBox(height: 3),
                  // Large counts shrink to the strip's width.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      number!,
                      style: ui.body.copyWith(
                        fontSize: 12,
                        height: 14 / 12,
                        fontWeight: FontWeight.w700,
                        color: ui.menuInk,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanNotice extends StatelessWidget {
  final ScanProgress scan;
  const _ScanNotice({required this.scan});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final value = scan.value;
    final notice = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                scan.title ?? ShellStrings.updatingLibrary,
                style: ui.labelCaps.copyWith(color: ui.menuInk),
              ),
            ),
            _MenuLink(
              label: scan.cancelLabel,
              onTap: scan.cancelling ? null : scan.requestCancel,
              bold: false,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 6),
          // Not counted yet: the indeterminate bar, as the bottom bar shows.
          child: value == null
              ? LinearProgressIndicator(
                  minHeight: 10,
                  color: ui.primary,
                  backgroundColor: ui.trough,
                )
              : UiProgressBar(
                  value: value,
                  segments: 20,
                  color: ui.primary,
                  count: scan.total > 0
                      ? CommonStrings.fraction(scan.done, scan.total)
                      : null,
                ),
        ),
        if (scan.label.isNotEmpty)
          Text(
            scan.label,
            style: ui.body.copyWith(
              fontSize: 12,
              height: 16 / 12,
              color: ui.menuMuted,
            ),
          ),
        if (scan.onOpen != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _MenuLink(
                label: ShellStrings.showList,
                onTap: scan.onOpen,
                bold: false,
              ),
            ),
          ),
      ],
    );
    if (scan.onOpen == null) return notice;
    // All of it opens the list; the link is what the keyboard and pad reach.
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: scan.onOpen,
        child: notice,
      ),
    );
  }
}

/// A sentence with an inline action link and an optional dismiss X.
class _LinkNotice extends StatelessWidget {
  final String text;
  final String link;
  final VoidCallback onLink;
  final VoidCallback? onDismiss;

  const _LinkNotice({
    required this.text,
    required this.link,
    required this.onLink,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final style = ui.body.copyWith(
      fontSize: 13,
      height: 18 / 13,
      color: ui.menuInk,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              text: text,
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: _MenuLink(label: link, onTap: onLink),
                ),
              ],
            ),
            style: style,
          ),
        ),
        if (onDismiss != null) ...[
          const SizedBox(width: 8),
          Tooltip(
            message: ShellStrings.skipVersionTooltip,
            child: UiFocusZoom(
              child: InkWell(
                onTap: onDismiss,
                borderRadius: ui.roundSm,
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: Icon(Icons.close, size: 14, color: ui.menuMuted),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Underlined text action, the drawn links in the notices.
class _MenuLink extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool bold;

  const _MenuLink({required this.label, required this.onTap, this.bold = true});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiFocusZoom(
      child: InkWell(
        onTap: onTap,
        child: Text(
          label,
          style: ui.body.copyWith(
            fontSize: 13,
            height: 18 / 13,
            color: onTap == null ? ui.menuMuted : ui.menuInk,
            fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            decoration: TextDecoration.underline,
            decorationColor: ui.menuInk,
          ),
        ),
      ),
    );
  }
}
