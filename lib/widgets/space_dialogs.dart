import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/folder_stats.dart' show formatBytes;
import '../services/file_actions.dart';
import '../services/scan_progress.dart';
import '../services/scan_run.dart';
import '../services/space_finder.dart';
import '../services/space_worker.dart';
import '../services/switch_files.dart' show SwitchContent;
import '../services/switch_grouping.dart' show TitlePart, isSwitchFile, switchDisplayTitle;
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_check_row.dart';
import 'ui/ui_dialog.dart';

String _nameOf(SpaceItem item) => gameFileName(item.path);

/// The game in the file at [path], as its name tells it.
String gameFileName(String path) => isSwitchFile(p.basename(path))
    ? switchDisplayTitle(p.basename(path))
    : p.basenameWithoutExtension(path);

String formatOf(SpaceAction action) =>
    action == SpaceAction.toChd ? StorageStrings.chd : StorageStrings.rvz;

String leftOutReason(LeftOut why) => switch (why) {
      LeftOut.keepsSave => StorageStrings.keepsSave,
      LeftOut.encrypted => StorageStrings.stillEncrypted,
      LeftOut.inPlaylist => StorageStrings.inM3u,
      LeftOut.incomplete => StorageStrings.trackMissing,
      LeftOut.converted => StorageStrings.alreadyConverted,
      LeftOut.twoGames => StorageStrings.twoGames,
      LeftOut.holdsMore => StorageStrings.holdsMore,
      LeftOut.cartridgeUpdate => StorageStrings.cartridgeUpdate,
      LeftOut.whichIsNew => StorageStrings.whichIsNew,
      LeftOut.idUnknown => StorageStrings.idUnknown,
    };

/// What the combined file of [item] will hold.
String combinedHolds(SpaceItem item) {
  final all = [
    for (final s in item.parts) s.content.part,
    for (final c in item.inside ?? const <SwitchContent>[]) c.part,
  ];
  return StorageStrings.holds(
    update: all.contains(TitlePart.update),
    dlc: all.where((t) => t == TitlePart.dlc).length,
  );
}

TextStyle _small(UiTokens ui) =>
    ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);

/// Says what combining the game in [item] does, and asks. [free] is the room on
/// its drive, or null when unknown.
Future<bool> confirmCombine(
    BuildContext context, SpaceItem item, int? free) async {
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) {
      final ui = context.ui;
      final tooMuch = free != null && item.needs > free - spareRoom;
      return UiDialog(
        title: StorageStrings.combineOne,
        width: 520,
        actions: [
          UiButton(
            label: LibraryStrings.cancelButton,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(context),
          ),
          UiButton(
            label: StorageStrings.combine,
            onPressed: tooMuch ? null : () => Navigator.pop(context, true),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_nameOf(item),
                style: ui.body.copyWith(fontWeight: FontWeight.w600)),
            Text(
                [combinedHolds(item), formatBytes(item.needs)]
                    .join(CommonStrings.listSep),
                style: _small(ui)),
            for (final line in [
              StorageStrings.combineBefore,
              if (p.extension(item.path).toLowerCase() == '.xci')
                StorageStrings.flashCartridges,
            ])
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(line, style: ui.body),
              ),
            if (tooMuch)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    StorageStrings.notEnoughRoom(formatBytes(item.needs),
                        formatBytes(math.max(0, free))),
                    style: ui.body.copyWith(color: ui.warning)),
              ),
          ],
        ),
      );
    },
  );
  return sure ?? false;
}

/// Asks how the files of a combined game should be named when it is split: true
/// for tidy names, null on cancel.
Future<bool?> askSplitNames(BuildContext context) {
  var tidy = false;
  return showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => UiDialog(
        title: StorageStrings.splitOne,
        width: 520,
        actions: [
          UiButton(
            label: LibraryStrings.cancelButton,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(context),
          ),
          UiButton(
            label: StorageStrings.split,
            onPressed: () => Navigator.pop(context, tidy),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(StorageStrings.undoSplit, style: context.ui.body),
            const SizedBox(height: 10),
            UiCheckRow(
              value: tidy,
              title: StorageStrings.tidyNames,
              subtitle: StorageStrings.tidyNamesHelp,
              onChanged: (on) => setState(() => tidy = on),
            ),
          ],
        ),
      ),
    ),
  );
}

