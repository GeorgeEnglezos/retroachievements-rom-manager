import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../strings.dart';

import '../services/console_map.dart';
import '../services/emulator_catalog.dart';
import '../services/emulator_store.dart';
import 'pick_emulator.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';

/// Connect an emulator to [consoleId] on the spot. True when set (caller
/// retries the launch), false on cancel.
Future<bool> showSetEmulatorDialog(
    BuildContext context, int consoleId) async {
  final name = ConsoleMap.nameFor(consoleId) ?? GameActionStrings.thisSystem;
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _SetEmulatorDialog(consoleId: consoleId, consoleName: name),
  );
  return result ?? false;
}

class _SetEmulatorDialog extends StatefulWidget {
  final int consoleId;
  final String consoleName;
  const _SetEmulatorDialog(
      {required this.consoleId, required this.consoleName});

  @override
  State<_SetEmulatorDialog> createState() => _SetEmulatorDialogState();
}

class _SetEmulatorDialogState extends State<_SetEmulatorDialog> {
  List<Emulator> _emulators = [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await EmulatorStore.emulators();
    if (!mounted) return;
    setState(() {
      _emulators = list;
      _loading = false;
    });
  }

  // Connects [emu] to this console and closes with success. Desktop gets the
  // catalog's default launch args; Android launches via intent (args unused).
  Future<void> _connect(Emulator emu) async {
    final args = Platform.isAndroid
        ? ''
        : EmulatorCatalog.defaultArgsFor(
                widget.consoleId, emu.kindId, emu.exePath) ??
            '"{file.path}"';
    await EmulatorStore.setConnection(widget.consoleId, emu.id, args);
    if (mounted) Navigator.pop(context, true);
  }

  // Adds a new emulator, then connects it. Android picks an installed app;
  // desktop browses for an exe.
  Future<void> _add() async {
    setState(() => _busy = true);
    final emu = await pickNewEmulator(context);
    if (emu == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    await EmulatorStore.addEmulator(emu);
    await _connect(emu);
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiDialog(
      title: GameActionStrings.setEmulatorTitle(widget.consoleName),
      onClose: _busy ? () {} : null,
      actions: [
        UiButton(
          label: GameActionStrings.cancel,
          variant: UiButtonVariant.secondary,
          onPressed: _busy ? null : () => Navigator.pop(context, false),
        ),
        UiButton(
          icon: Icons.folder_open,
          label: Platform.isAndroid
              ? GameActionStrings.pickApp
              : GameActionStrings.browseExe,
          variant: UiButtonVariant.secondary,
          onPressed: _busy ? null : _add,
        ),
      ],
      child: _loading
          ? const SizedBox(
              height: 48, child: Center(child: CircularProgressIndicator()))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_emulators.isEmpty)
                  Text(Platform.isAndroid
                      ? GameActionStrings.noEmulatorsAndroid
                      : GameActionStrings.noEmulatorsDesktop)
                else ...[
                  const Text(GameActionStrings.pickEmulator),
                  const SizedBox(height: 10),
                  for (final emu in _emulators)
                    UiFocusZoom(
                      child: InkWell(
                        borderRadius: ui.roundMd,
                        onTap: _busy ? null : () => _connect(emu),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Icon(Icons.desktop_windows_outlined,
                                    size: 16, color: ui.text),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(emu.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600)),
                                    Text(
                                      emu.exePath,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 13, color: ui.muted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}
