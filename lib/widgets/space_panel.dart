import 'dart:io' show Platform;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/folder_stats.dart' show formatBytes;
import '../services/disc_decompressor.dart';
import '../services/disc_tools.dart';
import '../services/file_actions.dart';
import '../services/free_space.dart';
import '../services/scan_progress.dart';
import '../services/space_finder.dart';
import '../services/space_worker.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'app_shell.dart' show kSettingsDest, shellNavigate;
import 'folder_card.dart' show ConsoleLogoPlate;
import 'space_dialogs.dart';
import 'ui/ui_button.dart';

/// The jobs this device can do; converting needs a computer.
Iterable<SpaceAdvice> doableSpace(List<SpaceAdvice> advice) =>
    advice.where((a) => !a.action.converts || DiscDecompressor.isSupportedPlatform);

/// The jobs that free space or fix a game; combining is listed apart.
Iterable<SpaceAdvice> freeingSpace(List<SpaceAdvice> advice) =>
    doableSpace(advice).where((a) => a.action != SpaceAction.combine);

/// How many games of [rows] free space, and how many can only be fixed.
(int, int) spaceGames(Iterable<SpaceAdvice> rows) {
  var free = 0, fix = 0;
  for (final r in rows) {
    r.action == SpaceAction.fixMark
        ? fix += r.items.length
        : free += r.items.length;
  }
  return (free, fix);
}

/// "Free up space" on the Storage page: the total, then a line with a button
/// per system and job. [fill] lays it out for the full-height side panel, with
/// the note pinned to the bottom.
class SpacePanel extends StatefulWidget {
  final List<SpaceAdvice> advice;
  final String Function(String path) nameFor;
  final bool fill;

  /// Off in the phone sheet, whose own bar carries the title.
  final bool titled;

  // Replaced by tests; the app uses the real ones.
  final SpaceWorker? worker;
  final Future<String?> Function() findChdman;
  final Future<String?> Function() findDolphinTool;
  final Future<int?> Function(String path) findFreeSpace;

  const SpacePanel({
    super.key,
    required this.advice,
    required this.nameFor,
    this.fill = false,
    this.titled = true,
    this.worker,
    this.findChdman = chdmanPath,
    this.findDolphinTool = DiscDecompressor.resolveToolPath,
    this.findFreeSpace = freeSpace,
  });

  @override
  State<SpacePanel> createState() => _SpacePanelState();
}

class _SpacePanelState extends State<SpacePanel> {
  // Assumed there until looked up, so nothing flashes up and away.
  bool _chdman = true, _dolphinTool = true;
  bool _checking = false;

  // A tool can have been installed while RARM was in the background.
  late final _lifecycle = AppLifecycleListener(onResume: _findTools);

