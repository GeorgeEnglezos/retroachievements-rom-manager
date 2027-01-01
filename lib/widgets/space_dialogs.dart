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

String _nameOf(SpaceItem item) => isSwitchFile(p.basename(item.path))
    ? switchDisplayTitle(p.basename(item.path))
    : p.basenameWithoutExtension(item.path);

String _format(SpaceAction action) =>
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
    };

/// What the combined file of [item] will hold.
String _holds(SpaceItem item) {
  final all = [
    for (final s in item.parts) s.content.part,
    for (final c in item.inside ?? const <SwitchContent>[]) c.part,
  ];
  return StorageStrings.holds(
    update: all.contains(TitlePart.update),
    dlc: all.where((t) => t == TitlePart.dlc).length,
    old: item.oldUpdates,
  );
}

TextStyle _small(UiTokens ui) =>
    ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);

/// Lets the user choose the games for one job. Null on cancel.
/// [free] is the room on its drive, for [SpaceAction.combine]; null when
/// unknown.
Future<List<SpaceItem>?> showSpaceDialog(
        BuildContext context, SpaceAdvice advice, String system,
        {int? free}) =>
    showDialog<List<SpaceItem>>(
      context: context,
      builder: (_) => _SpaceDialog(advice: advice, system: system, free: free),
    );

class _SpaceDialog extends StatefulWidget {
  final SpaceAdvice advice;
  final String system;
  final int? free;
  const _SpaceDialog(
      {required this.advice, required this.system, this.free});

  @override
  State<_SpaceDialog> createState() => _SpaceDialogState();
}

class _SpaceDialogState extends State<_SpaceDialog> {
  late final _chosen = _fitting();

  bool get _combines => widget.advice.action == SpaceAction.combine;

  /// The room for new files; null when it doesn't matter or isn't known.
  int? get _room => switch (widget.free) {
        final free? when _combines => free - spareRoom,
        _ => null,
      };

  /// All of them, or as many as the drive has room for, smallest first: what
  /// goes to the Recycle Bin still takes its space.
  Set<SpaceItem> _fitting() {
    var left = _room;
    if (left == null) return {...widget.advice.items};
    final out = <SpaceItem>{};
    for (final item in widget.advice.items.reversed) {
      if (item.needs > left!) break;
      left -= item.needs;
      out.add(item);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final muted = ui.body.copyWith(color: ui.muted);
    final advice = widget.advice;
    final action = advice.action;
    final n = _chosen.length;
    final room = _room;
    final needs = _chosen.fold(0, (s, i) => s + i.needs);
    final tooMuch = room != null && needs > room;
    final possible = [
      for (final i in advice.items)
        if (room == null || i.needs <= room) i,
    ];
    final (title, intro, button) = switch (action) {
      SpaceAction.trim => (
          StorageStrings.trimTitle(widget.system),
          StorageStrings.trimIntro,
          StorageStrings.trimGames(n)
        ),
      SpaceAction.fixMark => (
          StorageStrings.fixTitle(widget.system),
          StorageStrings.fixIntro,
          StorageStrings.fixGames(n)
        ),
      SpaceAction.combine => (
          StorageStrings.oneFilePerGame,
          StorageStrings.combineIntro,
          StorageStrings.combineGames(n)
        ),
      _ => (
          StorageStrings.convertTitle(widget.system, _format(action)),
          action == SpaceAction.toChd
              ? StorageStrings.usesChdman
              : StorageStrings.usesDolphin,
          StorageStrings.convertGames(n)
        ),
    };
    return UiDialog(
      title: title,
      width: 520,
      actions: [
        UiButton(
          label: LibraryStrings.cancelButton,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context),
        ),
        UiButton(
          label: button,
          onPressed: n == 0 || tooMuch
              ? null
              : () => Navigator.pop(
                  context, advice.items.where(_chosen.contains).toList()),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(intro, style: muted),
          // Above the games, where a long list can't hide it.
          if (action.converts)
            for (final line in [
              StorageStrings.convertBefore,
              StorageStrings.convertAfter,
              StorageStrings.checkEmulator(_format(action)),
              StorageStrings.convertShortcuts,
            ])
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(line, style: _small(ui)),
              ),
          if (_combines)
            for (final line in [
              StorageStrings.combineBefore,
              if (advice.items.any((i) => p.extension(i.path).toLowerCase() == '.xci'))
                StorageStrings.flashCartridges,
            ])
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(line, style: _small(ui)),
              ),
          for (final MapEntry(key: why, value: count) in advice.leftOut.entries)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(StorageStrings.leftOut(count, leftOutReason(why)),
                  style: _small(ui)),
            ),
          const SizedBox(height: 8),
          if (advice.items.length > 1)
            _check(
              value: n > 0 && n == possible.length
                  ? true
                  : (n == 0 ? false : null),
              title: StorageStrings.allGames,
              size: _size(_combines
                  ? needs
                  : _chosen.fold(0, (s, i) => s + i.saving)),
              strong: true,
              onChanged: (on) => setState(() => on
                  ? _chosen.addAll(possible)
                  : _chosen.clear()),
            ),
          for (final item in advice.items)
            _check(
              value: _chosen.contains(item),
              title: _nameOf(item),
              subtitle: !_combines
                  ? null
                  : possible.contains(item)
                      ? _holds(item)
                      : StorageStrings.tooBig(
                          _holds(item), formatBytes(item.needs)),
              size: _size(_combines ? item.needs : item.saving),
              onChanged: possible.contains(item)
                  ? (on) => setState(
                      () => on ? _chosen.add(item) : _chosen.remove(item))
                  : null,
            ),
          if (room != null && (tooMuch || possible.length < advice.items.length))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  StorageStrings.notEnoughRoom(
                      formatBytes(needs), formatBytes(math.max(0, widget.free!))),
                  style: tooMuch
                      ? ui.body.copyWith(
                          fontSize: 13, height: 18 / 13, color: ui.warning)
                      : _small(ui)),
            ),
        ],
      ),
    );
  }

  /// Nothing to say for the mark fix, which frees no space.
  String? _size(int saving) => switch (widget.advice.action) {
        SpaceAction.fixMark => null,
        SpaceAction.trim || SpaceAction.combine => formatBytes(saving),
        _ => StorageStrings.about(formatBytes(saving)),
      };

  Widget _check({
    required bool? value,
    required String title,
    required String? size,
    required ValueChanged<bool>? onChanged,
    String? subtitle,
    bool strong = false,
  }) {
    final ui = context.ui;
    final bold = ui.body.copyWith(fontWeight: FontWeight.w600);
    return MergeSemantics(
        child: Row(
      children: [
        Expanded(
          child: UiCheckRow(
            value: value,
            title: title,
            subtitle: subtitle,
            titleStyle: strong ? bold : null,
            onChanged: onChanged,
          ),
        ),
        if (size != null) ...[const SizedBox(width: 12), Text(size, style: bold)],
      ],
    ));
  }
}

