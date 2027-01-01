import 'package:material_ui/material_ui.dart';

import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/log_service.dart';
import '../services/scraper/frontend_import.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import '../services/scraper/artwork_download.dart';
import 'artwork_download.dart';
import 'found_artwork_list.dart';
import 'pick_folder.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';

/// Settings: looks for other apps' artwork on this computer or in a folder the
/// user picks, and imports what they leave ticked.
class ArtworkImportSection extends StatefulWidget {
  final Library? library;

  /// The search, the picker and the store; tests pass their own.
  final Future<List<FrontendImport>> Function(
      List<String> romRoots, Set<String> romPaths, {String? folder}) find;
  final Future<String?> Function(BuildContext) pick;
  final Future<void> Function(Iterable<FrontendImport>) store;

  final ArtworkDownloads? downloads;

  const ArtworkImportSection({
    super.key,
    this.library,
    this.downloads,
    this.find = findFrontendImports,
    this.pick = _pickArtworkFolder,
    this.store = storeImports,
  });

  @override
  State<ArtworkImportSection> createState() => _ArtworkImportSectionState();
}

Future<String?> _pickArtworkFolder(BuildContext context) =>
    pickFolder(context, title: ArtworkStrings.folderDialog);

class _ArtworkImportSectionState extends State<ArtworkImportSection> {
  bool _searching = false;
  bool _searched = false;
  List<FrontendImport> _found = const [];

  /// How the last search or import ended, when there is no list to show.
  String? _message;

  /// Before the first search: what it does, and the button that starts it.
  Future<void> _explainSearch() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => UiDialog(
        title: ArtworkStrings.search,
        actions: [
          UiButton(
            label: ArtworkStrings.cancel,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(context),
          ),
          UiButton(
            label: ArtworkStrings.searchStart,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, text) in ArtworkStrings.searchAbout.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              Text(text),
            ],
          ],
        ),
      ),
    );
    if (go == true && mounted) await _search();
  }

  Future<void> _search({String? folder}) async {
    setState(() {
      _searching = true;
      _found = const [];
      _message = null;
    });
    var found = const <FrontendImport>[];
    String? message;
    try {
      final folders = libraryFoldersListenable.value;
      final paths = await (widget.library ?? Library.instance).allRomPaths();
      if (folders.isEmpty || paths.isEmpty) {
        message = ArtworkStrings.needsScan;
      } else {
        found = await widget.find(folders, paths, folder: folder);
        if (found.isEmpty) {
          message = folder == null
              ? ArtworkStrings.nothingFound
              : ArtworkStrings.nothingInFolder(folder);
        }
      }
    } catch (e) {
      LogService.error('ArtworkImport/search', 'search failed', err: e);
      message = ArtworkStrings.searchFailed;
    }
    if (!mounted) return;
    setState(() {
      _searching = false;
      _searched = true;
      _found = found;
      _message = message;
    });
  }

  Future<void> _chooseFolder() async {
    final folder = await widget.pick(context);
    if (folder != null && mounted) await _search(folder: folder);
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.ui.body.copyWith(
      fontSize: 13,
      height: 18 / 13,
      color: context.ui.muted,
    );
    final heading =
        context.ui.body.copyWith(fontWeight: FontWeight.w600);
    final message = _searching ? ArtworkStrings.searching : _message;
    final buttons = [
      UiButton(
        icon: Icons.search,
        label: _searched ? ArtworkStrings.searchAgain : ArtworkStrings.search,
        tooltip: ArtworkStrings.searchHelp,
        variant: UiButtonVariant.secondary,
        onPressed: _searching ? null : (_searched ? _search : _explainSearch),
      ),
      UiButton(
        icon: Icons.folder_outlined,
        label: ArtworkStrings.chooseFolder,
        tooltip: ArtworkStrings.chooseFolderHelp,
        variant: UiButtonVariant.secondary,
        onPressed: _searching ? null : _chooseFolder,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(ArtworkStrings.explainer, style: muted),
        const SizedBox(height: 14),
        Text(ArtworkStrings.fromDevice, style: heading),
        const SizedBox(height: 8),
        if (_found.isNotEmpty)
          FoundArtworkList(
            key: ObjectKey(_found),
            found: _found,
            store: widget.store,
            // The list stays, and says itself what was imported.
            onImported: (_) {},
            others: buttons,
          )
        else ...[
          if (message != null) ...[
            Text(message, style: context.ui.body),
            const SizedBox(height: 12),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: buttons),
        ],
        const SizedBox(height: 18),
        Text(ArtworkStrings.fromInternet, style: heading),
        const SizedBox(height: 8),
        ArtworkDownloadSection(
            library: widget.library, downloads: widget.downloads),
      ],
    );
  }
}
