import 'package:material_ui/material_ui.dart';

import '../services/scan_progress.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_focusable.dart';
import '../strings.dart';

/// Persistent bottom bar showing the current sweep's progress + a cancel
/// button. Renders nothing when no scan is running, or on the desktop layout,
/// where the side menu's notices carry the progress. Mounted once
/// above the Navigator (see main.dart) so it survives route pushes like
/// FolderView.
class ScanProgressBar extends StatelessWidget {
  const ScanProgressBar({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ScanProgress.instance,
      builder: (context, _) {
        final p = ScanProgress.instance;
        if (!p.running || p.listOpen || context.hasSideMenuLayout) {
          return const SizedBox.shrink();
        }
        final ui = context.ui;
        final title = p.title;
        final text = title == null
            ? p.label
            : ShellStrings.runProgress(title, p.done, p.total, p.label);
        return Material(
          color: ui.surface,
          shape: Border(
              top: BorderSide(color: ui.border, width: ui.borderWidth)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: UiFocusZoom(
                    child: InkWell(
                      onTap: p.onOpen,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Not UiProgressBar: a live scan needs the
                          // indeterminate animation, and its entrance tween would
                          // fight the value updating every few frames.
                          LinearProgressIndicator(
                            value: p.value,
                            minHeight: 8,
                            color: ui.accent,
                            backgroundColor: ui.trough,
                            borderRadius: UiTokens.pill,
                          ),
                          if (text.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(text, style: ui.body),
                            ),
                          if (p.onOpen != null)
                            Text(
                              ShellStrings.showList,
                              style: ui.body.copyWith(
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                UiFocusZoom(
                  child: TextButton.icon(
                    icon: const Icon(Icons.stop),
                    label: Text(p.cancelLabel),
                    onPressed: p.cancelling ? null : p.requestCancel,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
