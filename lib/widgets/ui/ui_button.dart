import 'package:flutter/material.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

/// primary: the filled main action. secondary: the outlined everyday button.
/// danger: the filled red of anything that deletes.
enum UiButtonVariant { primary, secondary, danger }

/// The 36px control button: 6px corners, flat. Primary and danger are filled
/// without an outline; secondary is the surface behind a 1px control border.
class UiButton extends StatefulWidget {
  final String label;
  final IconData? icon;

  /// Optional leading widget (e.g. an avatar); shown before the label. With an
  /// empty label the button renders just this widget.
  final Widget? leading;
  final VoidCallback? onPressed;
  final UiButtonVariant variant;

  const UiButton({
    super.key,
    this.label = '',
    this.icon,
    this.leading,
    this.onPressed,
    this.variant = UiButtonVariant.primary,
  });

  @override
  State<UiButton> createState() => _ButtonState();
}

class _ButtonState extends State<UiButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final enabled = widget.onPressed != null;
    final (Color bg, Color fg, bool outlined) = !enabled
        ? (ui.trough, ui.muted, false)
        : switch (widget.variant) {
            UiButtonVariant.primary => (ui.primary, ui.onPrimary, false),
            UiButtonVariant.secondary => (ui.surface, ui.text, true),
            UiButtonVariant.danger => (ui.danger, ui.onDanger, false),
          };
    final pressed = _pressed && enabled;

    return UiFocusable(
      onPressed: widget.onPressed,
      borderRadius: ui.roundMd,
      flourish: FocusFlourish.none,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: UiMotion.fast,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          // A pressed button darkens a touch, the flat stand-in for the old
          // press translate.
          foregroundDecoration: pressed
              ? BoxDecoration(
                  color: fg.withValues(alpha: 0.08),
                  borderRadius: ui.roundMd,
                )
              : null,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: ui.roundMd,
            border: outlined
                ? Border.all(color: ui.border, width: ui.borderWidth)
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.leading != null) ...[
                widget.leading!,
                if (widget.label.isNotEmpty) const SizedBox(width: 8),
              ] else if (widget.icon != null) ...[
                Icon(widget.icon, size: 16, color: fg),
                if (widget.label.isNotEmpty) const SizedBox(width: 8),
              ],
              if (widget.label.isNotEmpty)
                Text(
                  widget.label,
                  style: ui.body.copyWith(
                    color: fg,
                    fontWeight: outlined ? FontWeight.w500 : FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
