import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

/// primary: the filled main action. secondary: the outlined everyday button.
/// danger: the filled red of anything that deletes.
enum UiButtonVariant { primary, secondary, danger }

/// The control button, 36px high (44 on a phone, see [UiContext.controlHeight]):
/// 6px corners, flat. Primary and danger are filled
/// without an outline; secondary is the surface behind a 1px control border.
class UiButton extends StatefulWidget {
  final String label;
  final IconData? icon;

  /// Optional leading widget (e.g. an avatar); shown before the label. With an
  /// empty label the button renders just this widget.
  final Widget? leading;
  final VoidCallback? onPressed;
  final UiButtonVariant variant;

  /// What the button does, for a label that can't say it all: on hover, or a
  /// long press on a phone.
  final String? tooltip;

  /// Overrides the layout's control height.
  final double? height;

  /// Space at each end; less where two share a phone's width.
  final double padding;

  /// Overrides the corners, for two buttons joined into one.
  final BorderRadius? corners;

  const UiButton({
    super.key,
    this.label = '',
    this.icon,
    this.leading,
    this.onPressed,
    this.variant = UiButtonVariant.primary,
    this.tooltip,
    this.height,
    this.padding = 14,
    this.corners,
  });

  @override
  State<UiButton> createState() => _ButtonState();
}

class _ButtonState extends State<UiButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final corners = widget.corners ?? ui.roundMd;
    final enabled = widget.onPressed != null;
    final (Color bg, Color fg, bool outlined) = !enabled
        ? (ui.trough, ui.muted, false)
        : switch (widget.variant) {
            UiButtonVariant.primary => (ui.primary, ui.onPrimary, false),
            UiButtonVariant.secondary => (ui.surface, ui.text, true),
            UiButtonVariant.danger => (ui.danger, ui.onDanger, false),
          };
    final pressed = _pressed && enabled;

    final button = UiFocusable(
      onPressed: widget.onPressed,
      borderRadius: corners,
      flourish: FocusFlourish.none,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: UiMotion.fast,
          height: widget.height ?? context.controlHeight,
          padding: EdgeInsets.symmetric(horizontal: widget.padding),
          // A pressed button darkens a touch, the flat stand-in for the old
          // press translate.
          foregroundDecoration: pressed
              ? BoxDecoration(
                  color: fg.withValues(alpha: 0.08),
                  borderRadius: corners,
                )
              : null,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: corners,
            border: outlined
                ? Border.all(color: ui.border, width: ui.borderWidth)
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            // Centered when the parent stretches the button.
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.leading != null) ...[
                widget.leading!,
                if (widget.label.isNotEmpty) const SizedBox(width: 8),
              ] else if (widget.icon != null) ...[
                Icon(widget.icon, size: 16, color: fg),
                if (widget.label.isNotEmpty) const SizedBox(width: 8),
              ],
              if (widget.label.isNotEmpty)
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(
                      color: fg,
                      fontWeight: outlined ? FontWeight.w500 : FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}