/// What [action] is called while it runs.
String spaceDoing(SpaceAction action) => switch (action) {
      SpaceAction.trim => StorageStrings.trimming,
      SpaceAction.fixMark => StorageStrings.fixing,
      SpaceAction.combine => StorageStrings.combining,
      SpaceAction.oldUpdates => StorageStrings.deletingUpdates,
      SpaceAction.split => StorageStrings.splitting,
      SpaceAction.undo => StorageStrings.undoing,
      SpaceAction.toRvz || SpaceAction.toChd => StorageStrings.converting,
    };

/// What [action] is called before it has started.
String _job(SpaceAction action) => switch (action) {
      SpaceAction.trim => StorageStrings.trim,
      SpaceAction.fixMark => StorageStrings.fix,
      SpaceAction.combine => StorageStrings.combine,
      SpaceAction.oldUpdates => StorageStrings.oldUpdatesTool,
      SpaceAction.split => StorageStrings.split,
      SpaceAction.undo => StorageStrings.undo,
      SpaceAction.toRvz ||
      SpaceAction.toChd =>
        StorageStrings.convertHeading(formatOf(action)),
    };

String _finished(SpaceAction action, int ok) => switch (action) {
      SpaceAction.trim => StorageStrings.trimmed(ok),
      SpaceAction.fixMark => StorageStrings.fixed(ok),
      SpaceAction.combine => StorageStrings.combined(ok),
      SpaceAction.oldUpdates => StorageStrings.updatesDeleted(ok),
      SpaceAction.split => switch (ok) {
          0 => StorageStrings.nothingChanged,
          1 => StorageStrings.splitDone,
          _ => StorageStrings.wereSplit(ok),
        },
      SpaceAction.undo => StorageStrings.undoDone(ok),
      _ => StorageStrings.converted(ok),
    };

/// The heading of a run: how far it is, or how it went. One count for all of
/// it, as its games can have different actions.
String spaceRunTitle(SpaceWorker worker) {
  final last = worker.advice?.action;
  if (last == null) return '';
  if (worker.running) {
    return StorageStrings.actionOf(worker.position, worker.total);
  }
  final ok = worker.results.where((r) => r.ok).length;
  if (ok == 0 && worker.left > 0) return StorageStrings.stopped;
  final actions = {for (final r in worker.results) r.action};
  return actions.length > 1
      ? StorageStrings.actionsDone(ok)
      : _finished(actions.firstOrNull ?? last, ok);
}

/// How a finished run went in one line, also naming what failed.
String spaceRunSummary(SpaceWorker worker) {
  final failed = worker.results.where((r) => !r.ok).length;
  return spaceRunTitle(worker) +
      (failed == 0 ? '' : StorageStrings.andNotChanged(failed));
}

/// Whether a library update or a job on the files is running, and says so. For
/// what would write to the library at the same time.
bool mustWait(BuildContext context) {
  if (!ScanRun.busy) return false;
  ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(StorageStrings.waitForOther)));
  return true;
}

/// Whether a library update is running, and says so. For jobs on the files,
/// which wait for each other in [worker]'s queue but can't run beside that.
bool updateRunning(BuildContext context, SpaceWorker worker) {
  // While the worker runs, the progress shown is its own.
  if (worker.running || !ScanProgress.instance.running) return false;
  ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(StorageStrings.waitForUpdate)));
  return true;
}

/// How it went for one game.
String spaceResultLine(SpaceResult r) => r.ok
    ? _finished(r.action, 1)
    : StorageStrings.nothingChanged;

/// Does [advice] for [chosen], after what is in the queue, without getting in
/// the way: the side menu, or the bar at the bottom of a phone, shows how far
/// it is on every page. A message says when the whole queue is through.
Future<void> runSpaceJob(BuildContext context, SpaceWorker worker,
        SpaceAdvice advice, List<SpaceItem> chosen) =>
    runSpaceJobs(context, worker, [(advice, chosen)]);

