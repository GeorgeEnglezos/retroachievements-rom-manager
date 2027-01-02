import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';

/// A section title: the bold 18px title and a 2px hairline rule filling the
/// rest of the width.
class UiSectionTitle extends StatelessWidget {
  final String title;

  const UiSectionTitle(this.title, {super.key});

  /// Finds the rule in tests.
  static const ruleKey = ValueKey('UiSectionTitle.rule');

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return SizedBox(
      height: 24,
      child: LayoutBuilder(
        // The title gives way with an ellipsis on a narrow column, leaving the
        // rule a sliver. A cap, not a Flexible: a Flexible would split the
        // slack with the rule.
        builder: (context, c) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: c.maxWidth * 0.7),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.body.copyWith(
                  fontSize: 18,
                  height: 24 / 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            // Less where the column is only a few pixels wide.
            SizedBox(width: c.maxWidth < 34 ? c.maxWidth * 0.3 : 10),
            Expanded(
              child: Container(key: ruleKey, height: 2, color: ui.hairline),
            ),
          ],
        ),
      ),
    );
  }
}
