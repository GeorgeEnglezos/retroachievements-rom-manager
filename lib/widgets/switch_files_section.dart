import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/folder_stats.dart' show formatBytes;
import '../services/free_space.dart';
import '../services/space_finder.dart';
import '../services/space_worker.dart';
import '../services/switch_grouping.dart';
import '../services/switch_keys.dart';
import '../services/switch_sets.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'space_dialogs.dart';
import 'ui/ui_button.dart';

/// The files of a Switch game on its page: what each one is, and a button to
/// put them in one file or to take that apart again. Only [single] for a game
/// that is one file as it came.
class SwitchFilesSection extends StatefulWidget {
  final List<String> paths;
  final double gap;
  final Widget single;

  /// The game's files after a change, the game first.
  final ValueChanged<List<String>> onChanged;

  // Replaced by tests; the app uses the real ones.
  final SpaceWorker? worker;
  final Future<SwitchOverview> Function(List<String> paths) look;
  final Future<int?> Function(String path) findFreeSpace;

  const SwitchFilesSection({
    super.key,
    required this.paths,
    required this.onChanged,
    this.gap = 16,
    this.single = const SizedBox.shrink(),
    this.worker,
    this.look = _overview,
    this.findFreeSpace = freeSpace,
  });

  @override
  State<SwitchFilesSection> createState() => _SwitchFilesSectionState();
}

/// With the user's own keys file, when there is one.
Future<SwitchOverview> _overview(List<String> paths) async {
  final keys = await switchKeysPath();
  return switchOverview(paths,
      keys: keys == null ? null : SwitchKeys.read(keys));
}

class _SwitchFilesSectionState extends State<SwitchFilesSection> {
  SwitchOverview? _now;
  late List<String> _paths = widget.paths;

  SpaceWorker get _worker => widget.worker ?? SpaceWorker.instance;

  /// How the last job went for this game.
  late SpaceResult? _result = _latest();

  SpaceResult? _latest() => _worker.results
      .where((r) => [...r.item.files, ...r.made].any(_paths.contains))
      .lastOrNull;

  bool _isHere(SpaceTask t) => t.item.files.any(_paths.contains);

  @override
  void initState() {
    super.initState();
    _worker.addListener(_onWorker);
    _look();
  }

  @override
  void dispose() {
    _worker.removeListener(_onWorker);
    super.dispose();
  }

  @override
  void didUpdateWidget(SwitchFilesSection old) {
    super.didUpdateWidget(old);
    // One of them was deleted on the page.
    if (!listEquals(old.paths, widget.paths) &&
        !listEquals(_paths, widget.paths)) {
      _paths = widget.paths;
      _look();
    }
  }

  Future<void> _look() async {
    try {
      final now = await widget.look(_paths);
      if (mounted) setState(() => _now = now);
    } catch (_) {
      // Gone or unreadable: the page does without.
    }
  }

  Future<void> _start(SpaceAction action, SpaceItem item) async {
    if (updateRunning(context, _worker)) return;
    if (action == SpaceAction.split) {
      final tidy = await askSplitNames(context);
      if (tidy == null || !mounted || updateRunning(context, _worker)) return;
      item = SpaceItem(item.files,
          bytes: item.bytes, saving: item.saving, tidyNames: tidy);
    } else if (action == SpaceAction.combine) {
      final free = await widget.findFreeSpace(p.dirname(item.path));
      if (!mounted) return;
      if (!await confirmCombine(context, item, free) || !mounted) return;
      if (updateRunning(context, _worker)) return;
    }
    final advice = SpaceAdvice(
      systemPath: p.dirname(item.path),
      consoleId: -1,
      action: action,
      items: [item],
    );
    await runSpaceJob(context, _worker, advice, [item]);
  }

