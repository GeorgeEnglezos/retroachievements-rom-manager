import 'package:material_ui/material_ui.dart';
import '../services/ui_scale.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_focusable.dart';

/// A minus / percentage / plus stepper in one control-height box that zooms the
/// whole app. Used by both Settings and the setup wizard; it writes
/// [saveUiScale], and the live app rebuilds from [uiScaleListenable] itself.
class UiScaleControl extends StatelessWidget {
  const UiScaleControl({super.key});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return ValueListenableBuilder<double>(
      valueListenable: uiScaleListenable,
      builder: (context, scale, _) {
        final atMin = scale <= uiScaleSteps.first;
        final atMax = scale >= uiScaleSteps.last;
        return Container(
          height: context.controlHeight,
          decoration: BoxDecoration(
            color: ui.surface,
            borderRadius: ui.roundMd,
            border: Border.all(color: ui.border, width: ui.borderWidth),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StepButton(
                icon: Icons.remove,
                onPressed:
                    atMin ? null : () => saveUiScale(uiScaleStep(scale, -1)),
              ),
              Container(
                width: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.symmetric(
                    vertical: BorderSide(color: ui.hairline),
                  ),
                ),
                child: Text(
                  ThemeStrings.uiScale(scale),
                  style: ui.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              _StepButton(
                icon: Icons.add,
                onPressed:
                    atMax ? null : () => saveUiScale(uiScaleStep(scale, 1)),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;

  const _StepButton({required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiFocusable(
      onPressed: onPressed,
      borderRadius: ui.roundMd,
      flourish: FocusFlourish.none,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(
          width: 36,
          height: double.infinity,
          child: Icon(icon,
              size: 16, color: onPressed == null ? ui.muted : ui.text),
        ),
      ),
    );
  }
}
