import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/folder_stats.dart' show groupedCount;
import '../widgets/folder_card.dart' show ConsoleLogoPlate;
import '../services/cull_deck_builder.dart';
import '../services/display_name.dart';
import '../services/cull_store.dart';
import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/playlist_store.dart';
import '../services/settings_bus.dart';
import '../theme/ui_tokens.dart';
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/ui/ui_focusable.dart';
import '../widgets/ui/ui_progress_bar.dart';
import 'cull_deck.dart';
import '../strings.dart';

/// Elimination-game entry point: pick a console, see decided/total progress,
/// tap to swipe through its deck.
class CullScreen extends StatefulWidget {
  // Injectable for tests; defaults to the shared instance.
  final Library? library;

  const CullScreen({super.key, this.library});

  @override
  State<CullScreen> createState() => _CullScreenState();
}

class _CullRowData {
  final String name;
  final int? consoleId;
  final List<CullCardData> cards;
  final int done;
  // Row identity: folder names can repeat across library roots, and a reload
  // rebuilds these objects, so neither the name nor the instance is stable.
  final String systemPath;
  const _CullRowData(
      this.name, this.systemPath, this.consoleId, this.cards, this.done);
}

class _CullScreenState extends State<CullScreen> {
  late final Library _lib = widget.library ?? Library.instance;
  List<_CullRowData>? _rows;
  Timer? _reloadTimer;
  // Bumped per run so a slower earlier reload can't overwrite a newer one.
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    _load();
    // Re-read after a scan writes new summaries (same pattern as StorageScreen).
    _lib.addListener(_scheduleLoad);
    settingsChanged.addListener(_scheduleLoad);
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    _lib.removeListener(_scheduleLoad);
    settingsChanged.removeListener(_scheduleLoad);
    super.dispose();
  }

  // A scan saves once per system, and this screen sits in the shell's
  // IndexedStack, so the notifications arrive in a burst while the user is on
  // another tab. Rebuilding every deck that often is wasted work, so coalesce
  // the burst into one reload.
  void _scheduleLoad() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _load() async {
    final id = ++_loadId;
    // Populate the playlist store before any card renders, or every heart
    // shows empty until something else happens to load it.
    await PlaylistStore().all();
    final summaries = await _lib.summaries();
    final decided = await CullStore().decided();
    final rows = <_CullRowData>[];
    for (final s in summaries) {
      // Excluded files and games under ignored subfolders must not become
      // cards, or the totals here drift from the home grid.
      final games = await _lib.gamesFor(s.systemPath);
      if (games.isEmpty) continue;
      // Same label as the Library tile for this system; a name-mode change
      // reloads through settingsChanged.
      final name = displayNameFor(
          mode: nameModeListenable.value,
          consoleId: s.consoleId,
          folderPaths: [s.systemPath]);
      final cards =
          buildCullDeck(games, consoleId: s.consoleId, consoleName: name);
      final done = cards.where((c) => decided.contains(c.memberKey)).length;
      rows.add(_CullRowData(withPlace(name, s.systemPath), s.systemPath, s.consoleId, cards, done));
    }
    rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!mounted || id != _loadId) return;
    setState(() => _rows = rows);
  }

  // The console after [systemPath] that still has cards to decide, wrapping
  // around the list. Null when it is the only one left with work.
  _CullRowData? _nextWithWork(String systemPath) {
    final rows = _rows ?? const <_CullRowData>[];
    final start = rows.indexWhere((r) => r.systemPath == systemPath);
    if (start < 0) return null;
    for (var i = 1; i <= rows.length; i++) {
      final r = rows[(start + i) % rows.length];
      if (r.systemPath != systemPath && r.done < r.cards.length) return r;
    }
    return null;
  }

  Future<void> _open(_CullRowData row) async {
    // Reload first: the row on screen can predate the run the user just
    // finished, and the next-console suggestion has to reflect the current
    // counts.
    await _load();
    final decided = await CullStore().decided();
    if (!mounted) return;
    final fresh = (_rows ?? const <_CullRowData>[])
        .where((r) => r.systemPath == row.systemPath)
        .firstOrNull ??
        row;
    final next = _nextWithWork(fresh.systemPath);
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CullDeck(
        consoleName: fresh.name,
        allCards: fresh.cards,
        decided: decided,
        nextConsoleName: next?.name,
        onNextConsole: next == null
            ? null
            : () {
                Navigator.of(context).pop();
                _open(next);
              },
      ),
    ));
    _load(); // refresh counts after the run
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final Widget body;
    if (rows == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (rows.isEmpty) {
      body = const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(CullStrings.noScannedSystems, textAlign: TextAlign.center),
        ),
      );
    } else {
      body = _list(rows);
    }
    if (!context.hasSideMenuLayout) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PhoneHeader(title: ShellStrings.navCull),
          Expanded(child: body),
        ],
      );
    }
    final totals = rows == null
        ? null
        : cullTotals([for (final r in rows) (done: r.done, total: r.cards.length)]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: ShellStrings.navCull,
          subtitle: totals == null || totals.consoles == 0
              ? null
              : CullStrings.headerSummary(
                  groupedCount(totals.decided),
                  groupedCount(totals.games),
                  totals.done,
                  totals.consoles,
                ),
        ),
        Expanded(child: body),
      ],
    );
  }

  // A desktop window gets the intro and two columns filled top to bottom,
  // then left to right; a phone gets one list.
  Widget _list(List<_CullRowData> rows) {
    Widget row(_CullRowData r) =>
        _CullConsoleRow(row: r, onTap: () => _open(r));
    if (!context.hasSideMenuLayout) {
      return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: rows.length,
        itemBuilder: (context, i) => row(rows[i]),
      );
    }
    final ui = context.ui;
    final half = (rows.length + 1) ~/ 2;
    Widget column(Iterable<_CullRowData> part) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final r in part) row(r)],
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(29, 20, 29, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Text(CullStrings.intro,
                style: ui.body.copyWith(color: ui.muted)),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: column(rows.take(half))),
              const SizedBox(width: 40),
              Expanded(child: column(rows.skip(half))),
            ],
          ),
        ],
      ),
    );
  }
}

