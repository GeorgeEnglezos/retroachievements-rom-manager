import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/folder_stats.dart' show formatBytes;
import '../models/rom_result.dart';
import '../services/disc_decompressor.dart';
import '../services/disc_tools.dart';
import '../services/free_space.dart';
import '../services/game_lookup.dart' show romsByPath;
import '../services/library.dart';
import '../services/scraper/rom_path_key.dart';
import '../services/space_finder.dart';
import '../services/space_worker.dart';
import '../services/switch_grouping.dart' show switchVersionName;
import '../services/switch_keys.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'confirm_recycle_dialog.dart';
import 'game_picture.dart';
import 'space_boxes.dart';
import 'space_dialogs.dart';
import 'ui/ui_button.dart';
import 'ui/ui_checkbox.dart';
import 'ui/ui_focusable.dart';

/// The tools this device has, in the order they are listed. Converting needs a
/// computer.
List<SpaceAction> romTools() => [
      SpaceAction.combine,
      if (DiscDecompressor.isSupportedPlatform) ...[
        SpaceAction.toChd,
        SpaceAction.toRvz,
      ],
      SpaceAction.trim,
      SpaceAction.oldUpdates,
      SpaceAction.fixMark,
    ];

({IconData icon, String name, String about}) _tool(SpaceAction action) =>
    switch (action) {
      SpaceAction.toChd => (
          icon: Icons.album_outlined,
          name: StorageStrings.convertHeading(StorageStrings.chd),
          about: StorageStrings.chdAbout
        ),
      SpaceAction.toRvz => (
          icon: Icons.album_outlined,
          name: StorageStrings.convertHeading(StorageStrings.rvz),
          about: StorageStrings.rvzAbout
        ),
      SpaceAction.trim => (
          icon: Icons.content_cut,
          name: StorageStrings.trim,
          about: StorageStrings.trimAbout
        ),
      SpaceAction.oldUpdates => (
          icon: Icons.history,
          name: StorageStrings.oldUpdatesTool,
          about: StorageStrings.oldUpdatesAbout
        ),
      SpaceAction.fixMark => (
          icon: Icons.build_outlined,
          name: StorageStrings.repairTool,
          about: StorageStrings.repairAbout
        ),
      _ => (
          icon: Icons.account_tree_outlined,
          name: StorageStrings.combine,
          about: StorageStrings.combineAbout
        ),
    };

String romToolName(SpaceAction action) => _tool(action).name;

/// "ROM tools" on the Storage page: what RARM can do to the files of the
/// library. The tools are on the left and the games of the open one beside
/// them; a phone shows one of the two.
class RomToolsPanel extends StatefulWidget {
  final Library library;
  final List<SpaceAdvice> advice;
  final String Function(String path) nameFor;

  /// The open tool. Null opens the first one with games, or none on a phone.
  final SpaceAction? open;
  final ValueChanged<SpaceAction> onOpen;

  /// The keys file is another one, so the files have to be read again.
  final VoidCallback onKeysChanged;

  // Replaced by tests; the app uses the real ones.
  final SpaceWorker? worker;
  final Future<String?> Function() findChdman;
  final Future<String?> Function() findDolphinTool;
  final Future<int?> Function(String path) findFreeSpace;

  const RomToolsPanel({
    super.key,
    required this.library,
    required this.advice,
    required this.nameFor,
    required this.open,
    required this.onOpen,
    required this.onKeysChanged,
    this.worker,
    this.findChdman = chdmanPath,
    this.findDolphinTool = DiscDecompressor.resolveToolPath,
    this.findFreeSpace = freeSpace,
  });

  @override
  State<RomToolsPanel> createState() => _RomToolsPanelState();
}

/// A row of the open tool: one game, or one old update.
typedef _Row = ({SpaceAdvice advice, SpaceItem item});

class _RomToolsPanelState extends State<RomToolsPanel> {
  // Assumed there until looked up, so nothing flashes up and away.
  bool _chdman = true, _dolphinTool = true;
  String? _keys;

  /// The room on the drive of each system that has games to combine.
  Map<String, int?> _free = const {};
  Map<String, RomResult> _roms = const {};

  /// The ticked rows, by [_id]: the lists are read again after every job.
  final _ticked = <String>{};

  // A tool can have been installed while RARM was in the background.
  late final _lifecycle = AppLifecycleListener(onResume: _look);

