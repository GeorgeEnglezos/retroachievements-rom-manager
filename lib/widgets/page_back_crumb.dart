import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_focusable.dart';

/// The [PageHeader] lead of a pushed screen: a 32px back button, then the
/// grey [crumb] naming where back goes ("Library /").
class PageBackCrumb extends StatelessWidget {
  final String crumb;
  const PageBackCrumb({super.key, required this.crumb});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    void back() => Navigator.of(context).maybePop();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: FolderStrings.backTooltip,
          child: UiFocusable(
            onPressed: back,
            borderRadius: ui.roundMd,
            flourish: FocusFlourish.none,
            child: GestureDetector(
              onTap: back,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: ui.surface,
                  borderRadius: ui.roundMd,
                  border: Border.all(color: ui.border, width: ui.borderWidth),
                ),
                child: Icon(Icons.chevron_left, size: 18, color: ui.text),
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Text(crumb, style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
      ],
    );
  }
}

/// An underlined header link with the external-link mark after it, for an
/// action that opens a web page. [compact] keeps just the mark (the tooltip
/// still names it), for a header short of room.
class HeaderLink extends StatelessWidget {
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool compact;

  const HeaderLink({
    super.key,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    // A bare mark reads as decoration; alone it takes the button's outline.
    if (compact) {
      return Tooltip(
        message: tooltip,
        child: UiButton(
          variant: UiButtonVariant.secondary,
          icon: Icons.open_in_new,
          onPressed: onTap,
        ),
      );
    }
    return Tooltip(
      message: tooltip,
      child: UiFocusable(
        onPressed: onTap,
        borderRadius: ui.roundMd,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            height: 36,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(width: 4),
                Text(label,
                    style: ui.body.copyWith(
                        fontWeight: FontWeight.w500,
                        decoration: TextDecoration.underline)),
                const SizedBox(width: 8),
                Icon(Icons.open_in_new, size: 14, color: ui.text),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