  SpaceWorker get _worker => widget.worker ?? SpaceWorker.instance;

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _findTools();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _findTools() async {
    final (chdman, dolphin) =
        await (widget.findChdman(), widget.findDolphinTool()).wait;
    if (!mounted) return;
    setState(() {
      _chdman = chdman != null;
      _dolphinTool = dolphin != null;
    });
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _chooseChdman() async {
    final String? path;
    try {
      path = (await FilePicker.pickFile(
              dialogTitle: StorageStrings.chooseChdman))
          ?.path;
    } catch (_) {
      if (mounted) _snack(SettingsStrings.filePickerFailed);
      return;
    }
    if (path == null || !mounted) return;
    setState(() => _checking = true);
    ChdmanCheck check;
    try {
      check = await chooseChdman(path);
    } catch (_) {
      check = ChdmanCheck.notChdman;
    }
    if (!mounted) return;
    setState(() => _checking = false);
    _snack(switch (check) {
      ChdmanCheck.ok => StorageStrings.chdmanReady,
      ChdmanCheck.notChdman => StorageStrings.notChdman,
      ChdmanCheck.tooOld => StorageStrings.chdmanTooOld,
    });
    await _findTools();
  }

  Future<void> _start(SpaceAdvice advice) async {
    // Both write to the library.
    if (ScanProgress.instance.running) return _snack(StorageStrings.waitForUpdate);
    final free = advice.action == SpaceAction.combine
        ? await widget.findFreeSpace(advice.systemPath)
        : null;
    if (!mounted) return;
    final chosen = await showSpaceDialog(
        context, advice, widget.nameFor(advice.systemPath),
        free: free);
    if (chosen == null || !mounted) return;
    // An update can have started while the window was open.
    if (ScanProgress.instance.running) return _snack(StorageStrings.waitForUpdate);
    await runSpaceJob(context, _worker, advice, chosen);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: _worker, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final ui = context.ui;
    final muted = ui.body.copyWith(color: ui.muted);
    final small = muted.copyWith(fontSize: 13, height: 18 / 13);
    final rows = freeingSpace(widget.advice).toList();
    final combining = [
      for (final a in widget.advice)
        if (a.action == SpaceAction.combine) a,
    ];
    final withOld = [
      for (final a in combining)
        for (final i in a.items)
          if (i.oldUpdates > 0) i,
    ];
    final saving = rows.fold(0, (s, r) => s + r.saving);
    final (games, fixable) = spaceGames(rows);
    final busy = _worker.running;
    final firstRvz = rows.indexWhere((r) => r.action == SpaceAction.toRvz);
    final firstChd = rows.indexWhere((r) => r.action == SpaceAction.toChd);

    bool ready(SpaceAdvice r) => switch (r.action) {
          SpaceAction.toRvz => _dolphinTool,
          SpaceAction.toChd => _chdman,
          _ => true,
        };

    final top = <Widget>[
      if (widget.titled) ...[
        Text(StorageStrings.freeUpSpace,
            style: ui.body.copyWith(
                fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
      ],
      if (rows.isEmpty)
        Text(
            widget.advice.length == combining.length
                ? StorageStrings.nothingToFree
                : StorageStrings.nothingToFreeHere,
            style: muted)
      else if (games == 0)
        Text(StorageStrings.onlyFixable(fixable), style: muted)
      else
        Text.rich(
          TextSpan(children: [
            TextSpan(
                text: formatBytes(saving),
                style: ui.mono.copyWith(
                    fontSize: 34,
                    height: 38 / 34,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.68)),
            TextSpan(text: StorageStrings.inGames(games), style: muted),
          ]),
        ),
      if (_worker.advice != null && !busy) ...[
        const SizedBox(height: 14),
        _Finished(
            worker: _worker,
            onShow: () => showSpaceResult(context, _worker)),
      ],
      const SizedBox(height: 14),
      for (final (i, r) in rows.indexed) ...[
        if (i == firstRvz && !_dolphinTool)
          _ToolBox(
            title: StorageStrings.rvzNeedsTool,
            text: StorageStrings.rvzToolHelp,
            actions: [
              UiButton(
                label: StorageStrings.openSettings,
                padding: 10,
                variant: UiButtonVariant.secondary,
                onPressed: () => shellNavigate?.call(kSettingsDest),
              ),
            ],
          ),
        if (i == firstChd && !_chdman)
          _ToolBox(
            title: StorageStrings.chdNeedsTool,
            text: Platform.isWindows
                ? StorageStrings.chdToolHelp
                : Platform.isMacOS
                    ? StorageStrings.chdToolHelpMac
                    : StorageStrings.chdToolHelpPackage,
            actions: [
              UiButton(
                label: StorageStrings.goToMame,
                padding: 10,
                onPressed: () async {
                  if (!await FileActions.openUrl(mameReleasesUrl) && mounted) {
                    _snack(GameActionStrings.browserFailed);
                  }
                },
              ),
              UiButton(
                label: StorageStrings.chooseChdman,
                padding: 10,
                variant: UiButtonVariant.secondary,
                onPressed: _checking ? null : _chooseChdman,
              ),
            ],
          ),
        _SpaceRow(
          advice: r,
          name: widget.nameFor(r.systemPath),
          onPressed: busy || !ready(r) ? null : () => _start(r),
        ),
      ],
      if (combining.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text(StorageStrings.oneFilePerGame,
            style: ui.body.copyWith(
                fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(StorageStrings.oneFileIntro, style: small),
        const SizedBox(height: 12),
        for (final r in combining)
          _SpaceRow(
            advice: r,
            name: widget.nameFor(r.systemPath),
            onPressed: busy ? null : () => _start(r),
          ),
        if (withOld.isNotEmpty)
          Text(
              StorageStrings.oldUpdates(withOld.length,
                  formatBytes(withOld.fold(0, (s, i) => s + i.oldBytes))),
              style: small),
      ],
      if (!DiscDecompressor.isSupportedPlatform)
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: ui.roundMd,
            border: Border.all(color: ui.hairline),
          ),
          child: Text(StorageStrings.convertOnComputer, style: muted),
        ),
    ];
    final note = rows.any((r) => r.action.converts)
        ? Container(
            padding: const EdgeInsets.only(top: 14),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: ui.hairline)),
            ),
            child: Text(
                rows.any((r) => r.action == SpaceAction.trim)
                    ? StorageStrings.estimates
                    : StorageStrings.allEstimates,
                style: small),
          )
        : null;
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...top,
        if (note != null && !widget.fill) ...[const SizedBox(height: 14), note],
      ],
    );
    if (!widget.fill) return SingleChildScrollView(child: list);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: SingleChildScrollView(child: list)),
        ?note,
      ],
    );
  }
}

