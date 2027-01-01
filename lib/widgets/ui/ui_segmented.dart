import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

typedef UiSegment<T> = ({T value, String label, IconData? icon});

/// Segmented control: a control-height box behind the control border, the
/// selected segment a raised-surface pill in bold ink inside it. [expand]
/// fills the width with equal segments. When [enabled] is
/// false the whole control is dimmed and ignores taps.
class UiSegmented<T> extends StatelessWidget {
  final T value;
  final List<UiSegment<T>> segments;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final bool expand;

  /// Overrides the layout's control height.
  final double? height;

  /// A count beside each label.
  final int Function(T)? countOf;

  const UiSegmented({
    super.key,
    required this.value,
    required this.segments,
    required this.onChanged,
    this.enabled = true,
    this.expand = false,
    this.height,
    this.countOf,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: Container(
        height: height ?? context.controlHeight,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: ui.surface,
          borderRadius: ui.roundMd,
          border: Border.all(color: ui.border, width: ui.borderWidth),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          children: [
            for (final s in segments)
              _slot(UiFocusable(
                onPressed: enabled ? () => onChanged(s.value) : null,
                borderRadius: ui.roundSm,
                flourish: FocusFlourish.none,
                child: GestureDetector(
                  onTap: enabled ? () => onChanged(s.value) : null,
                  child: _Segment(
                      segment: s,
                      selected: s.value == value,
                      count: countOf?.call(s.value)),
                ),
              )),
          ],
        ),
      ),
    );
  }

  Widget _slot(Widget child) => expand ? Expanded(child: child) : child;
}

class _Segment<T> extends StatelessWidget {
  final UiSegment<T> segment;
  final bool selected;
  final int? count;
  const _Segment(
      {required this.segment, required this.selected, this.count});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: selected ? ui.surfaceAlt : null,
        borderRadius: ui.roundSm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (segment.icon != null) Icon(segment.icon, size: 16, color: ui.text),
          if (segment.icon != null && segment.label.isNotEmpty)
            const SizedBox(width: 6),
          if (segment.label.isNotEmpty)
            Flexible(
              child: Text(
                segment.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.body.copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          if (count != null)
            Padding(
              padding: const EdgeInsets.only(left: 5),
              child: Text('$count', style: ui.body.copyWith(color: ui.muted)),
            ),
        ],
      ),
    );
  }
}
