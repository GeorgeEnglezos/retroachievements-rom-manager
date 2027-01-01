import 'package:material_ui/material_ui.dart';

import '../services/scraper/frontend_import.dart';
import '../strings.dart';
import 'ui/ui_button.dart';
import 'ui/ui_check_row.dart';
import 'ui/ui_dialog.dart';
import '../theme/ui_tokens.dart';

/// The apps with artwork for the library, all ticked, over the one button that
/// imports the ticked ones. Shared by Settings, setup and the question after a
/// scan. Give it an [ObjectKey] of [found] where that can change.
class FoundArtworkList extends StatefulWidget {
  final List<FrontendImport> found;

  /// Called with what was ticked, once it is stored.
  final ValueChanged<List<FrontendImport>> onImported;
  final Future<void> Function(Iterable<FrontendImport>) store;

  /// Buttons beside Import.
  final List<Widget> others;

  /// Right-aligned with Import last, as dialogs have their buttons.
  final bool inDialog;

  const FoundArtworkList({
    super.key,
    required this.found,
    required this.onImported,
    this.store = storeImports,
    this.others = const [],
    this.inDialog = false,
  });

  @override
  State<FoundArtworkList> createState() => _FoundArtworkListState();
}

class _FoundArtworkListState extends State<FoundArtworkList> {
  final _unticked = <String>{};
  final _imported = <String>{};
  bool _storing = false;

  Future<void> _import(List<FrontendImport> ticked) async {
    setState(() => _storing = true);
    await widget.store(ticked);
    if (!mounted) return;
    setState(() {
      _storing = false;
      _imported.addAll(ticked.map((i) => i.frontendId));
    });
    widget.onImported(ticked);
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final ticked = [
      for (final i in widget.found)
        if (!_unticked.contains(i.frontendId) &&
            !_imported.contains(i.frontendId))
          i,
    ];
    final done = _imported.length == widget.found.length;
    String contents(FrontendImport i) => ArtworkStrings.contents(
          pictures: i.games.where((g) => g.thumbPath != null).length,
          details: i.games.where((g) => g.hasDetails).length,
          games: i.games.length,
          systems: i.systems.length,
          imported: _imported.contains(i.frontendId),
        );
    final import = UiButton(
      label: _storing
          ? ArtworkStrings.importing
          : done
              ? ArtworkStrings.importedAll
              : ArtworkStrings.importFrom([for (final i in ticked) i.name]),
      onPressed: _storing || ticked.isEmpty ? null : () => _import(ticked),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final i in widget.found)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: ui.hairline)),
            ),
            child: _imported.contains(i.frontendId)
                ? _ImportedRow(title: i.name, subtitle: contents(i))
                : UiCheckRow(
                    value: !_unticked.contains(i.frontendId),
                    title: i.name,
                    titleStyle: ui.body.copyWith(fontWeight: FontWeight.w600),
                    subtitle: contents(i),
                    onChanged: _storing
                        ? null
                        : (on) => setState(() => on
                            ? _unticked.remove(i.frontendId)
                            : _unticked.add(i.frontendId)),
                  ),
          ),
        const SizedBox(height: 12),
        Wrap(
          alignment: widget.inDialog ? WrapAlignment.end : WrapAlignment.start,
          spacing: 8,
          runSpacing: 8,
          children: widget.inDialog
              ? [...widget.others, import]
              : [import, ...widget.others],
        ),
      ],
    );
  }
}

/// What a row turns into once its app is imported, in the same place.
class _ImportedRow extends StatelessWidget {
  final String title;
  final String subtitle;
  const _ImportedRow({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final muted =
        ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(Icons.check_circle, size: 18, color: ui.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                Text(subtitle, style: muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks after a scan which of [found] to import. Returns what was, or null.
Future<List<FrontendImport>?> showFoundArtworkDialog(
        BuildContext context, List<FrontendImport> found) =>
    showDialog<List<FrontendImport>>(
      context: context,
      builder: (ctx) => UiDialog(
        title: ArtworkStrings.foundTitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(ArtworkStrings.explainer),
            const SizedBox(height: 12),
            FoundArtworkList(
              found: found,
              inDialog: true,
              onImported: (imported) => Navigator.pop(ctx, imported),
              others: [
                UiButton(
                  label: ArtworkStrings.skip,
                  variant: UiButtonVariant.secondary,
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ],
        ),
      ),
    );
