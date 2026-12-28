import 'package:flutter/material.dart';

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
class SideMenu extends StatelessWidget {
  final List<(String, IconData)> dests;
  final List<int> nav;
  final int active;
  final ValueChanged<int> onSelect;
  final String version;
  final ReleaseUpdate? update;
  final VoidCallback onDismissUpdate;

  const SideMenu({
    super.key,
    required this.dests,
    required this.nav,
    required this.active,
    required this.onSelect,
    required this.version,
    required this.update,
    required this.onDismissUpdate,
  });

  static const width = 230.0;
  static const _settings = 6;

  Widget _item(int i, {String? note}) => _MenuItem(
    label: dests[i].$1,
    icon: dests[i].$2,
    selected: i == active,
    onTap: () => onSelect(i),
    note: note,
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
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The groups scroll when a short window can't fit them above the
            // pinned notices.
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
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
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 20, 10, 6),
                      child: Text(ShellStrings.groupMaintenance, style: small),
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
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SideMenuNotices(
                    update: update,
                    onDismissUpdate: onDismissUpdate,
                  ),
                  if (nav.contains(_settings)) ...[
                    const SizedBox(height: 14),
                    Container(height: 1, color: ui.hairline),
                    _item(_settings, note: version.isEmpty ? null : version),
                  ],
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

/// The Ctrl+B button beside the Play group label: a panel icon and the key.
class _MenuToggle extends StatelessWidget {
  const _MenuToggle();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: ShellStrings.hideMenuTooltip,
      child: UiFocusZoom(
        child: InkWell(
          onTap: toggleSideMenu,
          borderRadius: ui.roundMd,
          child: Container(
            height: 30,
            padding: const EdgeInsets.fromLTRB(7, 0, 5, 0),
            decoration: BoxDecoration(
              color: ui.surfaceAlt,
              borderRadius: ui.roundMd,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.view_sidebar_outlined, size: 18, color: ui.menuInk),
                const SizedBox(width: 7),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    color: ui.surface,
                    borderRadius: BorderRadius.circular(4),
                    border: Border(
                      top: BorderSide(color: ui.hairline),
                      left: BorderSide(color: ui.hairline),
                      right: BorderSide(color: ui.hairline),
                      bottom: BorderSide(color: ui.hairline, width: 2),
                    ),
                  ),
                  child: Text(
                    ShellStrings.menuShortcut,
                    style: ui.body.copyWith(
                      fontSize: 12,
                      height: 18 / 12,
                      fontWeight: FontWeight.w600,
                      color: ui.menuMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One 36px destination. The selected one takes the palette's selected-menu
/// fill, and its small grey [note] (Settings' version) turns to the selected
/// ink to stay readable on it.
class _MenuItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final String? note;

  const _MenuItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final fg = selected ? ui.navSelectedFg : ui.menuInk;
    return Semantics(
      button: true,
      selected: selected,
      child: UiFocusZoom(
        child: InkWell(
          onTap: onTap,
          borderRadius: ui.roundMd,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: selected ? ui.navSelectedBg : Colors.transparent,
              borderRadius: ui.roundMd,
            ),
            child: Row(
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
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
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
  }
}

/// The notices stacked above Settings: library update progress, the new-files
/// offer and a newer release. Each shows only while it is active; with none
/// the stack is absent.
class SideMenuNotices extends StatelessWidget {
  final ReleaseUpdate? update;
  final VoidCallback onDismissUpdate;

  const SideMenuNotices({
    super.key,
    required this.update,
    required this.onDismissUpdate,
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
}

class _ScanNotice extends StatelessWidget {
  final ScanProgress scan;
  const _ScanNotice({required this.scan});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final value = scan.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                ShellStrings.updatingLibrary,
                style: ui.labelCaps.copyWith(color: ui.menuInk),
              ),
            ),
            _MenuLink(
              label: scan.cancelling
                  ? ShellStrings.cancelling
                  : ShellStrings.cancel,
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
      ],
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
