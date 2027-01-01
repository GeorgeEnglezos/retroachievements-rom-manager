import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

/// A check box with its title and an optional grey [subtitle] under it, the
/// whole row tappable. A null [value] paints the dash of a partly chosen
/// group; tapping it ticks, tapping a ticked row clears. Inert and dimmed when
/// [onChanged] is null.
class UiCheckRow extends StatelessWidget {
  final bool? value;
  final String title;
  final String? subtitle;
  final ValueChanged<bool>? onChanged;
  final TextStyle? titleStyle;

  const UiCheckRow({
    super.key,
    required this.value,
    required this.title,
    required this.onChanged,
    this.subtitle,
    this.titleStyle,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final tap = onChanged == null ? null : () => onChanged!(value != true);
    return MergeSemantics(
      child: UiFocusZoom(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tap,
          child: Opacity(
            opacity: tap == null ? 0.55 : 1,
            child: Container(
              // A finger needs the full control height.
              constraints: BoxConstraints(
                  minHeight: context.hasSideMenuLayout ? 0 : context.controlHeight),
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 20,
                    child: Checkbox(
                      value: value,
                      tristate: value == null,
                      onChanged: tap == null ? null : (_) => tap(),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      side: BorderSide(color: ui.border, width: 1.5),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: titleStyle ?? ui.body),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            style: ui.body.copyWith(
                              fontSize: 13,
                              height: 18 / 13,
                              color: ui.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
