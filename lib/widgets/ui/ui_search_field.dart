import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

/// The control-height search field: magnifier, control border, accent border on focus,
/// and a clear (✕) button. The [controller] is
/// owned by the parent; this widget listens to it to show/hide the clear button.
class UiSearchField extends StatefulWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;

  const UiSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.onSubmitted,
  });

  @override
  State<UiSearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<UiSearchField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuild);
  }

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_rebuild);
    super.dispose();
  }

  OutlineInputBorder _border(Color c) => OutlineInputBorder(
    borderRadius: context.ui.roundMd,
    borderSide: BorderSide(color: c, width: context.ui.borderWidth),
  );

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final height = context.controlHeight;
    return TextField(
      controller: widget.controller,
      style: ui.body,
      decoration: InputDecoration(
        isDense: true,
        constraints: BoxConstraints(minHeight: height, maxHeight: height),
        // Vertical padding makes the drawn box fill the height; the constraints
        // alone only size the widget around a 20px box.
        contentPadding:
            EdgeInsets.symmetric(horizontal: 12, vertical: (height - 20) / 2),
        prefixIcon: Icon(Icons.search, size: 16, color: ui.muted),
        prefixIconConstraints: const BoxConstraints(minWidth: 36),
        hintStyle: ui.body.copyWith(color: ui.muted),
        hintText: widget.hintText,
        filled: true,
        fillColor: ui.surface,
        border: _border(ui.border),
        enabledBorder: _border(ui.border),
        focusedBorder: _border(ui.accent),
        suffixIcon: widget.controller.text.isNotEmpty
            ? UiFocusZoom(
                child: IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  icon: const Icon(Icons.clear, size: 16),
                  onPressed: () {
                    widget.controller.clear();
                    widget.onChanged('');
                  },
                ),
              )
            : null,
      ),
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
    );
  }
}
