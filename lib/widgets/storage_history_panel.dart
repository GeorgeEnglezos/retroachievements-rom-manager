import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/folder_stats.dart' show formatBytes;
import '../models/rom_result.dart';
import '../services/disc_decompressor.dart';
import '../services/disc_tools.dart';
import '../services/game_lookup.dart' show romsByPath;
import '../services/history_undo.dart';
import '../services/library.dart';
import '../services/scan_settings.dart';
import '../services/scraper/rom_path_key.dart';
import '../services/space_finder.dart';
import '../services/space_worker.dart';
import '../services/storage_history.dart';
import '../services/switch_grouping.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'game_picture.dart';
import 'space_boxes.dart';
import 'space_dialogs.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_segmented.dart';

/// What the list can be narrowed to.
enum _Filter {
  all(StorageStrings.all),
  added(StorageStrings.kindAdded),
  deleted(StorageStrings.kindDeleted),
  trimmed(StorageStrings.kindTrimmed),
  combined(StorageStrings.kindCombined),
  converted(StorageStrings.kindConverted),
  repaired(StorageStrings.kindFixed);

  final String label;
  const _Filter(this.label);

  bool has(HistoryKind kind) => this == all || this == of(kind);

  static _Filter of(HistoryKind kind) => switch (kind) {
        HistoryKind.firstScan || HistoryKind.added => added,
        HistoryKind.deleted || HistoryKind.gone => deleted,
        HistoryKind.trimmed => trimmed,
        HistoryKind.fixed => repaired,
        HistoryKind.toRvz || HistoryKind.toChd => converted,
        HistoryKind.combined || HistoryKind.split => combined,
      };
}

/// "History" on the Storage page: when files came and went, and every change
/// RARM made, with a way back where there is one.
class StorageHistoryPanel extends StatefulWidget {
  final Library library;
  final String Function(String systemPath) nameFor;
  final Map<String, int?> consoleIds;

  // Replaced by tests; the app uses the real ones.
  final SpaceWorker? worker;
  final Future<Map<HistoryEntry, UndoWay>> Function(List<HistoryEntry>) look;
  final Future<List<HistoryEntry>> Function(Map<String, String>) trimmed;
  final Future<String?> Function() findChdman;
  final Future<String?> Function() findDolphinTool;
  final DateTime Function() now;

  const StorageHistoryPanel({
    super.key,
    required this.library,
    required this.nameFor,
    this.consoleIds = const {},
    this.worker,
    this.look = findUndo,
    this.trimmed = findTrimmed,
    this.findChdman = chdmanPath,
    this.findDolphinTool = DiscDecompressor.resolveToolPath,
    this.now = DateTime.now,
  });

  @override
  State<StorageHistoryPanel> createState() => _StorageHistoryPanelState();
}

class _StorageHistoryPanelState extends State<StorageHistoryPanel> {
  // Newest first, then the ones without a date.
  List<HistoryEntry>? _entries;
  Map<HistoryEntry, UndoWay> _ways = const {};
  bool _chdman = true, _dolphinTool = true;
  bool _monthly = false;
  _Filter _filter = _Filter.all;
  Map<String, RomResult> _roms = const {};
  (DateTime, DateTime)? _only;
  Timer? _soon;
  int _loads = 0;

  SpaceWorker get _worker => widget.worker ?? SpaceWorker.instance;
  late bool _working = _worker.running;

  // A tool can have been installed while RARM was in the background.
  late final _lifecycle = AppLifecycleListener(onResume: _load);

  @override
  void initState() {
    super.initState();
    _lifecycle;
    widget.library.addListener(_loadSoon);
    widget.library.history.addListener(_loadSoon);
    _worker.addListener(_onWorker);
    _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _soon?.cancel();
    widget.library.removeListener(_loadSoon);
    widget.library.history.removeListener(_loadSoon);
    _worker.removeListener(_onWorker);
    super.dispose();
  }

  void _onWorker() {
    if (_working == _worker.running) return;
    setState(() => _working = _worker.running);
    _loadSoon();
  }

