import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

typedef UiDropdownItem<T> = ({T value, String label});

/// Dropdown: a control-height trigger (current label + chevron) that opens a
/// PopupMenu of [items]. [expand] fills the width, chevron at the far end. Dimmed and inert when [enabled] is false.
class UiDropdown<T> extends StatelessWidget {
  final T value;
  final List<UiDropdownItem<T>> items;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final bool expand;

  const UiDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
    this.expand = false,
  });

  String get _currentLabel =>
      items.firstWhere((i) => i.value == value, orElse: () => items.first).label;

  @override
  Widget build(BuildContext context) => expand
      // The list opens as wide as its button.
      ? LayoutBuilder(
          builder: (context, c) => _button(
              context, BoxConstraints.tightFor(width: c.maxWidth)))
      : _button(context, null);

  Widget _button(BuildContext context, BoxConstraints? list) {
    final ui = context.ui;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: UiFocusZoom(
        child: PopupMenuButton<T>(
          enabled: enabled,
          position: PopupMenuPosition.under,
          constraints: list,
          onSelected: onChanged,
          itemBuilder: (_) => [
            for (final i in items)
              PopupMenuItem<T>(
                value: i.value,
                height: context.controlHeight,
                child: UiFocusZoom(child: Text(i.label, style: ui.body)),
              ),
          ],
          child: Container(
            height: context.controlHeight,
            padding: const EdgeInsets.only(left: 12, right: 8),
            decoration: BoxDecoration(
              color: ui.surface,
              borderRadius: ui.roundMd,
              border: Border.all(color: ui.border, width: ui.borderWidth),
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Flexible(
                  fit: expand ? FlexFit.tight : FlexFit.loose,
                  child: Text(_currentLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body),
                ),
                const SizedBox(width: 6),
                Icon(Icons.keyboard_arrow_down, size: 18, color: ui.text),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
