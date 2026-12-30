import 'package:material_ui/material_ui.dart';

import '../strings.dart';

import '../services/emulator_store.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';

/// Picks which of [choices] to launch one game in. Returns null on cancel.
/// Nothing is connected: the console keeps its own emulator, this is a
/// one-off. See [EmulatorStore.emulatorsForConsole] for the list.
Future<Emulator?> showPlayWithDialog(
  BuildContext context,
  List<Emulator> choices,
  String consoleName,
) => showDialog<Emulator>(
  context: context,
  builder: (ctx) {
    final ui = ctx.ui;
    return UiDialog(
      title: GameActionStrings.playWithTitle,
      actions: [
        UiButton(
          variant: UiButtonVariant.secondary,
          label: GameActionStrings.cancel,
          onPressed: () => Navigator.pop(ctx),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(GameActionStrings.emulatorsFor(consoleName)),
          const SizedBox(height: 8),
          for (final emu in choices)
            UiFocusZoom(
              child: InkWell(
                borderRadius: ui.roundMd,
                onTap: () => Navigator.pop(ctx, emu),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.play_arrow_outlined, size: 18, color: ui.text),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              emu.name,
                              style: ui.body.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              emu.exePath,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.body.copyWith(
                                fontSize: 13,
                                color: ui.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  },
);
