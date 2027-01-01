import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../services/android_emulators.dart';
import '../services/emulator_finder.dart';
import '../services/emulator_store.dart';
import '../strings.dart';
import 'found_emulators_list.dart';
import 'pick_emulator.dart';
import 'ui/auto_save_field.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_check_row.dart';
import 'ui/ui_collapsible_card.dart';
import 'ui/ui_focusable.dart';

/// The emulator inventory: the programs themselves, not what runs what. Which
/// console each one drives is picked per system on the Systems tab, which this
/// sits above, so adding an emulator and connecting it stay on one screen.
class EmulatorSettingsSection extends StatefulWidget {
  /// Called after the inventory changes, so the system rows below can reload
  /// their (now different) emulator list.
  final VoidCallback? onChanged;

  /// The two desktop searches; tests pass their own.
  final Future<List<FoundEmulator>> Function() findInstalled;
  final Future<String?> Function(BuildContext) pickFolder;

  const EmulatorSettingsSection({
    super.key,
    this.onChanged,
    this.findInstalled = findInstalledEmulators,
    this.pickFolder = pickEmulatorFolder,
  });

  @override
  State<EmulatorSettingsSection> createState() =>
      _EmulatorSettingsSectionState();
}

class _EmulatorSettingsSectionState extends State<EmulatorSettingsSection> {
  _EmulatorData? _data;
  bool _scanning = false;

  // Desktop: the last search, and what of it is still worth offering. Null
  // when no results are on screen.
  List<FoundEmulator>? _found;
  List<EmulatorOffer> _offers = const [];
  bool _foundInFolder = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  // State field, not FutureBuilder: repaints reliably after a native picker.
  Future<void> _refresh() async {
    final data = await _load();
    final found = _found;
    final offers =
        found == null ? _offers : await offersFor(found, data.emulators);
    if (!mounted) return;
    setState(() {
      _data = data;
      _offers = offers;
      // The last one was just taken care of: no "nothing found" after that.
      if (offers.isEmpty) _found = null;
    });
    widget.onChanged?.call();
  }

  Future<_EmulatorData> _load() async {
    // Android emulators are installed apps, so the first time this tab opens we
    // sweep them in without asking. After that it's the Detect button, so a
    // removed emulator stays removed.
    if (Platform.isAndroid && await EmulatorStore.takeAndroidSweep()) {
      await _addDetectedApps();
    }
    final emulators = await EmulatorStore.emulators();
    final fullscreen = await EmulatorStore.launchFullscreen();
    return _EmulatorData(emulators, fullscreen);
  }

  Future<void> _addEmulator() async {
    final emu = await pickNewEmulator(context);
    if (emu == null) return;
    await EmulatorStore.addEmulator(emu);
    await _refresh();
    _toast(SettingsStrings.emulatorAdded(emu.name));
  }

  // Adds every installed app we recognise as an emulator, skipping kinds the
  // user already has. Returns what it added.
  Future<List<Emulator>> _addDetectedApps() async {
    final found = emulatorsFromApps(
      await AndroidEmulators.installedApps(),
      existing: await EmulatorStore.emulators(),
    );
    for (final emu in found) {
      await EmulatorStore.addEmulator(emu);
    }
    return found;
  }

