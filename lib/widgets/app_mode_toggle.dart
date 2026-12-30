import 'package:material_ui/material_ui.dart';
import '../services/app_mode.dart';
import '../strings.dart';
import 'ui/ui_segmented.dart';

/// Cleaning / Kiosk switch bound to [appModeListenable].
class AppModeToggle extends StatelessWidget {
  /// Fills the width with two equal halves.
  final bool expand;

  const AppModeToggle({super.key, this.expand = false});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppMode>(
      valueListenable: appModeListenable,
      builder: (context, mode, _) => UiSegmented<AppMode>(
        value: mode,
        expand: expand,
        segments: const [
          (value: AppMode.cleaning, label: AppearanceStrings.modeCleaning, icon: null),
          (value: AppMode.gaming, label: AppearanceStrings.modeKiosk, icon: null),
        ],
        onChanged: appModeListenable.save,
      ),
    );
  }
}