  // A scan saves one system after another.
  void _loadSoon() {
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 400), _load);
  }

  Future<void> _load() async {
    // It is read again when the job is through.
    if (_worker.running && _entries != null) return;
    final load = ++_loads;
    final lib = widget.library;
    await lib.history.load();
    final recorded = lib.history.entries.toList();
    final known = {
      for (final e in recorded)
        if (e.kind == HistoryKind.trimmed && e.undone == null) romPathKey(e.path),
    };
    final files = <String, String>{
      for (final s in await lib.summaries())
        for (final g in await lib.gamesFor(s.systemPath))
          if (!known.contains(romPathKey(g.filePath))) g.filePath: s.systemPath,
    };
    final (found, chdman, dolphin) = await (
      widget.trimmed(files),
      widget.findChdman(),
      widget.findDolphinTool(),
    ).wait;
    final ways = await widget.look([...found, ...recorded]);
    final roms =
        await romsByPath(lib, [for (final e in [...found, ...recorded]) e.systemPath]);
    if (!mounted || load != _loads) return;
    setState(() {
      _entries = [...recorded.reversed, ...found];
      _ways = ways;
      _roms = roms;
      _chdman = chdman != null;
      _dolphinTool = dolphin != null;
    });
  }

  /// Why [e] has to wait for a program, or null.
  String? _missingTool(HistoryEntry e) => _ways[e] != UndoWay.convertBack
      ? null
      : e.kind == HistoryKind.toChd
          ? (_chdman ? null : StorageStrings.needsChdman)
          : (_dolphinTool ? null : StorageStrings.needsDolphin);

  Future<void> _undo(HistoryEntry e) async {
    if (updateRunning(context, _worker)) return;
    final way = _ways[e]!;
    if (e.kind != HistoryKind.deleted) {
      final sure = await showDialog<bool>(
          context: context, builder: (_) => _UndoDialog(e, way));
      if (sure != true || !mounted) return;
    }
    final console = widget.consoleIds[e.systemPath] ??
        await ScanSettings.consoleIdForFolder(e.systemPath) ??
        0;
    // An update can have started while the window was open.
    if (!mounted || updateRunning(context, _worker)) return;
    final items = [
      SpaceItem([e.path], bytes: e.after, saving: 0, entry: e, way: way),
    ];
    await runSpaceJob(
        context,
        _worker,
        SpaceAdvice(
            systemPath: e.systemPath,
            consoleId: console,
            action: SpaceAction.undo,
            items: items),
        items);
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final all = _entries;
    if (all == null) return const Center(child: CircularProgressIndicator());
    if (all.isEmpty) {
      return Text(StorageStrings.historyEmpty,
          style: ui.body.copyWith(color: ui.muted));
    }
    final only = _only;
    final now = widget.now();
    final counts = {for (final f in _Filter.values) f: 0};
    for (final e in all) {
      counts.update(_Filter.of(e.kind), (n) => n + 1);
    }
    counts[_Filter.all] = all.length;
    final shown = [
      for (final e in all)
        if (_filter.has(e.kind) &&
            (only == null ||
                e.at != null &&
                    !e.at!.isBefore(only.$1) &&
                    e.at!.isBefore(only.$2)))
          e,
    ];
    final dated = all.where((e) => e.at != null);
    bool needs(HistoryKind kind, bool there) =>
        !there &&
        all.any((e) => e.kind == kind && _ways[e] == UndoWay.convertBack);
    final phone = !context.hasSideMenuLayout;
    // Repairing is rare, so it only takes a place when there is some.
    final filters = [
      for (final f in _Filter.values)
        if (f != _Filter.repaired || counts[f]! > 0) f,
    ];
    void pick(_Filter f) => setState(() => _filter = f);

    return LayoutBuilder(builder: (context, box) {
      final columns = box.maxWidth >= 960;
      final above = <Widget>[
        if (_worker.advice != null && !_working)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: SpaceFinished(
                worker: _worker,
                onShow: () => showSpaceResult(context, _worker)),
          ),
        _Timeline(
          entries: all,
          now: now,
          monthly: _monthly,
          only: _only,
          onScale: (m) => setState(() {
            _monthly = m;
            _only = null;
          }),
          onPick: (o) => setState(() => _only = o == _only ? null : o),
        ),
        const SizedBox(height: 14),
        if (phone)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final f in filters)
                  UiButton(
                    label: StorageStrings.filterCount(f.label, counts[f]!),
                    variant: f == _filter
                        ? UiButtonVariant.primary
                        : UiButtonVariant.secondary,
                    onPressed: () => pick(f),
                  ),
              ],
            ),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: UiSegmented<_Filter>(
              value: _filter,
              segments: [
                for (final f in filters) (value: f, label: f.label, icon: null),
              ],
              countOf: (f) => counts[f]!,
              onChanged: pick,
            ),
          ),
        if (only != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              spacing: 12,
              children: [
                Text(StorageStrings.only(_monthly
                    ? StorageStrings.monthLabel(only.$1)
                    : StorageStrings.dayLabel(only.$1, now))),
                UiButton(
                  label: StorageStrings.showAll,
                  variant: UiButtonVariant.secondary,
                  onPressed: () => setState(() => _only = null),
                ),
              ],
            ),
          ),
        if (needs(HistoryKind.toChd, _chdman))
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: ChdmanBox(onChosen: _load),
          ),
        if (needs(HistoryKind.toRvz, _dolphinTool))
          const Padding(
            padding: EdgeInsets.only(top: 14),
            child: DolphinBox(),
          ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text(StorageStrings.nothingOfKind,
                style: ui.body.copyWith(color: ui.muted)),
          )
        else if (columns)
          _HistoryHead(deleted: _filter == _Filter.deleted)
        else
          const SizedBox(height: 8),
      ];
      return ListView.builder(
        itemCount: above.length + shown.length + 1,
        itemBuilder: (_, i) {
          if (i < above.length) return above[i];
          i -= above.length;
          if (i == shown.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: dated.isEmpty
                  ? null
                  : Text(
                      StorageStrings.historySince(
                          StorageStrings.dayLabel(dated.last.at!, now)),
                      style: _small(ui)),
            );
          }
          final e = shown[i];
          return _HistoryRow(
            entry: e,
            system: widget.nameFor(e.systemPath),
            consoleId: widget.consoleIds[e.systemPath],
            rom: _roms[romPathKey(e.path)],
            date: e.at == null
                ? StorageStrings.earlier
                : StorageStrings.shortDay(e.at!, now),
            columns: columns,
            deleted: _filter == _Filter.deleted,
            undoable: _ways[e] != null,
            missingTool: _missingTool(e),
            onUndo: () => _undo(e),
          );
        },
      );
    });
  }
}