  // Also for a job that was started on the Storage page.
  void _onWorker() {
    final result = _latest(), old = _result;
    setState(() => _result = result);
    if (result == null || identical(result, old) || !result.ok) return;
    _paths = result.made.isEmpty
        ? [
            for (final path in _paths)
              if (path == result.item.path || !result.item.files.contains(path))
                path,
          ]
        : result.made;
    widget.onChanged(_paths);
    _look();
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    if (now == null || (now.pieces.length < 2 && now.inside == null)) {
      return widget.single;
    }
    final ui = context.ui;
    final small = ui.body.copyWith(fontSize: 13, height: 18 / 13);
    final muted = small.copyWith(color: ui.muted);
    final inside = now.inside;
    final item = now.item;
    final old = {...?now.old?.files};
    final current = _worker.current;
    final busy = current != null && _isHere(current);
    final waits = !busy && _worker.waiting.any(_isHere);
    final done = _worker.progress;
    final updates = now.pieces.where((x) => x.part == TitlePart.update).length;
    final dlc = now.pieces.where((x) => x.part == TitlePart.dlc).toList();

    Widget row(String label, String? detail, int? size) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 64,
                  child: Text(label,
                      style: small.copyWith(fontWeight: FontWeight.w600))),
              Expanded(child: Text(detail ?? '', style: muted)),
              if (size != null) ...[
                const SizedBox(width: 12),
                Text(formatBytes(size), style: muted),
              ],
            ],
          ),
        );

    return Container(
      margin: EdgeInsets.only(top: widget.gap),
      padding: EdgeInsets.only(top: widget.gap),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(StorageStrings.files,
              {for (final x in now.pieces) p.dirname(x.path)}.join('\n'), null),
          for (final x in now.pieces)
            if (x.part == TitlePart.base)
              row(
                  inside != null
                      ? StorageStrings.oneFile
                      : StorageStrings.filesGame,
                  p.basename(x.path),
                  x.size)
            else if (x.part == TitlePart.update)
              row(
                  StorageStrings.filesUpdate,
                  [
                    ?switchVersionName(p.basename(x.path)),
                    if (old.contains(x.path))
                      StorageStrings.old
                    else if (updates > 1 && old.isNotEmpty)
                      StorageStrings.newest,
                  ].join(', '),
                  x.size),
          if (dlc.isNotEmpty)
            row(StorageStrings.filesDlc, StorageStrings.fileCount(dlc.length),
                dlc.fold<int>(0, (s, x) => s + x.size)),
          if (inside != null)
            row(
                StorageStrings.inside,
                StorageStrings.holds(
                  update: inside.any((c) => c.part == TitlePart.update),
                  updateVersion: switch (now.insideUpdate) {
                    final name? => switchVersionName(name),
                    null => null,
                  },
                  dlc: inside.where((c) => c.part == TitlePart.dlc).length,
                ),
                null),
          if (item != null) ...[
            const SizedBox(height: 10),
            UiButton(
              label: StorageStrings.combineOne,
              tooltip: StorageStrings.combineIntro,
              variant: UiButtonVariant.secondary,
              onPressed: busy || waits
                  ? null
                  : () => _start(SpaceAction.combine, item),
            ),
            if (old.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(StorageStrings.oldLeftOut, style: muted),
            ],
            if (now.why != null) ...[
              const SizedBox(height: 6),
              Text(StorageStrings.fileLeftOut(1), style: muted),
            ],
          ] else if (now.why case final why?) ...[
            const SizedBox(height: 6),
            Text(StorageStrings.cantCombine(leftOutReason(why)), style: muted),
          ],
          if (inside != null) ...[
            const SizedBox(height: 10),
            UiButton(
              label: StorageStrings.splitOne,
              tooltip: StorageStrings.undoSplit,
              variant: UiButtonVariant.secondary,
              onPressed: busy || waits ? null : () => _start(
                  SpaceAction.split,
                  SpaceItem([
                    now.pieces
                        .firstWhere((x) => x.part == TitlePart.base)
                        .path
                  ], bytes: now.originalsSize, saving: 0)),
            ),
          ],
          if (busy) ...[
            const SizedBox(height: 6),
            Text(
                StorageStrings.runningHere(spaceDoing(current.action),
                    done == null ? null : (done * 100).round()),
                style: muted),
          ] else if (waits) ...[
            const SizedBox(height: 6),
            Text(StorageStrings.waitingHere, style: muted),
          ] else if (_result != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                    child: Text(spaceResultLine(_result!), style: muted)),
                if (!_worker.running)
                  UiButton(
                    label: StorageStrings.details,
                    variant: UiButtonVariant.secondary,
                    onPressed: () => showSpaceResult(context, _worker),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