/// One console row: the logo plate, the name over its decided/total bar and
/// count, then a chevron, or the done mark once every game is decided.
class _CullConsoleRow extends StatelessWidget {
  final _CullRowData row;
  final VoidCallback onTap;
  const _CullConsoleRow({required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final total = row.cards.length;
    final complete = total > 0 && row.done >= total;
    final count = ui.body.copyWith(
      fontSize: 13,
      color: row.done == 0 ? ui.muted : ui.text,
      fontWeight: row.done == 0 ? FontWeight.w400 : FontWeight.w700,
    );
    return UiFocusable(
      onPressed: onTap,
      borderRadius: ui.roundMd,
      flourish: FocusFlourish.none,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: ui.roundMd,
          child: Container(
            height: 58,
            padding: const EdgeInsets.fromLTRB(6, 0, 10, 0),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: ui.hairline)),
            ),
            child: Row(
              children: [
                ConsoleLogoPlate(
                    consoleId: row.consoleId,
                    width: 64,
                    height: 44,
                    outlined: true),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: UiProgressBar.count(
                              earned: row.done,
                              total: total,
                              color: ui.primary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 104,
                            child: Text(
                              complete
                                  ? CullStrings.allDecided(total)
                                  : CullStrings.decidedCount(row.done, total),
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: count,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                if (complete)
                  Tooltip(
                    message: CullStrings.done,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                          color: ui.primary, shape: BoxShape.circle),
                      child: Icon(Icons.check, size: 13, color: ui.onPrimary),
                    ),
                  )
                else
                  Icon(Icons.chevron_right, size: 18, color: ui.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