/// [runSpaceJob] for the games of more than one system.
Future<void> runSpaceJobs(BuildContext context, SpaceWorker worker,
    List<(SpaceAdvice, List<SpaceItem>)> jobs) async {
  // The page that started it can be gone by the end.
  final messenger = ScaffoldMessenger.of(context);
  if (worker.running) {
    // Whoever started the run tells how it goes.
    final before = worker.total;
    for (final (advice, chosen) in jobs) {
      unawaited(worker.start(advice, chosen));
    }
    final added = worker.total - before;
    messenger.showSnackBar(SnackBar(
        content: Text(added == 0
            ? StorageStrings.inQueueAlready
            : StorageStrings.addedToQueue(added))));
    return;
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  final bar = ScanProgress.instance;
  void tell() {
    final task = worker.current;
    if (!worker.running || task == null) return;
    final done = worker.progress;
    final more = worker.waiting.isNotEmpty;
    // Another job can be added after a stop.
    bar.cancelling = worker.stopping && !more;
    bar.publish(
      running: true,
      value: done,
      title: spaceRunTitle(worker),
      short: CommonStrings.fraction(worker.position, worker.total),
      label: StorageStrings.runningNow(
        StorageStrings.doingTo(spaceDoing(task.action), _nameOf(task.item)),
        percent: _percent(done),
        checking: worker.checking,
      ),
      stopLabel: more ? ShellStrings.stopAll : ShellStrings.stop,
      onCancel: worker.stop,
      onOpen: () {
        if (navigator.mounted) showSpaceQueue(navigator.context, worker);
      },
    );
  }

  worker.addListener(tell);
  try {
    await Future.wait(
        [for (final (advice, chosen) in jobs) worker.start(advice, chosen)]);
  } finally {
    worker.removeListener(tell);
    bar.stop();
  }
  if (!messenger.mounted) return;
  // The Details of an older one would open this run's.
  messenger.clearSnackBars();
  messenger.showSnackBar(SnackBar(
    duration: const Duration(seconds: 10),
    persist: false, // One with an action would stay until it is used.
    content: Text(spaceRunSummary(worker)),
    action: SnackBarAction(
      label: StorageStrings.details,
      onPressed: () {
        if (navigator.mounted) showSpaceResult(navigator.context, worker);
      },
    ),
  ));
}

int? _percent(double? done) => done == null ? null : (done * 100).round();

/// What [worker] is doing and what waits, to take things out or to stop.
Future<void> showSpaceQueue(BuildContext context, SpaceWorker worker) async {
  final bar = ScanProgress.instance;
  if (!worker.running || bar.listOpen) return;
  bar.listOpen = true;
  try {
    await showDialog<void>(context: context, builder: (_) => _Queue(worker));
  } finally {
    bar.listOpen = false;
  }
}

class _Queue extends StatefulWidget {
  final SpaceWorker worker;
  const _Queue(this.worker);

  @override
  State<_Queue> createState() => _QueueState();
}

class _QueueState extends State<_Queue> {
  static const _few = 5;
  final _open = <SpaceJob>{};

  SpaceWorker get _worker => widget.worker;

  (int, int, bool) _look() =>
      (_worker.position, _worker.total, _worker.stopping);
  late (int, int, bool) _seen;

  @override
  void initState() {
    super.initState();
    _seen = _look();
    _worker.addListener(_onWorker);
  }

  @override
  void dispose() {
    _worker.removeListener(_onWorker);
    super.dispose();
  }

  void _onWorker() {
    if (!_worker.running) {
      // Nothing left to show. Not when it is closing already.
      if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
      return;
    }
    // The percentage has a listener of its own: the list can be long.
    final now = _look();
    if (now != _seen) setState(() => _seen = now);
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final current = _worker.current;
    final jobs = <SpaceJob, List<SpaceTask>>{};
    for (final t in _worker.waiting) {
      jobs.putIfAbsent(t.job, () => []).add(t);
    }
    final more = _worker.waiting.isNotEmpty;
    return UiDialog(
      title: StorageStrings.actionOf(_worker.position, _worker.total),
      width: 520,
      actions: [
        UiButton(
          label: more ? ShellStrings.stopAll : ShellStrings.stop,
          variant: UiButtonVariant.secondary,
          onPressed: _worker.stopping && !more ? null : _worker.stop,
        ),
        UiButton(
          label: CommonStrings.close,
          onPressed: () => Navigator.pop(context),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (current != null)
            _heading(
              title: _nameOf(current.item),
              detail: ListenableBuilder(
                listenable: _worker,
                builder: (_, _) => Text(
                  StorageStrings.runningNow(
                    spaceDoing(current.action),
                    percent: _percent(_worker.progress),
                    checking: _worker.checking,
                  ),
                  style: _small(ui),
                ),
              ),
              // With no other job it would do the same as the one below.
              button: jobs.keys.any((j) => j != current.job)
                  ? StorageStrings.stopJob
                  : null,
              onPressed: _worker.stopping ? null : _worker.stopJob,
            ),
          for (final MapEntry(key: job, value: tasks) in jobs.entries) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: ui.hairline),
            const SizedBox(height: 12),
            _heading(
              title: StorageStrings.waitingJob(
                  _job(job.advice.action), tasks.length),
              button: tasks.length > 1 ? StorageStrings.removeAll : null,
              onPressed: () => _worker.remove(tasks),
            ),
            for (final t in _open.contains(job) ? tasks : tasks.take(_few))
              _row(t),
            if (tasks.length > _few && !_open.contains(job))
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 20, top: 8),
                  child: UiButton(
                    label: StorageStrings.showMore(tasks.length - _few),
                    variant: UiButtonVariant.secondary,
                    onPressed: () => setState(() => _open.add(job)),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _heading({
    required String title,
    Widget? detail,
    required String? button,
    required VoidCallback? onPressed,
  }) =>
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title,
                    style: context.ui.body
                        .copyWith(fontWeight: FontWeight.w600)),
                ?detail,
              ],
            ),
          ),
          if (button != null) ...[
            const SizedBox(width: 12),
            UiButton(
              label: button,
              variant: UiButtonVariant.secondary,
              onPressed: onPressed,
            ),
          ],
        ],
      );

  Widget _row(SpaceTask task) {
    final name = _nameOf(task.item);
    return Padding(
      padding: const EdgeInsets.only(left: 20, top: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 12),
          Tooltip(
            message: StorageStrings.removeFromQueue(name),
            child: UiButton(
              icon: Icons.close,
              padding: 9,
              variant: UiButtonVariant.secondary,
              onPressed: () => _worker.remove([task]),
            ),
          ),
        ],
      ),
    );
  }
}