TextStyle _small(UiTokens ui) =>
    ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);

String _kindName(HistoryKind kind) => switch (kind) {
      HistoryKind.firstScan => StorageStrings.kindFirstScan,
      HistoryKind.added => StorageStrings.kindAdded,
      HistoryKind.deleted || HistoryKind.gone => StorageStrings.kindDeleted,
      HistoryKind.trimmed => StorageStrings.kindTrimmed,
      HistoryKind.fixed => StorageStrings.kindFixed,
      HistoryKind.toRvz || HistoryKind.toChd => StorageStrings.kindConverted,
      HistoryKind.combined => StorageStrings.kindCombined,
      HistoryKind.split => StorageStrings.kindSplit,
    };

/// Green for what came, red for what went, yellow for what was changed.
Color _colorOf(HistoryKind kind, UiTokens ui) => kind.removes
    ? ui.danger
    : kind.edits
        ? kNotice
        : kAdded;

/// More about [e] than its kind says.
String? _more(HistoryEntry e) {
  final name = p.basename(e.path);
  // An update or DLC has the game's name.
  final part = !e.kind.edits && isSwitchFile(name) && switchPart(name) != TitlePart.base
      ? switchPartLabels([name]).single
      : null;
  final what = switch (e.kind) {
    HistoryKind.gone => StorageStrings.notByRarm,
    HistoryKind.firstScan => StorageStrings.fileCount(e.count),
    HistoryKind.combined when e.from.length > 1 =>
      StorageStrings.intoOne(e.from.length),
    HistoryKind.toChd when e.from.isNotEmpty => StorageStrings.convertedFrom(
        StorageStrings.formats(e.from.keys),
        StorageStrings.withChdman),
    HistoryKind.toRvz when e.from.isNotEmpty => StorageStrings.convertedFrom(
        StorageStrings.formats(e.from.keys),
        StorageStrings.withDolphin),
    _ => null,
  };
  final all = [?part, ?what, if (e.undone != null) StorageStrings.undone];
  return all.isEmpty ? null : all.join(CommonStrings.listSep);
}