class _SpaceRow extends StatelessWidget {
  final SpaceAdvice advice;
  final String name;
  final VoidCallback? onPressed;
  const _SpaceRow(
      {required this.advice, required this.name, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final n = advice.items.length;
    // Kept in one piece when the line wraps.
    final size = formatBytes(advice.saving).replaceAll(' ', '\u00A0');
    final (detail, button) = switch (advice.action) {
      SpaceAction.trim => (
          StorageStrings.trimRow(n, size),
          StorageStrings.trim
        ),
      SpaceAction.fixMark => (StorageStrings.fixRow(n), StorageStrings.fix),
      SpaceAction.toRvz => (
          StorageStrings.convertRow(n, StorageStrings.rvz, size),
          StorageStrings.convert
        ),
      SpaceAction.toChd => (
          StorageStrings.convertRow(n, StorageStrings.chd, size),
          StorageStrings.convert
        ),
      SpaceAction.combine || SpaceAction.split => (
          StorageStrings.combineRow(
              n, advice.items.fold(0, (s, i) => s + i.files.length)),
          StorageStrings.combine
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: ui.hairline)),
      ),
      child: Row(
        children: [
          ConsoleLogoPlate(
              consoleId: advice.consoleId, width: 56, height: 32, outlined: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                Text(detail,
                    style: ui.body.copyWith(
                        fontSize: 13, height: 18 / 13, color: ui.muted)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 104,
            child: Semantics(
              button: true,
              enabled: onPressed != null,
              label: StorageStrings.rowButton(button, name, detail),
              onTap: onPressed,
              excludeSemantics: true,
              child: UiButton(
                label: button,
                variant: UiButtonVariant.secondary,
                onPressed: onPressed,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What a job still needs before it can run.
class _ToolBox extends StatelessWidget {
  final String title;
  final String text;
  final List<Widget> actions;
  const _ToolBox(
      {required this.title, required this.text, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Color.alphaBlend(kNotice.withValues(alpha: 0.12), ui.surface),
        borderRadius: ui.roundMd,
        border: Border.all(color: kNotice),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: ui.body.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(text,
              style:
                  ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );
  }
}

/// The run that just finished, until its details have been seen.
class _Finished extends StatelessWidget {
  final SpaceWorker worker;
  final VoidCallback onShow;
  const _Finished({required this.worker, required this.onShow});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(spaceRunSummary(worker),
                style: ui.body.copyWith(fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 104,
            child: UiButton(
              label: StorageStrings.details,
              variant: UiButtonVariant.secondary,
              onPressed: onShow,
            ),
          ),
        ],
      ),
    );
  }
}
