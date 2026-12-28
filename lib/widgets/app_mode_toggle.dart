import 'package:flutter/material.dart';
import '../services/app_mode.dart';
import '../strings.dart';
import 'ui/ui_segmented.dart';

/// Cleaning / Kiosk switch bound to [appModeListenable].
class AppModeToggle extends StatelessWidget {
  const AppModeToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppMode>(
      valueListenable: appModeListenable,
      builder: (context, mode, _) => UiSegmented<AppMode>(
        value: mode,
        segments: const [
          (value: AppMode.cleaning, label: AppearanceStrings.modeCleaning, icon: null),
          (value: AppMode.gaming, label: AppearanceStrings.modeKiosk, icon: null),
        ],
        onChanged: appModeListenable.save,
      ),
    );
  }
}
