import 'package:material_ui/material_ui.dart';

import '../models/fetch_plan.dart';
import '../services/ra_cache.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_check_row.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';
import '../strings.dart';

/// The fetch modal: one primary action, with the rare choices folded away.
///
/// Nothing routine is asked. Re-reading the folders off disk is local and
/// free; each console's RA game list re-pulls itself once it passes
/// [RaCache.listTtl]; and the progress sync is one account-wide sweep whatever
/// the library's size. None of those is a decision worth putting to the user,
/// so the button just does them. What survives under Advanced is the one
/// genuinely expensive choice (re-hashing ROMs already identified), the manual
/// override for the list cache, and, on the global run, which folders to touch
/// and whether to delete data for folders that are gone.
///
/// [global] adds the folder scope; the per-folder view has only its own.
/// Returns null on cancel.
Future<FetchPlan?> showFetchTasksDialog(
  BuildContext context, {
  required bool global,
}) {
  var scope = FetchScope.all;
  var reHashAll = false;
  var refreshLists = false;
  var pruneMissing = false;
  // Collapsed by default: the whole point is that the button needs no
  // configuring.
  var advanced = false;

  String scopeLabel(FetchScope s) => switch (s) {
        FetchScope.changedFolders => FetchStrings.scopeChanged,
        FetchScope.unfetchedFolders => FetchStrings.scopeUnfetched,
        FetchScope.all => FetchStrings.scopeAll,
      };

  return showDialog<FetchPlan>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) {
        final ui = ctx.ui;
        final rule = Divider(height: 17, color: ui.hairline);
        return UiDialog(
          title: FetchStrings.dialogTitle,
          actions: [
            UiButton(
              label: LibraryStrings.cancelButton,
              variant: UiButtonVariant.secondary,
              onPressed: () => Navigator.pop(ctx),
            ),
            UiButton(
              label: FetchStrings.updateButton,
              onPressed: () => Navigator.pop(
                ctx,
                FetchPlan(
                  scope: scope,
                  refresh: true,
                  refreshLists: refreshLists,
                  match: true,
                  matchReFetchAll: reHashAll,
                  progress: true,
                  pruneMissing: pruneMissing,
                ),
              ),
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                global
                    ? FetchStrings.globalDescription
                    : FetchStrings.folderDescription,
                style: TextStyle(color: ui.muted),
              ),
              const SizedBox(height: 10),
              UiFocusZoom(
                child: InkWell(
                  borderRadius: ui.roundMd,
                  onTap: () => setDlgState(() => advanced = !advanced),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          advanced
                              ? Icons.keyboard_arrow_down
                              : Icons.keyboard_arrow_right,
                          size: 18,
                          color: ui.text,
                        ),
                        const SizedBox(width: 4),
                        const Text(FetchStrings.advanced,
                            style: TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
              if (advanced) ...[
                rule,
                if (global) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 4, bottom: 2),
                    child: Text(FetchStrings.foldersLabel,
                        style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  RadioGroup<FetchScope>(
                    groupValue: scope,
                    onChanged: (v) => setDlgState(() => scope = v!),
                    child: Column(
                      children: [
                        for (final s in FetchScope.values)
                          _RadioRow(
                            value: s,
                            label: scopeLabel(s),
                            onTap: () => setDlgState(() => scope = s),
                          ),
                      ],
                    ),
                  ),
                  rule,
                  UiCheckRow(
                    value: pruneMissing,
                    title: FetchStrings.removeMissingTitle,
                    subtitle: FetchStrings.removeMissingSubtitle,
                    onChanged: (v) => setDlgState(() => pruneMissing = v),
                  ),
                ],
                UiCheckRow(
                  value: reHashAll,
                  title: FetchStrings.reHashTitle,
                  subtitle: FetchStrings.reHashSubtitle,
                  onChanged: (v) => setDlgState(() => reHashAll = v),
                ),
                UiCheckRow(
                  value: refreshLists,
                  title: FetchStrings.refreshListsTitle,
                  subtitle:
                      FetchStrings.refreshListsSubtitle(RaCache.listTtl.inDays),
                  onChanged: (v) => setDlgState(() => refreshLists = v),
                ),
              ],
            ],
          ),
        );
      },
    ),
  );
}

/// One folder-scope choice: the radio and its label, the row tappable.
class _RadioRow extends StatelessWidget {
  final FetchScope value;
  final String label;
  final VoidCallback onTap;

  const _RadioRow({
    required this.value,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => UiFocusZoom(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 20,
                  child: Radio<FetchScope>(
                    value: value,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(label)),
              ],
            ),
          ),
        ),
      );
}