String _sizeOf(HistoryEntry e) => e.kind.removes
    ? formatBytes(e.before)
    : e.kind.edits && e.before != e.after
        ? StorageStrings.sizeChange(formatBytes(e.before), formatBytes(e.after))
        : formatBytes(e.after);

// The widths of the columns after the names.
const _sizeWidth = 190.0, _dateWidth = 94.0, _undoWidth = 84.0;

class _HistoryHead extends StatelessWidget {
  /// The columns of deleted files: their MD5 instead of what happened.
  final bool deleted;
  const _HistoryHead({required this.deleted});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    Widget name(String text) => Text(text, style: _small(ui));
    return Container(
      height: 46,
      alignment: Alignment.center,
      // Over what the rows say, past their colored edge.
      padding: const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: ui.hairline)),
      ),
      child: Row(
        children: [
          Expanded(flex: 6, child: name(StorageStrings.filesGame)),
          Expanded(flex: 4, child: name(StorageStrings.system)),
          Expanded(
            flex: 7,
            child: deleted
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Tooltip(
                        message: StorageStrings.md5Help,
                        child: name(StorageStrings.md5)))
                : name(StorageStrings.whatHappened),
          ),
          SizedBox(
            width: _sizeWidth,
            child: Text(StorageStrings.size,
                textAlign: TextAlign.right, style: _small(ui)),
          ),
          const SizedBox(width: 20),
          SizedBox(
              width: _dateWidth,
              child: name(
                  deleted ? StorageStrings.deletedOn : StorageStrings.date)),
          const SizedBox(width: _undoWidth),
        ],
      ),
    );
  }
}

/// One change to one game.
class _HistoryRow extends StatelessWidget {
  final HistoryEntry entry;
  final String system;
  final int? consoleId;
  final RomResult? rom;
  final String date;
  final bool columns, deleted, undoable;
  final String? missingTool;
  final VoidCallback onUndo;

  const _HistoryRow({
    required this.entry,
    required this.system,
    required this.consoleId,
    required this.rom,
    required this.date,
    required this.columns,
    required this.deleted,
    required this.undoable,
    required this.missingTool,
    required this.onUndo,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final e = entry;
    final color = _colorOf(e.kind, ui);
    // Readable on the page in every palette.
    final ink = Color.lerp(color, ui.text, 0.45)!;
    final muted = ui.body.copyWith(color: ui.muted);
    final strong = ui.body.copyWith(fontWeight: FontWeight.w600);
    final name =
        e.kind == HistoryKind.firstScan ? system : gameFileName(e.path);
    final more = _more(e);
    final size = Text(_sizeOf(e),
        textAlign: TextAlign.right,
        maxLines: 1,
        style: ui.mono.copyWith(fontWeight: FontWeight.w700));
    final undo = !undoable
        ? null
        : Tooltip(
            message: missingTool ?? '',
            child: Semantics(
              button: true,
              enabled: missingTool == null,
              label: StorageStrings.undoButton(StorageStrings.undo, name),
              onTap: missingTool == null ? onUndo : null,
              excludeSemantics: true,
              child: UiButton(
                label: StorageStrings.undo,
                variant: UiButtonVariant.secondary,
                onPressed: missingTool == null ? onUndo : null,
              ),
            ),
          );
    final picture = e.kind == HistoryKind.firstScan
        ? GamePicture(path: e.systemPath, consoleId: consoleId)
        : GamePicture(
            path: e.path,
            consoleId: consoleId,
            rom: rom,
            width: columns ? 56 : 44);
    final md5 = Tooltip(
      message: p.basename(e.path),
      child: Text(e.md5 ?? StorageStrings.md5Unknown, style: muted),
    );

    return Container(
      constraints: BoxConstraints(minHeight: columns ? 56 : 68),
      padding: const EdgeInsets.only(left: 10, top: 6, bottom: 6),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: color, width: 4),
          bottom: BorderSide(color: ui.hairline),
        ),
      ),
      child: columns
          ? Row(
              children: [
                Expanded(
                  flex: 6,
                  child: Row(
                    children: [
                      picture,
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: strong),
                      ),
                      const SizedBox(width: 12),
                    ],
                  ),
                ),
                Expanded(
                    flex: 4,
                    child: Text(system,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted)),
                Expanded(
                  flex: 7,
                  child: deleted
                      ? Align(alignment: Alignment.centerLeft, child: md5)
                      : Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.14),
                                borderRadius: ui.roundSm,
                              ),
                              child: Text(_kindName(e.kind),
                                  style: ui.body.copyWith(
                                      fontSize: 13,
                                      height: 18 / 13,
                                      fontWeight: FontWeight.w600,
                                      color: ink)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(more ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: muted),
                            ),
                          ],
                        ),
                ),
                SizedBox(width: _sizeWidth, child: size),
                const SizedBox(width: 20),
                SizedBox(
                    width: _dateWidth,
                    child: e.at == null
                        ? Tooltip(
                            message: StorageStrings.earlierHelp,
                            child: Text(date, style: muted))
                        : Text(date, style: muted)),
                SizedBox(width: _undoWidth, child: undo),
              ],
            )
          : Row(
              children: [
                picture,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: strong),
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(
                              text: _kindName(e.kind),
                              style: TextStyle(
                                  color: ink, fontWeight: FontWeight.w600)),
                          for (final part in [date, ?more])
                            TextSpan(text: '${CommonStrings.listSep}$part'),
                        ]),
                        style: _small(ui),
                      ),
                      if (deleted) md5,
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                undo ?? size,
              ],
            ),
    );
  }
}

