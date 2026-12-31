import 'package:material_ui/material_ui.dart';

import '../services/android_emulators.dart';
import '../services/emulator_catalog.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_sheet.dart';

/// What the user answered to "Did the game start?".
sealed class CoreAnswer {}

class CoreWorked extends CoreAnswer {}

class RetryWithCore extends CoreAnswer {
  final String core;
  RetryWithCore(this.core);
}

/// Asks whether [launch] started, offering the console's other cores. Null when
/// dismissed, so the next launch asks again.
Future<CoreAnswer?> showCoreCheckSheet(
        BuildContext context, UntriedCoreLaunch launch) =>
    showUiSheet<CoreAnswer>(context, (_) => _CoreCheckSheet(launch));

class _CoreCheckSheet extends StatefulWidget {
  final UntriedCoreLaunch launch;
  const _CoreCheckSheet(this.launch);

  @override
  State<_CoreCheckSheet> createState() => _CoreCheckSheetState();
}

class _CoreCheckSheetState extends State<_CoreCheckSheet> {
  // The cores after the one that failed come first, so trying again and again
  // walks the whole list instead of bouncing between two.
  late final List<String> _others = () {
    final all = EmulatorCatalog.androidCoresFor(widget.launch.consoleId);
    final failed = all.indexOf(widget.launch.core);
    return [...all.skip(failed + 1), ...all.take(failed)];
  }();

  late String _core = _others.firstOrNull ?? widget.launch.core;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiSheet(
      title: ShellStrings.didItStartTitle,
      footer: Row(
        children: [
          Expanded(
            child: UiButton(
              label: ShellStrings.itWorked,
              variant: UiButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(CoreWorked()),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: UiButton(
              label: ShellStrings.tryAgain,
              onPressed: () => Navigator.of(context).pop(RetryWithCore(_core)),
            ),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: DefaultTextStyle.merge(
          style: ui.body,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ShellStrings.coreMissing(
                  EmulatorCatalog.coreName(widget.launch.core))),
              const SizedBox(height: 8),
              Text(
                ShellStrings.installCore,
                style: TextStyle(color: ui.muted),
              ),
              if (_others.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(ShellStrings.tryAnotherCore,
                    style: TextStyle(fontWeight: FontWeight.w600)),
                RadioGroup<String>(
                  groupValue: _core,
                  onChanged: (v) => setState(() => _core = v!),
                  child: Column(
                    children: [
                      for (final core in _others)
                        UiFocusZoom(
                          child: InkWell(
                            onTap: () => setState(() => _core = core),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 18,
                                  height: 48,
                                  child: Radio<String>(
                                    value: core,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                    child:
                                        Text(EmulatorCatalog.coreName(core))),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
