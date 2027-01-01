import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/folder_stats.dart' show formatBytes;
import '../services/file_actions.dart';
import '../services/space_finder.dart';
import '../services/space_worker.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_badge.dart';
import 'ui/ui_button.dart';
import 'ui/ui_check_row.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_progress_bar.dart';

String _nameOf(SpaceItem item) => p.basenameWithoutExtension(item.path);

String _format(SpaceAction action) =>
    action == SpaceAction.toChd ? StorageStrings.chd : StorageStrings.rvz;

TextStyle _small(UiTokens ui) =>
    ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);

/// Lets the user choose the games for one job. Null on cancel.
Future<List<SpaceItem>?> showSpaceDialog(
        BuildContext context, SpaceAdvice advice, String system) =>
    showDialog<List<SpaceItem>>(
      context: context,
      builder: (_) => _SpaceDialog(advice: advice, system: system),
    );

class _SpaceDialog extends StatefulWidget {
  final SpaceAdvice advice;
  final String system;
  const _SpaceDialog({required this.advice, required this.system});

  @override
  State<_SpaceDialog> createState() => _SpaceDialogState();
}

class _SpaceDialogState extends State<_SpaceDialog> {
  late final _chosen = {...widget.advice.items};

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final muted = ui.body.copyWith(color: ui.muted);
    final advice = widget.advice;
    final action = advice.action;
    final n = _chosen.length;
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
          onPressed: n == 0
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
          for (final MapEntry(key: why, value: count) in advice.leftOut.entries)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(StorageStrings.leftOut(count, switch (why) {
                LeftOut.keepsSave => StorageStrings.keepsSave,
                LeftOut.encrypted => StorageStrings.stillEncrypted,
                LeftOut.inPlaylist => StorageStrings.inM3u,
                LeftOut.incomplete => StorageStrings.trackMissing,
                LeftOut.converted => StorageStrings.alreadyConverted,
              }), style: _small(ui)),
            ),
          const SizedBox(height: 8),
          if (advice.items.length > 1)
            _check(
              value: n == advice.items.length ? true : (n == 0 ? false : null),
              title: StorageStrings.allGames,
              size: _size(_chosen.fold(0, (s, i) => s + i.saving)),
              strong: true,
              onChanged: (on) => setState(() => on
                  ? _chosen.addAll(advice.items)
                  : _chosen.clear()),
            ),
          for (final item in advice.items)
            _check(
              value: _chosen.contains(item),
              title: _nameOf(item),
              size: _size(item.saving),
              onChanged: (on) => setState(
                  () => on ? _chosen.add(item) : _chosen.remove(item)),
            ),
        ],
      ),
    );
  }

  /// Nothing to say for the mark fix, which frees no space.
  String? _size(int saving) => switch (widget.advice.action) {
        SpaceAction.fixMark => null,
        SpaceAction.trim => formatBytes(saving),
        _ => StorageStrings.about(formatBytes(saving)),
      };

  Widget _check({
    required bool? value,
    required String title,
    required String? size,
    required ValueChanged<bool> onChanged,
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
  if (worker.stopping) return StorageStrings.stopping;
  if (worker.running) {
    final game = worker.results.length + 1, all = worker.items.length;
    return switch (action) {
      SpaceAction.trim => StorageStrings.trimming(game, all),
      SpaceAction.fixMark => StorageStrings.fixing(game, all),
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
    _ => StorageStrings.converted(ok),
  };
}

/// How a finished run went in one line, also naming what failed.
String spaceRunSummary(SpaceWorker worker) {
  final failed = worker.results.where((r) => !r.ok).length;
  return spaceRunTitle(worker) +
      (failed == 0 ? '' : StorageStrings.andNotChanged(failed));
}

/// Whether the window below is on screen and so tells how the run went.
bool spaceWindowOpen = false;

/// Follows [worker]'s run, then shows how it went. Closing it doesn't stop the
/// work; the Storage page brings it back.
Future<void> showSpaceProgress(BuildContext context, SpaceWorker worker) async {
  spaceWindowOpen = true;
  await showDialog<void>(
      context: context,
      builder: (_) => ListenableBuilder(
        listenable: worker,
        builder: (context, _) => worker.advice == null
            ? const SizedBox.shrink()
            : worker.running
                ? _Progress(worker)
                : _Result(worker),
      ),
    );
  spaceWindowOpen = false;
  worker.dismiss(); // Seen, if it was finished.
}

/// The bar of a run; it moves back and forth when [value] is null, as Dolphin's
/// converter doesn't say how far it is.
class SpaceBar extends StatelessWidget {
  final double? value;
  final double height;
  const SpaceBar({super.key, required this.value, this.height = 8});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final now = value;
    if (now == null) {
      return LinearProgressIndicator(
          minHeight: height,
          color: ui.progress,
          backgroundColor: ui.trough,
          borderRadius: BorderRadius.circular(2));
    }
    return Semantics(
      value: StorageStrings.percent((now * 100).round()),
      child: UiProgressBar(value: now, height: height, segments: 1),
    );
  }
}

class _Progress extends StatelessWidget {
  final SpaceWorker worker;
  const _Progress(this.worker);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final converts = worker.advice!.action.converts;
    final now = worker.results.length;
    final done = worker.progress;
    return UiDialog(
      title: spaceRunTitle(worker),
      width: 520,
      actions: [
        UiButton(
          label: StorageStrings.stop,
          variant: UiButtonVariant.secondary,
          onPressed: worker.stopping ? null : worker.stop,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (now < worker.items.length) ...[
            Text(_nameOf(worker.items[now]),
                style: ui.body.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            SpaceBar(value: done),
            const SizedBox(height: 8),
            Text(
              worker.stopping
                  ? StorageStrings.stoppingNow
                  : !converts
                  ? StorageStrings.keepUsing
                  : worker.checking
                      ? StorageStrings.checkingNow
                      : StorageStrings.convertingNow(
                          done == null ? null : (done * 100).round()),
              style: _small(ui),
            ),
            const SizedBox(height: 8),
          ],
          for (final (i, item) in worker.items.indexed)
            if (i != now)
              _State(
                item: item,
                label: i > now
                    ? StorageStrings.waiting
                    : !worker.results[i].ok
                        ? StorageStrings.notChanged
                        : worker.results[i].freed > 0
                            ? StorageStrings.doneSmaller(
                                formatBytes(worker.results[i].freed))
                            : StorageStrings.done,
                color: i > now
                    ? ui.muted
                    : worker.results[i].ok
                        ? ui.progress
                        : ui.warning,
              ),
        ],
      ),
    );
  }
}

class _State extends StatelessWidget {
  final SpaceItem item;
  final String label;
  final Color color;
  const _State({required this.item, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      constraints: const BoxConstraints(minHeight: 40),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(_nameOf(item),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: ui.body),
          ),
          const SizedBox(width: 12),
          UiBadge(label: label, color: color),
        ],
      ),
    );
  }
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
    final recycled = action.converts && worker.freed > 0;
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
          if (recycled)
            Text(StorageStrings.smallerEmptyBin(size), style: muted)
          else if (action == SpaceAction.trim && worker.freed > 0)
            Text(StorageStrings.freed(size), style: muted)
          else if (action == SpaceAction.fixMark && ok > 0)
            Text(StorageStrings.fixedNext(ok), style: muted)
          else
            Text(
                action == SpaceAction.fixMark
                    ? StorageStrings.nothingChanged
                    : StorageStrings.nothingFreed,
                style: muted),
          if (left > 0) ...[
            const SizedBox(height: 4),
            Text(StorageStrings.stoppedBefore(left), style: muted),
          ],
          for (final r in notes)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: ui.hairline)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                      r.ok
                          ? StorageStrings.wasConverted(_nameOf(r.item))
                          : StorageStrings.wasNotChanged(_nameOf(r.item)),
                      style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                  Text(_reason(r, action), style: _small(ui)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _reason(SpaceResult r, SpaceAction action) => switch (r.outcome) {
        SpaceOutcome.done => '',
        SpaceOutcome.originalKept => StorageStrings.whyOriginalKept,
        SpaceOutcome.cannotCheck => StorageStrings.whyCannotCheck,
        SpaceOutcome.mismatch => StorageStrings.whyMismatch,
        SpaceOutcome.nothingToDo => action == SpaceAction.trim
            ? StorageStrings.whyNotEmpty
            : StorageStrings.whyChanged,
        SpaceOutcome.nameTaken => StorageStrings.whyNameTaken,
        SpaceOutcome.noTool => StorageStrings.whyNoTool,
        SpaceOutcome.notSmaller => StorageStrings.whyNotSmaller,
        SpaceOutcome.toolFailed => StorageStrings.whyToolFailed(
            (r.detail ?? '').split('\n').last.trim()),
        SpaceOutcome.fileFailed => Platform.isAndroid
            ? StorageStrings.whyFileFailed
            : StorageStrings.whyFileInUse,
      };
}