/// The heading of a run: what it is doing, or how it went.
String spaceRunTitle(SpaceWorker worker) {
  final action = worker.advice?.action;
  if (action == null) return '';
  if (worker.running) {
    final game = worker.results.length + 1, all = worker.items.length;
    return switch (action) {
      SpaceAction.trim => StorageStrings.trimming(game, all),
      SpaceAction.fixMark => StorageStrings.fixing(game, all),
      SpaceAction.combine => StorageStrings.combining(game, all),
      SpaceAction.split => StorageStrings.splitting,
      _ => StorageStrings.converting(game, all),
    };
  }
  final ok = worker.results.where((r) => r.ok).length;
  if (ok == 0 && worker.results.length < worker.items.length) {
    return StorageStrings.stopped;
  }
  return switch (action) {
    SpaceAction.trim => StorageStrings.trimmed(ok),
    SpaceAction.fixMark => StorageStrings.fixed(ok),
    SpaceAction.combine => StorageStrings.combined(ok),
    SpaceAction.split => ok == 0
        ? StorageStrings.nothingChanged
        : StorageStrings.splitDone,
    _ => StorageStrings.converted(ok),
  };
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

/// How it went for one game.
String spaceResultLine(SpaceResult r) => r.ok
    ? (r.made.isEmpty ? StorageStrings.combined(1) : StorageStrings.splitDone)
    : StorageStrings.nothingChanged;

/// Does [advice] for [chosen] without getting in the way: the side menu, or the
/// bar at the bottom of a phone, shows how far it is on every page. A message
/// says when it is through.
Future<void> runSpaceJob(BuildContext context, SpaceWorker worker,
    SpaceAdvice advice, List<SpaceItem> chosen) async {
  if (worker.running) return;
  // The page that started it can be gone by the end.
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final bar = ScanProgress.instance;
  void tell() {
    if (!worker.running || worker.results.length == worker.items.length) return;
    final done = worker.progress;
    bar.publish(
      running: true,
      value: done,
      title: spaceRunTitle(worker),
      label: StorageStrings.runningNow(
        _nameOf(worker.items[worker.results.length]),
        percent: done == null ? null : (done * 100).round(),
        checking: worker.checking,
      ),
      onCancel: worker.stop,
    );
  }

  worker.addListener(tell);
  try {
    await worker.start(advice, chosen);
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
    final action = worker.advice!.action;
    final muted = ui.body.copyWith(color: ui.muted);
    final ok = worker.results.where((r) => r.ok).length;
    final size = formatBytes(worker.freed);
    final notes = worker.results.where((r) => r.outcome != SpaceOutcome.done);
    final left = worker.items.length - worker.results.length;
    final combined = action == SpaceAction.combine && ok > 0;
    final split = action == SpaceAction.split && ok > 0;
    final recycled =
        action.converts && worker.freed > 0 || combined || split;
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
          if (combined)
            Text(StorageStrings.combinedBin, style: muted)
          else if (split)
            Text(StorageStrings.splitInto(worker.results.single.made.length),
                style: muted)
          else if (recycled)
            Text(StorageStrings.smallerEmptyBin(size), style: muted)
          else if (action == SpaceAction.trim && worker.freed > 0)
            Text(StorageStrings.freed(size), style: muted)
          else if (action == SpaceAction.fixMark && ok > 0)
            Text(StorageStrings.fixedNext(ok), style: muted)
          else
            Text(
                action == SpaceAction.fixMark ||
                        action == SpaceAction.combine ||
                        action == SpaceAction.split
                    ? StorageStrings.nothingChanged
                    : StorageStrings.nothingFreed,
                style: muted),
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
                    : combined
                        ? StorageStrings.wasCombined(_nameOf(r.item))
                        : StorageStrings.wasConverted(_nameOf(r.item)),
                _reason(r, action)),
        ],
      ),
    );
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
            : StorageStrings.whyOriginalKept,
        SpaceOutcome.cannotCheck => StorageStrings.whyCannotCheck,
        SpaceOutcome.mismatch => action == SpaceAction.combine ||
                action == SpaceAction.split
            ? StorageStrings.whyCombineMismatch
            : StorageStrings.whyMismatch,
        SpaceOutcome.noRoom => StorageStrings.whyNoRoom,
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