  SpaceWorker get _worker => widget.worker ?? SpaceWorker.instance;

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _look();
    _loadRoms();
  }

  @override
  void didUpdateWidget(RomToolsPanel old) {
    super.didUpdateWidget(old);
    if (identical(old.advice, widget.advice)) return;
    _look();
    _loadRoms();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final systems = {
      for (final a in widget.advice)
        if (a.action == SpaceAction.combine) a.systemPath,
    };
    final (chdman, dolphin, keys, free) = await (
      widget.findChdman(),
      widget.findDolphinTool(),
      switchKeysPath(),
      Future.wait([
        for (final s in systems)
          widget.findFreeSpace(s).then((free) => MapEntry(s, free)),
      ]),
    ).wait;
    if (!mounted) return;
    setState(() {
      _chdman = chdman != null;
      _dolphinTool = dolphin != null;
      _keys = keys;
      _free = Map.fromEntries(free);
    });
  }

  Future<void> _loadRoms() async {
    final roms = await romsByPath(
        widget.library, [for (final a in widget.advice) a.systemPath]);
    if (mounted) setState(() => _roms = roms);
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  /// What [action] can be done to, without what is in the queue for it.
  List<_Row> _rowsOf(SpaceAction action) => [
        for (final a in widget.advice)
          if (a.action == action)
            for (final item in a.items)
              // Old updates are chosen one by one.
              for (final one in action == SpaceAction.oldUpdates
                  ? [for (final o in item.old) SpaceItem.oldUpdates([o])]
                  : [item])
                if (!_worker.has(action, one)) (advice: a, item: one),
      ];

  static String _id(_Row r) =>
      '${r.advice.action.name}|${romPathKey(r.item.path)}';

  /// The room for the new files of [advice]; null when it isn't known, or
  /// doesn't matter.
  int? _room(SpaceAdvice advice) => switch (_free[advice.systemPath]) {
        final free? when advice.action == SpaceAction.combine =>
          math.max(0, free - spareRoom),
        _ => null,
      };

  bool _fits(_Row r) => switch (_room(r.advice)) {
        final room? => r.item.needs <= room,
        null => true,
      };

  /// The systems whose drive has no room for all their [rows].
  List<SpaceAdvice> _tooMuch(List<_Row> rows) => [
        for (final a in {for (final r in rows) r.advice})
          if (_room(a) case final room?
              when rows
                      .where((r) => r.advice == a)
                      .fold(0, (s, r) => s + r.item.needs) >
                  room)
            a,
      ];

  /// Ticks all [rows], or as many as there is room for, the smallest first:
  /// what goes to the Recycle Bin still takes its space.
  void _tickAll(List<_Row> rows) {
    final left = <SpaceAdvice, int>{};
    for (final r in [...rows]
      ..sort((a, b) => a.item.needs.compareTo(b.item.needs))) {
      final room = _room(r.advice);
      if (room != null) {
        final now = (left[r.advice] ?? room) - r.item.needs;
        if (now < 0) continue;
        left[r.advice] = now;
      }
      _ticked.add(_id(r));
    }
  }

  Future<void> _start(SpaceAction action, List<_Row> rows) async {
    if (updateRunning(context, _worker)) return;
    // Without a bin there is no way back.
    if (action == SpaceAction.oldUpdates &&
        Platform.isAndroid &&
        !await _sure(rows)) {
      return;
    }
    if (!mounted || updateRunning(context, _worker)) return;
    setState(() => _ticked.removeAll(rows.map(_id)));
    await runSpaceJobs(context, _worker, [
      for (final a in {for (final r in rows) r.advice})
        (a, [for (final r in rows) if (r.advice == a) r.item]),
    ]);
  }

  Future<bool> _sure(List<_Row> rows) => confirmRecycleFiles(context, [
        for (final r in rows)
          (name: p.basename(r.item.path), size: r.item.bytes),
      ]);

  Future<void> _chooseKeys() async {
    final String? path;
    try {
      path =
          (await FilePicker.pickFile(dialogTitle: StorageStrings.chooseKeys))
              ?.path;
    } catch (_) {
      if (mounted) _snack(SettingsStrings.filePickerFailed);
      return;
    }
    if (path == null) return;
    final good = await chooseSwitchKeys(path);
    if (!mounted) return;
    if (!good) return _snack(StorageStrings.noKeysInside);
    _snack(StorageStrings.keysReady);
    setState(() => _keys = path);
    widget.onKeysChanged();
  }

  Future<void> _forgetKeys() async {
    await chooseSwitchKeys(null);
    if (!mounted) return;
    setState(() => _keys = null);
    widget.onKeysChanged();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: _worker, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final phone = !context.hasSideMenuLayout;
    final counts = {for (final a in romTools()) a: _rowsOf(a).length};
    final finished = _worker.advice != null && !_worker.running
        ? Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: SpaceFinished(
                worker: _worker,
                onShow: () => showSpaceResult(context, _worker)),
          )
        : null;
    if (phone) {
      final open = widget.open;
      if (open != null) return _games(context, open);
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          ?finished,
          for (final MapEntry(key: a, value: n) in counts.entries)
            _ToolRow(
                action: a, count: n, onTap: () => widget.onOpen(a), phone: true),
          if (!DiscDecompressor.isSupportedPlatform)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(StorageStrings.convertOnComputer, style: _small(context)),
            ),
        ],
      );
    }
    final open = widget.open ??
        counts.entries.where((e) => e.value > 0).firstOrNull?.key ??
        counts.keys.first;
    return LayoutBuilder(builder: (context, box) {
      final ui = context.ui;
      final narrow = box.maxWidth < 900;
      final list = Container(
        width: narrow ? 220 : 330,
        decoration: BoxDecoration(
          color: ui.surface,
          borderRadius: ui.roundMd,
          border: Border.all(color: ui.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, MapEntry(key: a, value: n)) in counts.entries.indexed)
              _ToolRow(
                action: a,
                count: n,
                selected: a == open,
                last: i == counts.length - 1,
                short: narrow,
                onTap: () => widget.onOpen(a),
              ),
          ],
        ),
      );
      return _games(
        context,
        open,
        top: finished,
        beside: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 20, bottom: 20), child: list),
        columns: box.maxWidth >= 1000,
      );
    });
  }

  /// The games of [action], with the tools [beside] them on a computer and what
  /// to do with the ticked ones at the bottom.
  Widget _games(BuildContext context, SpaceAction action,
      {Widget? top, Widget? beside, bool columns = false}) {
    final phone = beside == null;
    final rows = _rowsOf(action);
    final possible = rows.where(_fits).toList();
    final ticked = [
      for (final r in possible)
        if (_ticked.contains(_id(r))) r,
    ];
    final leftOut = <LeftOut, int>{};
    for (final a in widget.advice) {
      if (a.action != action) continue;
      a.leftOut.forEach((why, n) =>
          leftOut.update(why, (all) => all + n, ifAbsent: () => n));
    }
    final needsTool = action == SpaceAction.toChd && !_chdman ||
        action == SpaceAction.toRvz && !_dolphinTool;
    final muted = context.ui.body.copyWith(color: context.ui.muted);

    final above = <Widget>[
      ?top,
      _heading(context, action, phone),
      if (action == SpaceAction.toChd && !_chdman) ...[
        const SizedBox(height: 12),
        ChdmanBox(onChosen: _look),
      ],
      if (action == SpaceAction.toRvz && !_dolphinTool) ...[
        const SizedBox(height: 12),
        const DolphinBox(),
      ],
      const SizedBox(height: 6),
      if (rows.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(StorageStrings.toolEmpty, style: muted),
        )
      else
        _HeadRow(
          action: action,
          columns: columns,
          value: ticked.isEmpty
              ? false
              : ticked.length == possible.length
                  ? true
                  : null,
          onChanged: possible.isEmpty
              ? null
              : (on) => setState(() => on
                  ? _tickAll(possible)
                  : _ticked.removeAll(rows.map(_id))),
        ),
    ];
    final below = [
      for (final MapEntry(key: why, value: n) in leftOut.entries)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
              why == LeftOut.idUnknown
                  ? StorageStrings.fileLeftOut(n)
                  : StorageStrings.leftOut(n, leftOutReason(why)),
              style: _small(context)),
        ),
      const SizedBox(height: 20),
    ];
    final list = ListView.builder(
      padding: phone
          ? const EdgeInsets.fromLTRB(16, 12, 16, 0)
          : const EdgeInsets.fromLTRB(0, 20, 24, 0),
      itemCount: above.length + rows.length + below.length,
      itemBuilder: (_, i) {
        if (i < above.length) return above[i];
        i -= above.length;
        if (i >= rows.length) return below[i - rows.length];
        final r = rows[i];
        return _GameRow(
          key: ValueKey(_id(r)),
          advice: r.advice,
          item: r.item,
          system: widget.nameFor(r.advice.systemPath),
          rom: _roms[romPathKey(r.item.path)],
          columns: columns,
          fits: _fits(r),
          ticked: _ticked.contains(_id(r)),
          onChanged: (on) => setState(
              () => on ? _ticked.add(_id(r)) : _ticked.remove(_id(r))),
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: phone
              ? list
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(width: 29),
                    beside,
                    const SizedBox(width: 28),
                    Expanded(child: list),
                  ],
                ),
        ),
        if (!phone || ticked.isNotEmpty)
          _ActionBar(
            action: action,
            items: [for (final r in ticked) r.item],
            warning: switch (_tooMuch(ticked).firstOrNull) {
              final a? => StorageStrings.notEnoughRoom(
                  formatBytes(ticked
                      .where((r) => r.advice == a)
                      .fold(0, (s, r) => s + r.item.needs)),
                  formatBytes(_free[a.systemPath]!)),
              null => null,
            },
            phone: phone,
            onPressed: ticked.isEmpty || needsTool
                ? null
                : () => _start(action, ticked),
          ),
      ],
    );
  }

  /// What the tool does, and the program or file of the user's it works with.
  Widget _heading(BuildContext context, SpaceAction action, bool phone) {
    final ui = context.ui;
    final muted = ui.body.copyWith(color: ui.muted);
    final more = [
      if (action.converts) StorageStrings.checkEmulator(formatOf(action)),
      if (action.converts) StorageStrings.convertShortcuts,
      if (action == SpaceAction.combine &&
          _rowsOf(action)
              .any((r) => p.extension(r.item.path).toLowerCase() == '.xci'))
        StorageStrings.flashCartridges,
    ];
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The phone's header says it.
        if (!phone)
          Text(_tool(action).name,
              style: ui.body.copyWith(
                  fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w600)),
        Text(
            switch (action) {
              SpaceAction.trim => StorageStrings.trimIntro,
              SpaceAction.fixMark => StorageStrings.fixIntro,
              SpaceAction.oldUpdates => StorageStrings.oldUpdatesIntro,
              SpaceAction.toChd || SpaceAction.toRvz =>
                StorageStrings.convertIntro,
              _ => StorageStrings.combineIntro,
            },
            style: muted),
        if (more.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(more.join(' '), style: _small(context)),
        ],
      ],
    );
    final side = switch (action) {
      SpaceAction.toChd when _chdman => [
          Text(StorageStrings.usesChdman, style: _small(context)),
          ChdmanButton(onChosen: _look),
        ],
      SpaceAction.toRvz when _dolphinTool => [
          Text(StorageStrings.usesDolphin, style: _small(context)),
        ],
      SpaceAction.combine => [
          Tooltip(
            message: StorageStrings.keysHelp,
            child: Text(
                _keys == null
                    ? StorageStrings.keysOptional
                    : StorageStrings.keysUsed,
                style: _small(context)),
          ),
          UiButton(
            label: _keys == null
                ? StorageStrings.chooseFile
                : StorageStrings.change,
            tooltip: StorageStrings.keysHelp,
            variant: UiButtonVariant.secondary,
            onPressed: _worker.running ? null : _chooseKeys,
          ),
          if (_keys != null)
            UiButton(
              label: StorageStrings.forget,
              tooltip: StorageStrings.forgetHelp,
              variant: UiButtonVariant.secondary,
              onPressed: _worker.running ? null : _forgetKeys,
            ),
        ],
      _ => const <Widget>[],
    };
    if (side.isEmpty) return text;
    final tools = Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: side);
    return LayoutBuilder(
      builder: (_, box) => box.maxWidth < 640
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [text, const SizedBox(height: 10), tools])
          : Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: 24),
                tools,
              ],
            ),
    );
  }
}

