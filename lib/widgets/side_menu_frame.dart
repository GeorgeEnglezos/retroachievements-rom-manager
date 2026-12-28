import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/app_mode.dart';
import '../services/side_menu.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'app_shell.dart';
import 'side_menu.dart';

/// Keeps the side menu beside a screen pushed over the shell (a system's
/// games, a playlist), so the desktop layout doesn't lose it. On a wide window
/// it draws the [SideMenu] with [active] marked, and picking an item pops back
/// to the shell and switches to that tab. The menu's notices (library update
/// progress with Cancel, new files) come along. Ctrl+B is the shell's, which
/// stays mounted under the pushed route; this only follows the flag.
///
/// Narrow layouts get [child] alone.
class SideMenuFrame extends StatefulWidget {
  final Widget child;

  /// The menu item shown as current, an index into [kShellDests]. Library by
  /// default.
  final int active;

  const SideMenuFrame({super.key, required this.child, this.active = 1});

  @override
  State<SideMenuFrame> createState() => _SideMenuFrameState();
}

class _SideMenuFrameState extends State<SideMenuFrame> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() =>
            _version = SettingsStrings.version(info.version, info.buildNumber));
      }
    } catch (_) {
      // No platform plugin under tests; the label stays blank.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!context.hasSideMenuLayout) return widget.child;
    return ValueListenableBuilder<AppMode>(
      valueListenable: appModeListenable,
      builder: (context, mode, _) => ValueListenableBuilder<bool>(
        valueListenable: sideMenuHiddenListenable,
        builder: (context, hidden, _) => Row(
          children: [
            if (!hidden)
              SideMenu(
                dests: kShellDests,
                nav: shellNavFor(mode),
                active: widget.active,
                onSelect: (i) => shellNavigate?.call(i),
                version: _version,
                // The release notice lives in the shell's state; it shows
                // again once you are back on a shell tab.
                update: null,
                onDismissUpdate: () {},
              ),
            Expanded(child: widget.child),
          ],
        ),
      ),
    );
  }
}
