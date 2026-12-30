import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';

/// A small status tag (HACK, ENG, Hot): 3px corners, a faint wash of [color]
/// behind a border in the same color, bold 11px label.
class UiBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const UiBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: ui.roundSm,
        border: Border.all(color: color, width: ui.borderWidth),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: ui.labelCaps.copyWith(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              height: 14 / 11,
            ),
          ),
        ],
      ),
    );
  }
}
