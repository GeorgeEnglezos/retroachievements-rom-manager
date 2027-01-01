import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

/// Filter chip. Selected = primary fill + its ink; unselected = surface behind
/// the control border. A trailing ✕ appears when [onRemove] is set (tapping it
/// calls [onRemove], not [onTap]).
class UiChip extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  /// What it does, for a label that can't say it all.
  final String? tooltip;

  const UiChip({
    super.key,
    required this.label,
    this.selected = false,
    this.icon,
    this.onTap,
    this.onRemove,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final fg = selected ? ui.onPrimary : ui.text;
    // Only a tappable chip is focusable; a plain display tag (onTap null) stays
    // out of the d-pad path.
    final chip = UiFocusable(
      onPressed: onTap,
      borderRadius: ui.roundMd,
      flourish: FocusFlourish.none,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.fromLTRB(10, 5, onRemove != null ? 6 : 10, 5),
          decoration: BoxDecoration(
            color: selected ? ui.primary : ui.surface,
            borderRadius: ui.roundMd,
            border: selected
                ? null
                : Border.all(color: ui.border, width: ui.borderWidth),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: ui.labelCaps.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              if (onRemove != null) ...[
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: onRemove,
                  child: Icon(Icons.close, size: 14, color: fg),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}
