import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/folder_stats.dart' show formatBytes;
import '../services/free_space.dart';
import '../services/scan_run.dart';
import '../services/space_finder.dart';
import '../services/space_worker.dart';
import '../services/switch_grouping.dart';
import '../services/switch_sets.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'space_dialogs.dart';
import 'ui/ui_button.dart';

/// The files of a Switch game on its page: what each one is, and a button to
/// put them in one file or to take that apart again. Nothing for a game that
/// is a single file as it came.
class SwitchFilesSection extends StatefulWidget {
  final List<String> paths;
  final double gap;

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
    this.worker,
    this.look = switchOverview,
    this.findFreeSpace = freeSpace,
  });

  @override
  State<SwitchFilesSection> createState() => _SwitchFilesSectionState();
}

class _SwitchFilesSectionState extends State<SwitchFilesSection> {
  SwitchOverview? _now;
  late List<String> _paths = widget.paths;

  SpaceWorker get _worker => widget.worker ?? SpaceWorker.instance;

  late bool _working = _worker.running;

  /// How the last job went for this game.
  SpaceResult? _result;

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
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    if (ScanRun.busy || _worker.running) {
      return say(StorageStrings.waitForOther);
    }
    final advice = SpaceAdvice(
      systemPath: p.dirname(item.path),
      consoleId: -1,
      action: action,
      items: [item],
    );
    if (action == SpaceAction.combine) {
      final free = await widget.findFreeSpace(p.dirname(item.path));
      if (!mounted) return;
      if (await showSpaceDialog(context, advice, '', free: free) == null ||
          !mounted) {
        return;
      }
      if (ScanRun.busy) return say(StorageStrings.waitForOther);
    }
    await runSpaceJob(context, _worker, advice, [item]);
  }

  // Also for a job that was started on the Storage page.
  void _onWorker() {
    final was = _working;
    _working = _worker.running;
    setState(() {});
    if (!was || _working) return;
    _result = _worker.results
        .where((r) => r.item.files.any(_paths.contains))
        .firstOrNull;
    final result = _result;
    if (result == null || !result.ok) return;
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
      return const SizedBox.shrink();
    }
    final ui = context.ui;
    final small = ui.body.copyWith(fontSize: 13, height: 18 / 13);
    final muted = small.copyWith(color: ui.muted);
    final inside = now.inside;
    final item = now.item;
    final old = item == null
        ? const <String>{}
        : {
            ...item.files,
          }.difference({for (final s in item.parts) s.path});
    final busy = _working &&
        _worker.items.any((i) => i.files.any(_paths.contains));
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
          Text(StorageStrings.files,
              style: ui.body.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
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
                    else if (updates > 1 && item != null)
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
              variant: UiButtonVariant.secondary,
              onPressed: _working ? null : () => _start(SpaceAction.combine, item),
            ),
            if (item.oldUpdates > 0) ...[
              const SizedBox(height: 6),
              Text(StorageStrings.oldLeftOut, style: muted),
            ],
          ] else if (now.why case final why?) ...[
            const SizedBox(height: 6),
            Text(StorageStrings.cantCombine(leftOutReason(why)), style: muted),
          ],
          if (inside != null) ...[
            const SizedBox(height: 10),
            UiButton(
              label: StorageStrings.splitOne,
              variant: UiButtonVariant.secondary,
              onPressed: _working ? null : () => _start(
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
                StorageStrings.runningHere(spaceRunTitle(_worker),
                    done == null ? null : (done * 100).round()),
                style: muted),
          ] else if (_result != null && !_working) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                    child: Text(spaceResultLine(_result!), style: muted)),
                if (_worker.advice != null)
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
