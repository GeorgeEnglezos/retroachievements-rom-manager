import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/scraper/rom_path_key.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'pick_library_folder.dart';
import 'ui/ui_button.dart';
import 'ui/ui_focusable.dart';

/// The library's folders, one line each, with what is in them and the ways to
/// add, find and remove one. Settings and the setup wizard both show it.
class LibraryFolderList extends StatefulWidget {
  final Library? library;

  /// Called with a folder that just joined the library.
  final ValueChanged<String>? onAdded;

  const LibraryFolderList({super.key, this.library, this.onAdded});

  @override
  State<LibraryFolderList> createState() => _LibraryFolderListState();
}

class _LibraryFolderListState extends State<LibraryFolderList> {
  late final Library _lib = widget.library ?? Library.instance;
  late final _changed = Listenable.merge(
      [_lib, libraryFoldersListenable, offlineFoldersListenable]);
  Timer? _debounce;

  /// Folder -> the systems and games in it. Empty until read.
  Map<String, ({int systems, int games})> _counts = const {};

  @override
  void initState() {
    super.initState();
    _changed.addListener(_schedule);
    _load();
    unawaited(_lib.refreshMissingSystems());
  }

  @override
  void dispose() {
    _changed.removeListener(_schedule);
    _debounce?.cancel();
    super.dispose();
  }

  // A scan saves once per system, in a burst.
  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), _load);
  }

  Future<void> _load() async {
    final systems = await _lib.summaries();
    if (!mounted) return;
    final counts = <String, ({int systems, int games})>{};
    for (final folder in libraryFoldersListenable.value) {
      final mine = systems
          .where((s) => libraryFolderOf(s.systemPath, [folder]) != null);
      counts[folder] = (
        systems: mine.length,
        games: mine.fold(0, (sum, s) => sum + s.titles),
      );
    }
    setState(() => _counts = counts);
  }

  Future<void> _add() async {
    final added = await addLibraryFolder(context, library: widget.library);
    if (added != null && mounted) widget.onAdded?.call(added);
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final rule = BoxDecoration(
      border: Border(top: BorderSide(color: ui.hairline)),
    );
    return ListenableBuilder(
      listenable: Listenable.merge(
          [libraryFoldersListenable, offlineFoldersListenable]),
      builder: (context, _) {
        final folders = libraryFoldersListenable.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (folders.isEmpty)
              Container(
                decoration: rule,
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  LibraryFolderStrings.none,
                  style: ui.body.copyWith(color: ui.muted),
                ),
              ),
            for (final folder in folders)
              Container(
                key: ValueKey('library-folder-$folder'),
                constraints: const BoxConstraints(minHeight: 56),
                decoration: rule,
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: _row(ui, folder),
              ),
            Container(
              decoration: rule,
              padding: const EdgeInsets.only(top: 12),
              alignment: Alignment.centerLeft,
              child: UiButton(
                icon: Icons.add,
                label: LibraryFolderStrings.add,
                tooltip: LibraryFolderStrings.addHelp,
                variant: UiButtonVariant.secondary,
                onPressed: _add,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _row(UiTokens ui, String folder) {
    final offline = offlineFoldersListenable.value.contains(romPathKey(folder));
    final count = _counts[folder];
    final games = count?.games ?? 0;
    final small =
        ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);
    final find = UiButton(
      label: LibraryFolderStrings.find,
      tooltip: LibraryFolderStrings.findHelp,
      variant: UiButtonVariant.secondary,
      onPressed: () =>
          findLibraryFolder(context, folder, library: widget.library),
    );
    final narrow = !context.hasSideMenuLayout;
    return Row(
      children: [
        Icon(
          offline ? Icons.link_off : Icons.folder_outlined,
          size: 18,
          color: offline ? ui.warning : ui.muted,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The whole path, however many lines it takes: its end tells two
              // folders apart.
              Text(folder,
                  style: ui.body.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text.rich(
                offline
                    ? TextSpan(children: [
                        TextSpan(
                          text: LibraryFolderStrings.notFound,
                          style: TextStyle(
                              color: ui.warning, fontWeight: FontWeight.w600),
                        ),
                        if (games > 0)
                          TextSpan(
                              text: LibraryFolderStrings.gamesStay(games)),
                      ])
                    : TextSpan(
                        text: count == null
                            ? CommonStrings.loading
                            : games == 0
                            ? LibraryFolderStrings.notScanned
                            : LibraryFolderStrings.counts(count.systems, games),
                      ),
                style: small,
              ),
              if (offline && narrow) ...[const SizedBox(height: 8), find],
            ],
          ),
        ),
        if (offline && !narrow) ...[const SizedBox(width: 12), find],
        const SizedBox(width: 4),
        UiFocusZoom(
          child: IconButton(
            tooltip: LibraryFolderStrings.removeTooltip,
            icon: Icon(Icons.close, size: 18, color: ui.text),
            constraints: BoxConstraints.tightFor(
              width: context.controlHeight,
              height: context.controlHeight,
            ),
            padding: EdgeInsets.zero,
            onPressed: () => removeLibraryFolder(context, folder, games,
                library: widget.library),
          ),
        ),
      ],
    );
  }
}
