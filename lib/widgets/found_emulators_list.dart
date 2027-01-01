import 'package:material_ui/material_ui.dart';

import '../services/emulator_finder.dart';
import '../services/emulator_places.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';

/// What a search for emulators turned up, one button per row: a new one is
/// added, a moved one takes the found path. Says so when there is nothing.
class FoundEmulatorsList extends StatelessWidget {
  final List<EmulatorOffer> offers;
  final bool inFolder;

  /// Null while a change is being saved, which greys the buttons out.
  final ValueChanged<EmulatorOffer>? onAccept;
  final VoidCallback onDismiss;

  const FoundEmulatorsList({
    super.key,
    required this.offers,
    required this.inFolder,
    required this.onAccept,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        Text(
          inFolder
              ? SettingsStrings.foundInFolderTitle
              : SettingsStrings.foundEmulatorsTitle,
          style: ui.body.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: ui.muted,
          ),
        ),
        const SizedBox(height: 6),
        if (offers.isEmpty)
          Text(
            inFolder
                ? SettingsStrings.noNewEmulatorsInFolder
                : SettingsStrings.noNewEmulatorsInstalled,
          )
        else
          for (final offer in offers)
            _OfferRow(
              key: ValueKey(offer.found.exePath),
              offer: offer,
              onAccept: onAccept == null ? null : () => onAccept!(offer),
            ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: UiButton(
            label: SettingsStrings.dismissFound,
            tooltip: SettingsStrings.dismissFoundHelp,
            variant: UiButtonVariant.secondary,
            onPressed: onDismiss,
          ),
        ),
      ],
    );
  }
}

class _OfferRow extends StatelessWidget {
  final EmulatorOffer offer;
  final VoidCallback? onAccept;

  const _OfferRow({super.key, required this.offer, required this.onAccept});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final muted = TextStyle(fontSize: 13, height: 18 / 13, color: ui.muted);
    final moved = offer.moved;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  moved?.name ?? offer.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  moved != null
                      ? SettingsStrings.savedPathGone(offer.found.exePath)
                      : SettingsStrings.foundAt(
                          _sourceLabel(offer.found.source),
                          offer.found.exePath,
                        ),
                  style: muted,
                ),
                if (offer.savedDriveMissing && moved == null)
                  Text(SettingsStrings.savedDriveMissing, style: muted),
              ],
            ),
          ),
          const SizedBox(width: 12),
          UiButton(
            label: moved == null
                ? SettingsStrings.addFound
                : SettingsStrings.useThisPath,
            tooltip: moved == null ? null : SettingsStrings.useThisPathHelp,
            variant: UiButtonVariant.secondary,
            onPressed: onAccept,
          ),
        ],
      ),
    );
  }

  static String? _sourceLabel(EmulatorSource source) => switch (source) {
        EmulatorSource.shortcut => SettingsStrings.foundInShortcut,
        EmulatorSource.emuDeck => SettingsStrings.foundInEmuDeck,
        EmulatorSource.steam => SettingsStrings.foundInSteam,
        EmulatorSource.flatpak => SettingsStrings.foundInFlatpak,
        EmulatorSource.appImage => SettingsStrings.foundInAppImage,
        EmulatorSource.folder => null,
      };
}