TextStyle _small(BuildContext context) => context.ui.body
    .copyWith(fontSize: 13, height: 18 / 13, color: context.ui.muted);

/// One of the tools, with how many games it is for.
class _ToolRow extends StatelessWidget {
  final SpaceAction action;
  final int count;
  final bool selected, last, phone, short;
  final VoidCallback onTap;

  const _ToolRow({
    required this.action,
    required this.count,
    required this.onTap,
    this.selected = false,
    this.last = false,
    this.phone = false,
    this.short = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final tool = _tool(action);
    return Semantics(
      button: true,
      selected: selected,
      child: UiFocusable(
        onPressed: onTap,
        borderRadius: context.ui.roundSm,
        flourish: FocusFlourish.none,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: BoxConstraints(minHeight: phone ? 72 : 60),
              padding: EdgeInsets.symmetric(
                  horizontal: phone ? 0 : 14, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? ui.surfaceAlt : null,
                border: last
                    ? null
                    : Border(bottom: BorderSide(color: ui.hairline)),
              ),
              child: Row(
                children: [
                  Icon(tool.icon, size: 20, color: selected ? ui.text : ui.muted),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tool.name,
                            style: ui.body
                                .copyWith(fontWeight: FontWeight.w600)),
                        if (!short) Text(tool.about, style: _small(context)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text('$count',
                      style: ui.mono.copyWith(
                          fontWeight:
                              count == 0 ? FontWeight.w400 : FontWeight.w700,
                          color: count == 0 ? ui.muted : ui.text)),
                  if (phone) ...[
                    const SizedBox(width: 12),
                    Icon(Icons.chevron_right, size: 18, color: ui.muted),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The names of the number columns of [action], the last one bold.
List<String> _columnsOf(SpaceAction action) => switch (action) {
      SpaceAction.combine => [
          StorageStrings.files,
          StorageStrings.now,
          StorageStrings.after,
        ],
      SpaceAction.toChd || SpaceAction.toRvz => [
          StorageStrings.now,
          StorageStrings.afterAbout,
          StorageStrings.saves,
        ],
      SpaceAction.trim => [
          StorageStrings.now,
          StorageStrings.after,
          StorageStrings.saves,
        ],
      _ => [StorageStrings.size],
    };

List<String> _numbers(SpaceAction action, SpaceItem item) => switch (action) {
      SpaceAction.combine => [
          StorageStrings.filesToOne(item.files.length),
          formatBytes(item.bytes),
          formatBytes(item.needs),
        ],
      SpaceAction.toChd || SpaceAction.toRvz || SpaceAction.trim => [
          formatBytes(item.bytes),
          formatBytes(item.needs),
          formatBytes(item.saving),
        ],
      _ => [formatBytes(item.bytes)],
    };

double _columnWidth(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(104);

class _HeadRow extends StatelessWidget {
  final SpaceAction action;
  final bool columns;
  final bool? value;
  final ValueChanged<bool>? onChanged;
  const _HeadRow(
      {required this.action,
      required this.columns,
      required this.value,
      required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final names = _columnsOf(action);
    final tap = onChanged == null ? null : () => onChanged!(value != true);
    return Semantics(
      checked: value == true,
      mixed: value == null,
      button: true,
      label: StorageStrings.allGames,
      onTap: tap,
      excludeSemantics: true,
      child: UiFocusable(
        onPressed: tap,
        borderRadius: context.ui.roundSm,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tap,
          child: Container(
            constraints: BoxConstraints(minHeight: context.controlHeight),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: ui.hairline)),
            ),
            child: Row(
              children: [
                if (value == null)
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                        color: ui.primary,
                        borderRadius: BorderRadius.circular(3)),
                    child: Icon(Icons.remove, size: 13, color: ui.onPrimary),
                  )
                else
                  UiCheckbox(checked: value!),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                      action == SpaceAction.oldUpdates
                          ? StorageStrings.filesUpdate
                          : StorageStrings.filesGame,
                      style: _small(context)),
                ),
                for (final name in columns ? names : [names.last])
                  SizedBox(
                    width: _columnWidth(context),
                    child: Text(name,
                        textAlign: TextAlign.right, style: _small(context)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GameRow extends StatelessWidget {
  final SpaceAdvice advice;
  final SpaceItem item;
  final String system;
  final RomResult? rom;
  final bool columns, fits, ticked;
  final ValueChanged<bool> onChanged;

  const _GameRow({
    super.key,
    required this.advice,
    required this.item,
    required this.system,
    required this.rom,
    required this.columns,
    required this.fits,
    required this.ticked,
    required this.onChanged,
  });

  String get _about {
    final what = switch (advice.action) {
      SpaceAction.combine => combinedHolds(item),
      SpaceAction.oldUpdates => StorageStrings.replacedBy(
          switchVersionName(p.basename(item.path)) ??
              'v${item.old.single.version ~/ 65536}',
          item.old.single.newer),
      SpaceAction.toChd || SpaceAction.toRvz => [
          system,
          StorageStrings.formats(item.files),
        ].join(CommonStrings.listSep),
      _ => system,
    };
    return fits
        ? what
        : StorageStrings.tooBig(what, formatBytes(item.needs));
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final phone = !context.hasSideMenuLayout;
    final numbers = _numbers(advice.action, item);
    final tap = fits ? () => onChanged(!ticked) : null;
    return Semantics(
      checked: ticked,
      enabled: fits,
      child: UiFocusable(
        onPressed: tap,
        borderRadius: context.ui.roundSm,
        flourish: FocusFlourish.none,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: tap,
            child: Opacity(
              opacity: fits ? 1 : 0.55,
              child: Container(
                constraints: BoxConstraints(minHeight: phone ? 66 : 56),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: ui.hairline)),
                ),
                child: Row(
                  children: [
                    UiCheckbox(checked: ticked),
                    SizedBox(width: phone ? 12 : 14),
                    GamePicture(
                        path: item.path,
                        consoleId: advice.consoleId,
                        rom: rom,
                        width: phone ? 44 : 56),
                    SizedBox(width: phone ? 12 : 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(gameFileName(item.path),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.body
                                  .copyWith(fontWeight: FontWeight.w600)),
                          Text(_about,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: _small(context)),
                        ],
                      ),
                    ),
                    if (columns)
                      for (final (i, n) in numbers.indexed)
                        SizedBox(
                          width: _columnWidth(context),
                          child: Text(n,
                              textAlign: TextAlign.right,
                              style: i == numbers.length - 1
                                  ? ui.mono
                                      .copyWith(fontWeight: FontWeight.w700)
                                  : ui.body.copyWith(color: ui.muted)),
                        )
                    else ...[
                      const SizedBox(width: 12),
                      Text(numbers.last,
                          style:
                              ui.mono.copyWith(fontWeight: FontWeight.w700)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What is ticked, what becomes of the old files, and the button that starts.
class _ActionBar extends StatelessWidget {
  final SpaceAction action;
  final List<SpaceItem> items;
  final String? warning;
  final bool phone;
  final VoidCallback? onPressed;

  const _ActionBar({
    required this.action,
    required this.items,
    required this.warning,
    required this.phone,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final n = items.length;
    final saving = formatBytes(items.fold(0, (s, i) => s + i.saving));
    final chosen = switch (action) {
      SpaceAction.oldUpdates => StorageStrings.updatesSelected(n, saving),
      SpaceAction.combine || SpaceAction.fixMark =>
        StorageStrings.gamesSelected(n),
      _ => StorageStrings.gamesSelected(n,
          saves: n == 0
              ? null
              : action.converts ? StorageStrings.about(saving) : saving),
    };
    // Android has no bin; elsewhere it depends on the drive.
    final after = Platform.isAndroid
        ? switch (action) {
            SpaceAction.oldUpdates => StorageStrings.noBinUpdates,
            SpaceAction.combine => StorageStrings.noBinCombine,
            _ => null,
          }
        : switch (action) {
            SpaceAction.oldUpdates => StorageStrings.binUpdates,
            SpaceAction.trim || SpaceAction.fixMark => null,
            _ => StorageStrings.binAfterCheck,
          };
    final note = warning ?? after;
    final noteText = note == null
        ? null
        : Text(note,
            style: warning == null
                ? _small(context)
                : _small(context).copyWith(color: ui.warning));
    final button = UiButton(
      label: switch (action) {
        SpaceAction.trim => StorageStrings.trimGames(n),
        SpaceAction.fixMark => StorageStrings.fixGames(n),
        SpaceAction.oldUpdates => StorageStrings.deleteUpdates(n),
        SpaceAction.combine => StorageStrings.combineGames(n),
        _ => StorageStrings.convertGames(n),
      },
      onPressed: warning == null ? onPressed : null,
    );
    return Container(
      padding: phone
          ? const EdgeInsets.fromLTRB(16, 12, 16, 12)
          : const EdgeInsets.fromLTRB(29, 14, 24, 14),
      decoration: BoxDecoration(
        color: ui.surface,
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (noteText != null) ...[noteText, const SizedBox(height: 10)],
                button,
              ],
            )
          : Row(
              children: [
                Text(n == 0 ? StorageStrings.nothingSelected : chosen,
                    style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 14),
                Expanded(child: noteText ?? const SizedBox()),
                const SizedBox(width: 14),
                button,
              ],
            ),
    );
  }
}
