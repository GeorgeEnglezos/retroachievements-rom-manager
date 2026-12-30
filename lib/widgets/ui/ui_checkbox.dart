import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';

/// The 16px check box of the filter, list and picker rows. Paint only: the
/// row around it takes the tap.
class UiCheckbox extends StatelessWidget {
  final bool checked;
  const UiCheckbox({super.key, required this.checked});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: checked ? ui.primary : ui.surface,
        borderRadius: BorderRadius.circular(3),
        border: checked
            ? null
            : Border.all(color: ui.border, width: 1.5),
      ),
      child: checked
          ? Icon(Icons.check, size: 13, color: ui.onPrimary)
          : null,
    );
  }
}
