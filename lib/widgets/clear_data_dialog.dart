import 'package:material_ui/material_ui.dart';

import '../services/data_wipe.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_check_row.dart';
import 'ui/ui_dialog.dart';

/// One tickable line in the dialog: what it deletes and what that costs.
typedef _Row = ({ClearTarget target, String label, String cost});

/// Ordered worst-to-cheapest, so the irreversible choices are read first and
/// the pure caches (which only cost a re-download) sit at the bottom.
const _rows = <_Row>[
  (
    target: ClearTarget.scans,
    label: SettingsStrings.clearScans,
    cost: SettingsStrings.clearScansCost,
  ),
  (
    target: ClearTarget.playlists,
    label: SettingsStrings.clearPlaylists,
    cost: SettingsStrings.clearPlaylistsCost,
  ),
  (
    target: ClearTarget.cullVerdicts,
    label: SettingsStrings.clearCullVerdicts,
    cost: SettingsStrings.clearCullVerdictsCost,
  ),
  (
    target: ClearTarget.scrapedData,
    label: SettingsStrings.clearScrapedData,
    cost: SettingsStrings.clearScrapedDataCost,
  ),
  (
    target: ClearTarget.raData,
    label: SettingsStrings.clearRaData,
    cost: SettingsStrings.clearRaDataCost,
  ),
  (
    target: ClearTarget.artwork,
    label: SettingsStrings.clearArtwork,
    cost: SettingsStrings.clearArtworkCost,
  ),
];

/// The width-capped body, so a test can measure what the cap actually does.
const clearDataContentKey = Key('clear-data-content');

/// Lets the user pick what to delete. Returns the chosen targets, or null if
/// they cancelled. Nothing here can touch settings, the API key or ROM files.
Future<Set<ClearTarget>?> showClearDataDialog(BuildContext context) {
  return showDialog<Set<ClearTarget>>(
    context: context,
    builder: (_) => const _ClearDataDialog(),
  );
}

class _ClearDataDialog extends StatefulWidget {
  const _ClearDataDialog();

  @override
  State<_ClearDataDialog> createState() => _ClearDataDialogState();
}

class _ClearDataDialogState extends State<_ClearDataDialog> {
  // Nothing ticked to start: this dialog only deletes, so it opens unable to
  // do anything until the user says what.
  final _chosen = <ClearTarget>{};

  /// Cull verdicts follow playlists, so the row shows as ticked and locked
  /// while playlists are chosen rather than silently disagreeing with what
  /// the wipe will actually do.
  bool _forced(ClearTarget target) =>
      target == ClearTarget.cullVerdicts &&
      _chosen.contains(ClearTarget.playlists);

  void _toggle(ClearTarget target, bool? on) {
    setState(() => on == true ? _chosen.add(target) : _chosen.remove(target));
  }

  void _toggleAll(bool? on) {
    setState(() {
      _chosen.clear();
      if (on == true) _chosen.addAll(ClearTarget.values);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    // Ticked when all are chosen, the dash when some are, empty when none.
    final bool? all = _chosen.length == ClearTarget.values.length
        ? true
        : _chosen.isEmpty
            ? false
            : null;
    return UiDialog(
      title: SettingsStrings.clearDataTitle,
      actions: [
        UiButton(
          label: SettingsStrings.cancel,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context),
        ),
        UiButton(
          label: SettingsStrings.clearDataConfirm,
          variant: UiButtonVariant.danger,
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.pop(context, expandTargets(_chosen)),
        ),
      ],
      // Capped to a readable measure so the cost lines do not stretch to the
      // window; on a phone the dialog shrinks below the cap.
      child: ConstrainedBox(
        key: clearDataContentKey,
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              SettingsStrings.clearDataHelp,
              style: TextStyle(color: ui.muted),
            ),
            Divider(height: 25, color: ui.hairline),
            UiCheckRow(
              value: all,
              onChanged: _toggleAll,
              title: SettingsStrings.clearEverything,
              titleStyle: ui.body.copyWith(fontWeight: FontWeight.w600),
            ),
            for (final row in _rows)
              Padding(
                padding: const EdgeInsets.only(left: 25),
                child: UiCheckRow(
                  value: _forced(row.target) || _chosen.contains(row.target),
                  onChanged: _forced(row.target)
                      ? null
                      : (v) => _toggle(row.target, v),
                  title: row.label,
                  subtitle: row.cost,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
