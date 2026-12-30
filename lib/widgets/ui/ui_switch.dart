import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

/// The 40x22 toggle: a white knob on a [UiTokens.primary] track when on, on
/// the control border grey when off. Inert and dimmed when [onChanged] is
/// null.
class UiSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const UiSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final tap = onChanged == null ? null : () => onChanged!(!value);
    return Semantics(
      toggled: value,
      enabled: tap != null,
      child: Opacity(
        opacity: tap == null ? 0.5 : 1,
        child: UiFocusable(
          onPressed: tap,
          borderRadius: BorderRadius.circular(11),
          flourish: FocusFlourish.none,
          child: GestureDetector(
            onTap: tap,
            child: AnimatedContainer(
              duration: UiMotion.fast,
              curve: UiMotion.curve,
              width: 40,
              height: 22,
              padding: const EdgeInsets.all(2),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(
                color: value ? ui.primary : ui.border,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: value ? ui.onPrimary : ui.surface,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
