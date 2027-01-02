import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/ui_tokens.dart';

/// The desktop page header: 64px over a hairline, an optional [leading] slot
/// (a back button), the page [title] and a grey [subtitle], then the page's
/// [actions] at the far right.
class PageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;

  /// A control right after the title, before the subtitle (Settings' tab
  /// switch).
  final Widget? titleTrailing;

  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const [],
    this.titleTrailing,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      height: 64,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: ui.hairline)),
      ),
      // Actions take their own size; the title and subtitle get all that is
      // left.
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            leading == null
                ? const SizedBox(width: 29)
                : Padding(
                    padding: const EdgeInsets.only(left: 16, right: 8),
                    child: leading,
                  ),
            Expanded(child: _heading(ui)),
            // In a narrow window with large text they shrink before they
            // are cut off, and leave the title some room.
            ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: math.max(0, box.maxWidth - 49 - 120)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final a in actions)
                      Padding(
                          padding: const EdgeInsets.only(left: 8), child: a),
                  ],
                ),
              ),
            ),
            // Lines the last action up with the cards under the header.
            const SizedBox(width: 20),
          ],
        ),
      ),
    );
  }

  /// The title keeps its own width (capped, so a long one still leaves the
  /// subtitle a share); the subtitle fills the rest.
  Widget _heading(UiTokens ui) => LayoutBuilder(
    builder: (context, box) => Row(
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: box.maxWidth * (titleTrailing == null ? 0.8 : 0.5),
          ),
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.body.copyWith(
              fontSize: 24,
              height: 32 / 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.24,
            ),
          ),
        ),
        if (titleTrailing != null) ...[
          const SizedBox(width: 20),
          titleTrailing!,
        ],
        Expanded(
          child: subtitle == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(color: ui.muted),
                  ),
                ),
        ),
      ],
    ),
  );
}