/// Says what undoing does before it is done.
class _UndoDialog extends StatelessWidget {
  final HistoryEntry entry;
  final UndoWay way;
  const _UndoDialog(this.entry, this.way);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final e = entry;
    final (texts, needs) = switch (way) {
      UndoWay.spaceBack => ([StorageStrings.undoSpaceBack], e.before - e.after),
      UndoWay.split => ([StorageStrings.undoSplit], e.after),
      UndoWay.fromBin => ([StorageStrings.undoFromBin], 0),
      UndoWay.convertBack when e.kind == HistoryKind.toChd => (
          [StorageStrings.undoChd, StorageStrings.chdmanLimit],
          e.before
        ),
      UndoWay.convertBack => ([StorageStrings.undoRvz], e.before),
    };
    return UiDialog(
      title: StorageStrings.undoTitle,
      width: 520,
      actions: [
        UiButton(
          label: LibraryStrings.cancelButton,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context),
        ),
        UiButton(
          label: StorageStrings.undo,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(gameFileName(e.path),
              style: ui.body.copyWith(fontWeight: FontWeight.w600)),
          for (final text in [
            ...texts,
            if (needs > 0) StorageStrings.needsSpace(formatBytes(needs)),
          ])
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(text, style: ui.body),
            ),
        ],
      ),
    );
  }
}

/// How many files came and were changed (up) and went (down), per day or month.
/// A bar shows only its own changes in the list below.
class _Timeline extends StatelessWidget {
  final List<HistoryEntry> entries;
  final DateTime now;
  final bool monthly;
  final (DateTime, DateTime)? only;
  final ValueChanged<bool> onScale;
  final ValueChanged<(DateTime, DateTime)> onPick;

  const _Timeline({
    required this.entries,
    required this.now,
    required this.monthly,
    required this.only,
    required this.onScale,
    required this.onPick,
  });

  /// The bars of the tallest day up and the deepest one down share this.
  static const _plot = 98.0;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    // Calendar arithmetic, as a day isn't always 24 hours.
    final spans = [
      for (var i = monthly ? 11 : 29; i >= 0; i--)
        monthly
            ? (DateTime(now.year, now.month - i), DateTime(now.year, now.month - i + 1))
            : (
                DateTime(now.year, now.month, now.day - i),
                DateTime(now.year, now.month, now.day - i + 1)
              ),
    ];
    List<int> zeros() => List.filled(spans.length, 0);
    final came = zeros(), went = zeros(), edited = zeros();
    for (final e in entries) {
      final at = e.at;
      // Taken back: nothing changed in the end.
      if (at == null || e.undone != null || e.kind == HistoryKind.firstScan) {
        continue;
      }
      final i = spans.indexWhere((s) => !at.isBefore(s.$1) && at.isBefore(s.$2));
      if (i < 0) continue;
      (e.kind.removes ? went : e.kind.edits ? edited : came)[i]++;
    }
    int sum(List<int> all) => all.fold(0, (s, n) => s + n);
    final up = [for (var i = 0; i < spans.length; i++) came[i] + edited[i]]
        .reduce(math.max);
    final down = went.reduce(math.max);
    final empty = up + down == 0;
    // One file among hundreds still shows.
    double high(int n) => n == 0 ? 0 : math.max(3, _plot * n / (up + down));
    final top = [
      for (var i = 0; i < spans.length; i++) high(came[i]) + high(edited[i]) + 2,
    ].reduce(math.max);
    final bottom = high(down);
    String label((DateTime, DateTime) s) => monthly
        ? StorageStrings.monthLabel(s.$1)
        : StorageStrings.dayLabel(s.$1, now);

