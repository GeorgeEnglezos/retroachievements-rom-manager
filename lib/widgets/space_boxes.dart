import 'dart:io' show Platform;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/disc_tools.dart';
import '../services/file_actions.dart';
import '../services/space_worker.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'app_shell.dart' show kSettingsDest, shellNavigate;
import 'space_dialogs.dart';
import 'ui/ui_button.dart';

/// Says that converting to and from CHD needs chdman, and lets the user choose it.
class ChdmanBox extends StatefulWidget {
  final VoidCallback onChosen;
  const ChdmanBox({super.key, required this.onChosen});

  @override
  State<ChdmanBox> createState() => _ChdmanBoxState();
}

class _ChdmanBoxState extends State<ChdmanBox> {
  @override
  Widget build(BuildContext context) => _ToolBox(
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
              if (!await FileActions.openUrl(mameReleasesUrl) &&
                  context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(GameActionStrings.browserFailed)));
              }
            },
          ),
          ChdmanButton(
              label: StorageStrings.chooseChdman, onChosen: widget.onChosen),
        ],
      );
}

/// Lets the user point to a chdman.
class ChdmanButton extends StatefulWidget {
  final String label;
  final VoidCallback onChosen;
  const ChdmanButton(
      {super.key, this.label = StorageStrings.change, required this.onChosen});

  @override
  State<ChdmanButton> createState() => _ChdmanButtonState();
}

class _ChdmanButtonState extends State<ChdmanButton> {
  bool _checking = false;

  void _snack(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _choose() async {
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
    if (check == ChdmanCheck.ok) widget.onChosen();
  }

  @override
  Widget build(BuildContext context) => UiButton(
        label: widget.label,
        padding: 10,
        variant: UiButtonVariant.secondary,
        onPressed: _checking ? null : _choose,
      );
}

/// The same for RVZ and Dolphin's converter.
class DolphinBox extends StatelessWidget {
  const DolphinBox({super.key});

  @override
  Widget build(BuildContext context) => _ToolBox(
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
      );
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
class SpaceFinished extends StatelessWidget {
  final SpaceWorker worker;
  final VoidCallback onShow;
  const SpaceFinished({super.key, required this.worker, required this.onShow});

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