  Future<void> _detectEmulatorApps() async {
    setState(() => _scanning = true);
    try {
      final found = await _addDetectedApps();
      await _refresh();
      _toast(
        found.isEmpty
            ? SettingsStrings.noNewEmulatorApps
            : SettingsStrings.emulatorsAdded(found.map((e) => e.name)),
      );
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  // Desktop: lists what [search] finds under the buttons, to add one by one.
  Future<void> _search(
    Future<List<FoundEmulator>> Function() search, {
    required bool inFolder,
  }) async {
    setState(() {
      _scanning = true;
      _found = null;
    });
    try {
      final found = await search();
      final offers = await offersFor(found, await EmulatorStore.emulators());
      if (!mounted) return;
      setState(() {
        _found = found;
        _offers = offers;
        _foundInFolder = inFolder;
      });
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _scanForEmulators() async {
    final folder = await widget.pickFolder(context);
    if (folder == null || !mounted) return;
    await _search(() => findEmulators(Directory(folder)), inFolder: true);
  }

  // One at a time: the store rewrites its whole list on every change.
  Future<void> _accept(EmulatorOffer offer) async {
    setState(() => _scanning = true);
    try {
      await offer.accept();
      await _refresh();
      _toast(
        offer.moved == null
            ? SettingsStrings.emulatorAdded(offer.name)
            : SettingsStrings.emulatorUpdated(offer.moved!.name),
      );
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _editEmulatorExe(Emulator emu) async {
    final picked = await pickNewEmulator(
      context,
      dialogTitle: SettingsStrings.emulatorExeDialogFor(emu.name),
    );
    if (picked == null) return;
    await EmulatorStore.updateEmulatorExe(emu.id, picked.exePath);
    await _refresh();
    _toast(SettingsStrings.emulatorUpdated(emu.name));
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final data = _data;
    return UiCollapsibleCard(
      title: SettingsStrings.emulatorsTitle,
      note: data == null
          ? null
          : SettingsStrings.emulatorsNote(data.emulators.length),
      description: Platform.isAndroid
          ? SettingsStrings.emulatorsHelpAndroid
          : SettingsStrings.emulatorsHelpDesktop,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data == null)
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.all(8),
                child: _Spinner(),
              ),
            )
          else ...[
            // Fullscreen is a desktop CLI flag; hidden on Android.
            if (!Platform.isAndroid)
              UiCheckRow(
                value: data.launchFullscreen,
                title: SettingsStrings.launchFullscreen,
                onChanged: (v) async {
                  await EmulatorStore.setLaunchFullscreen(v);
                  await _refresh();
                },
              ),
            const SizedBox(height: 8),
            if (data.emulators.isEmpty)
              const Text(
                SettingsStrings.noEmulators,
                style: TextStyle(fontStyle: FontStyle.italic),
              )
            else
              for (final emu in data.emulators)
                Container(
                  key: ValueKey(emu.id),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: ui.hairline)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(emu.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                Text(
                                  emu.exePath,
                                  style: TextStyle(
                                      fontSize: 13,
                                      height: 18 / 13,
                                      color: ui.muted),
                                ),
                              ],
                            ),
                          ),
                          UiFocusZoom(
                            child: IconButton(
                              tooltip: Platform.isAndroid
                                  ? SettingsStrings.changeAppTooltip
                                  : SettingsStrings.changeExeTooltip,
                              icon: Icon(Icons.edit_outlined,
                                  size: 18, color: ui.text),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _editEmulatorExe(emu),
                            ),
                          ),
                          UiFocusZoom(
                            child: IconButton(
                              tooltip: SettingsStrings.removeTooltip,
                              icon: Icon(Icons.delete_outline,
                                  size: 18, color: ui.danger),
                              visualDensity: VisualDensity.compact,
                              onPressed: () async {
                                await EmulatorStore.removeEmulator(emu.id);
                                await _refresh();
                              },
                            ),
                          ),
                        ],
                      ),
                      // Args are desktop-only; Android launches via intent.
                      if (!Platform.isAndroid) ...[
                        const SizedBox(height: 8),
                        AutoSaveTextField(
                          key: ValueKey('args-${emu.id}'),
                          value: emu.extraArgs,
                          label: SettingsStrings.extraArgsLabel,
                          onSave: (v) => EmulatorStore.setExtraArgs(emu.id, v),
                        ),
                      ],
                    ],
                  ),
                ),
            const SizedBox(height: 10),
            if (Platform.isAndroid) ...[
              UiFocusZoom(
                child: FilledButton.icon(
                  onPressed: _scanning ? null : _addEmulator,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(SettingsStrings.addEmulatorApp),
                ),
              ),
              const SizedBox(height: 8),
              UiFocusZoom(
                child: OutlinedButton.icon(
                  onPressed: _scanning ? null : _detectEmulatorApps,
                  icon: _scanning
                      ? const _Spinner()
                      : const Icon(Icons.folder_outlined, size: 18),
                  label: Text(
                    _scanning
                        ? SettingsStrings.scanning
                        : SettingsStrings.detectEmulators,
                  ),
                ),
              ),
            ] else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  UiButton(
                    icon: Icons.add,
                    label: SettingsStrings.addEmulatorExe,
                    tooltip: SettingsStrings.addEmulatorExeHelp,
                    onPressed: _scanning ? null : _addEmulator,
                  ),
                  // No usual places to search on macOS, see
                  // [installedEmulatorPlaces].
                  if (!Platform.isMacOS)
                    UiButton(
                      icon: Icons.search,
                      label: SettingsStrings.detectEmulators,
                      tooltip: SettingsStrings.detectEmulatorsHelp,
                      variant: UiButtonVariant.secondary,
                      onPressed: _scanning
                          ? null
                          : () =>
                              _search(widget.findInstalled, inFolder: false),
                    ),
                  UiButton(
                    icon: Icons.folder_outlined,
                    label: SettingsStrings.scanEmulatorFolder,
                    tooltip: SettingsStrings.scanEmulatorFolderHelp,
                    variant: UiButtonVariant.secondary,
                    onPressed: _scanning ? null : _scanForEmulators,
                  ),
                  if (_scanning) const _Spinner(),
                ],
              ),
            if (_found != null)
              FoundEmulatorsList(
                offers: _offers,
                inFolder: _foundInFolder,
                onAccept: _scanning ? null : _accept,
                onDismiss: () => setState(() => _found = null),
              ),
          ],
        ],
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
        height: 16,
        width: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
}

class _EmulatorData {
  final List<Emulator> emulators;
  final bool launchFullscreen;
  _EmulatorData(this.emulators, this.launchFullscreen);
}