    Widget bar(int n, Color color, {bool up = false, bool down = false}) =>
        FractionallySizedBox(
          widthFactor: 0.74,
          child: Container(
            height: high(n),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(up ? 3 : 0),
                bottom: Radius.circular(down ? 3 : 0),
              ),
            ),
          ),
        );

    Widget slot(int i) {
      final span = spans[i];
      final column = Container(
        color: only == span ? ui.surfaceAlt : Colors.transparent,
        child: Column(
          children: [
            SizedBox(
              height: top,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (edited[i] > 0) bar(edited[i], kNotice, up: true),
                  if (edited[i] > 0 && came[i] > 0) const SizedBox(height: 2),
                  if (came[i] > 0) bar(came[i], kAdded, up: edited[i] == 0),
                ],
              ),
            ),
            Container(height: 1, color: ui.border),
            SizedBox(
              height: bottom,
              child: Align(
                alignment: Alignment.topCenter,
                child: went[i] == 0 ? null : bar(went[i], ui.danger, down: true),
              ),
            ),
          ],
        ),
      );
      if (came[i] + went[i] + edited[i] == 0) return column;
      final text = StorageStrings.barTooltip(
          label(span), came[i], went[i], edited[i]);
      return Tooltip(
        message: text,
        child: Semantics(
          button: true,
          selected: only == span,
          child: UiFocusable(
            onPressed: () => onPick(span),
            borderRadius: ui.roundSm,
            flourish: FocusFlourish.none,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onPick(span),
                child: column,
              ),
            ),
          ),
        ),
      );
    }

    Widget key(Color color, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 6),
            Text(text, style: _small(ui)),
          ],
        );

    final legend = [
      key(kAdded, StorageStrings.addedCount(sum(came))),
      key(ui.danger, StorageStrings.deletedCount(sum(went))),
      key(kNotice, StorageStrings.editedCount(sum(edited))),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ui.surface,
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!context.hasSideMenuLayout)
            // No room for the title and the longer view.
            Wrap(
              spacing: 16,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              children: legend,
            )
          else
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 20,
                    runSpacing: 6,
                    children: [
                      Text(StorageStrings.changes,
                          style:
                              ui.body.copyWith(fontWeight: FontWeight.w600)),
                      ...legend,
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                UiSegmented<bool>(
                  value: monthly,
                  segments: const [
                    (value: false, label: StorageStrings.days, icon: null),
                    (value: true, label: StorageStrings.months, icon: null),
                  ],
                  onChanged: onScale,
                ),
              ],
            ),
          const SizedBox(height: 8),
          if (empty)
            Text(StorageStrings.noChartChanges, style: _small(ui))
          else ...[
            Row(
              children: [
                for (var i = 0; i < spans.length; i++) Expanded(child: slot(i)),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(builder: (_, box) {
              // A label a week, or as few as a phone has room for.
              final step = monthly ? 3 : 7;
              final wide = box.maxWidth >= 560;
              return SizedBox(
                height: 20,
                child: Stack(
                  children: [
                    for (var i = 0; i < spans.length - step / 2; i += step)
                      if (wide || i == 0)
                        Positioned(
                          left: box.maxWidth * i / spans.length,
                          child: Text(_short(spans[i].$1), style: _small(ui)),
                        ),
                    Positioned(
                        right: 0,
                        child: Text(_short(spans.last.$1), style: _small(ui))),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  String _short(DateTime d) => monthly
      ? StorageStrings.monthLabel(d)
      : StorageStrings.shortDay(d, now);
}