/// How [worker]'s finished run went.
Future<void> showSpaceResult(BuildContext context, SpaceWorker worker) async {
  // Another one has started, or this was seen already.
  if (worker.running || worker.advice == null) return;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  await showDialog<void>(context: context, builder: (_) => _Result(worker));
  worker.dismiss();
}

class _Result extends StatelessWidget {
  final SpaceWorker worker;
  const _Result(this.worker);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final muted = ui.body.copyWith(color: ui.muted);
    final done = <SpaceAction, List<SpaceResult>>{};
    for (final r in worker.results.where((r) => r.ok)) {
      done.putIfAbsent(r.action, () => []).add(r);
    }
    final mixed = {for (final r in worker.results) r.action}.length > 1;
    final notes = worker.results.where((r) => r.outcome != SpaceOutcome.done);
    final left = worker.left;
    final combined = done.containsKey(SpaceAction.combine);
    final recycled = combined ||
        done.containsKey(SpaceAction.oldUpdates) && !Platform.isAndroid ||
        done.containsKey(SpaceAction.split) ||
        done.entries.any((e) => e.key.converts && _freed(e.value) > 0);
    return UiDialog(
      title: spaceRunTitle(worker),
      width: 520,
      actions: [
        if (recycled)
          UiButton(
            label: StorageStrings.openRecycleBin,
            variant: UiButtonVariant.secondary,
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              if (!await FileActions.openRecycleBin()) {
                messenger.showSnackBar(const SnackBar(
                    content: Text(StorageStrings.recycleBinFailed)));
              }
            },
          ),
        UiButton(
          label: StorageStrings.doneButton,
          onPressed: () => Navigator.pop(context),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (done.isEmpty)
            Text(
                !mixed && _frees(worker.advice!.action)
                    ? StorageStrings.nothingFreed
                    : StorageStrings.nothingChanged,
                style: muted),
          for (final (i, MapEntry(key: action, value: results))
              in done.entries.indexed) ...[
            if (mixed) ...[
              if (i > 0) const SizedBox(height: 12),
              Text(_finished(action, results.length),
                  style: ui.body.copyWith(fontWeight: FontWeight.w600)),
            ],
            Text(_after(action, results), style: muted),
          ],
          if (left > 0) ...[
            const SizedBox(height: 4),
            Text(StorageStrings.stoppedBefore(left), style: muted),
          ],
          if (combined)
            _note(ui, StorageStrings.usingRyujinx,
                StorageStrings.openRyujinxOnce),
          for (final r in notes)
            _note(
                ui,
                !r.ok
                    ? StorageStrings.wasNotChanged(_nameOf(r.item))
                    : r.action == SpaceAction.combine
                        ? StorageStrings.wasCombined(_nameOf(r.item))
                        : r.action == SpaceAction.undo
                        ? StorageStrings.wasUndone(_nameOf(r.item))
                        : StorageStrings.wasConverted(_nameOf(r.item)),
                _reason(r, r.action)),
        ],
      ),
    );
  }

  static bool _frees(SpaceAction action) =>
      action.converts ||
      action == SpaceAction.trim ||
      action == SpaceAction.oldUpdates;

  static int _freed(List<SpaceResult> results) =>
      results.fold(0, (s, r) => s + r.freed);

  /// What came of [results], which all went well, and what to do next.
  String _after(SpaceAction action, List<SpaceResult> results) {
    final freed = _freed(results);
    return switch (action) {
      SpaceAction.combine => StorageStrings.combinedBin,
      SpaceAction.split => StorageStrings.splitInto(
          results.fold(0, (s, r) => s + r.made.length), results.length),
      SpaceAction.undo => StorageStrings.undoneText,
      SpaceAction.fixMark => StorageStrings.fixedNext(results.length),
      _ when freed == 0 => StorageStrings.nothingFreed,
      SpaceAction.trim => StorageStrings.freed(formatBytes(freed)),
      SpaceAction.oldUpdates => Platform.isAndroid
          ? StorageStrings.freed(formatBytes(freed))
          : StorageStrings.smallerEmptyBin(formatBytes(freed)),
      SpaceAction.toRvz ||
      SpaceAction.toChd =>
        StorageStrings.smallerEmptyBin(formatBytes(freed)),
    };
  }

  Widget _note(UiTokens ui, String title, String text) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.only(top: 12),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: ui.hairline)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: ui.body.copyWith(fontWeight: FontWeight.w600)),
            Text(text, style: _small(ui)),
          ],
        ),
      );

  String _reason(SpaceResult r, SpaceAction action) => switch (r.outcome) {
        SpaceOutcome.done => '',
        SpaceOutcome.originalKept => action == SpaceAction.combine
            ? StorageStrings.whyOldKept
            : action == SpaceAction.undo
            ? StorageStrings.whySmallKept
            : StorageStrings.whyOriginalKept,
        SpaceOutcome.cannotCheck => StorageStrings.whyCannotCheck,
        SpaceOutcome.mismatch => action == SpaceAction.combine ||
                action == SpaceAction.split
            ? StorageStrings.whyCombineMismatch
            : StorageStrings.whyMismatch,
        SpaceOutcome.noRoom => StorageStrings.whyNoRoom,
        SpaceOutcome.notInBin => StorageStrings.whyNotInBin,
        SpaceOutcome.changed => StorageStrings.whyChangedWaiting,
        SpaceOutcome.nothingToDo => action == SpaceAction.trim
            ? StorageStrings.whyNotEmpty
            : StorageStrings.whyChanged,
        SpaceOutcome.nameTaken => StorageStrings.whyNameTaken,
        SpaceOutcome.noTool => StorageStrings.whyNoTool,
        SpaceOutcome.notSmaller => StorageStrings.whyNotSmaller,
        SpaceOutcome.toolFailed => StorageStrings.whyToolFailed(
            (r.detail ?? '').split('\n').last.trim()),
        SpaceOutcome.fileFailed when action == SpaceAction.combine =>
          StorageStrings.whyCannotWrite,
        SpaceOutcome.fileFailed => Platform.isAndroid
            ? StorageStrings.whyFileFailed
            : StorageStrings.whyFileInUse,
      };
}
