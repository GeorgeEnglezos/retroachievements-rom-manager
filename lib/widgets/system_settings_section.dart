import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/folder_stats.dart';
import '../models/home_index.dart';
import '../services/console_map.dart';
import '../services/emulator_catalog.dart';
import '../services/emulator_store.dart';
import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/retroarch_cores.dart';
import '../services/scan_settings.dart';
import '../services/settings_bus.dart';
import '../strings.dart';
import '../theme/ui_theme.dart';
import '../theme/ui_tokens.dart';
import 'emulator_settings_section.dart';
import 'folder_card.dart' show ConsoleLogo;
import 'ui/auto_save_field.dart';
import 'ui/ui_badge.dart';
import 'ui/ui_card.dart';
import 'ui/ui_collapsible_card.dart';

/// One row of the Systems tab: a library subfolder, the console it hashes as,
/// and the emulator that runs it. Folder-keyed, because the folder is what the
/// user actually sees on disk; [consoleId] is what everything downstream keys.
class _SystemRow {
  final String folder;

  /// From the folder name alone, ignoring any override.
  final int? detected;

  /// The explicit override, or null when the folder is on auto-detect.
  final int? override;

  /// The scan row this card was built from.
  final SystemSummary summary;

  _SystemRow({
    required this.folder,
    required this.detected,
    required this.override,
    required this.summary,
  });

  int? get consoleId => override ?? detected;
}

class _SystemsData {
  final List<_SystemRow> rows;
  final List<Emulator> emulators;
  final Map<int, EmulatorConnection> connections;

  /// The RetroArch core each console launches with. Android only, else empty.
  final Map<int, String> cores;

  /// Console ids claimed by more than one folder. Those folders share a single
  /// emulator connection, which the card says out loud.
  final Set<int> sharedConsoleIds;

  _SystemsData(
    this.rows,
    this.emulators,
    this.connections,
    this.cores,
    this.sharedConsoleIds,
  );
}

/// The Systems tab: every library subfolder, its console mapping and its
/// emulator connection in one list. Deliberately the only per-system list in
/// Settings, so it cannot drift out of step with a second one.
class SystemSettingsSection extends StatefulWidget {
  final Library? library; // injectable for tests
  final bool? android; // injectable for tests, null = this device

  const SystemSettingsSection({super.key, this.library, this.android});

  @override
  State<SystemSettingsSection> createState() => _SystemSettingsSectionState();
}

class _SystemSettingsSectionState extends State<SystemSettingsSection> {
  _SystemsData? _data;
  Timer? _debounce;
  late final _library = widget.library ?? Library.instance;

  /// Console id -> name, hashable systems first, then the display-only ones.
  /// Built once: it never changes at runtime.
  static final List<MapEntry<int, String>> _consoleItems = [
    ...ConsoleMap.consoleNames.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value)),
    ...ConsoleMap.displayNames.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value)),
  ];

  @override
  void initState() {
    super.initState();
    settingsChanged.addListener(_refresh);
    _library.addListener(_scheduleRefresh);
    _refresh();
  }

  @override
  void dispose() {
    settingsChanged.removeListener(_refresh);
    _library.removeListener(_scheduleRefresh);
    _debounce?.cancel();
    super.dispose();
  }

  // A scan saves once per system in a burst; coalesce.
  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _refresh);
  }

  Future<void> _refresh() async {
    final data = await _load();
    if (mounted) setState(() => _data = data);
  }

  Future<_SystemsData> _load() async {
    final overrides = await ScanSettings.folderConsoleOverrides();

    // Library.summaries() is the app-wide source of truth for which systems
    // exist (see home_screen's grid): ignored, missing, out-of-root and empty
    // systems are already dropped there, so this list shows exactly what the
    // rest of the app shows. Never listing the root directly is the point: a
    // second listing is what let this tab and the old emulation tab disagree.
    final summaries = await _library.summaries();
    final rows = [
      for (final s in summaries)
        _SystemRow(
          folder: p.basename(s.systemPath),
          detected: ConsoleMap.idForFolder(p.basename(s.systemPath)),
          override: overrides[p.basename(s.systemPath)],
          summary: s,
        ),
    ]..sort((a, b) => a.folder.toLowerCase().compareTo(b.folder.toLowerCase()));

    final counts = <int, int>{};
    for (final r in rows) {
      final id = r.consoleId;
      if (id != null) counts[id] = (counts[id] ?? 0) + 1;
    }

    return _SystemsData(
      rows,
      await EmulatorStore.emulators(),
      await EmulatorStore.connections(),
      {
        if (widget.android ?? Platform.isAndroid)
          for (final id in counts.keys) id: ?await RetroArchCores.coreFor(id),
      },
      {
        for (final e in counts.entries)
          if (e.value > 1) e.key,
      },
    );
  }

  Future<void> _setConsole(String folder, int? value) async {
    await ScanSettings.setFolderConsoleOverride(folder, value);
    await _refresh();
  }

  Future<void> _setEmulator(int consoleId, String? emulatorId) async {
    if (emulatorId == null) {
      await EmulatorStore.clearConnection(consoleId);
    } else {
      final emu = _data?.emulators.where((e) => e.id == emulatorId).firstOrNull;
      if (emu == null) return;
      // The catalog knows the right core/flags for the pairs it covers;
      // anything else just gets the ROM path.
      final args =
          EmulatorCatalog.defaultArgsFor(consoleId, emu.kindId, emu.exePath) ??
          '"{file.path}"';
      await EmulatorStore.setConnection(consoleId, emulatorId, args);
    }
    await _refresh();
  }

  Future<void> _setCore(int consoleId, String core) async {
    await RetroArchCores.choose(consoleId, core);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final folders = libraryFoldersListenable.value;
    // The inventory sits beside (or above) the systems it feeds: add an
    // emulator there and it drops straight into their dropdowns.
    final emulators = EmulatorSettingsSection(onChanged: _refresh);
    final systems = UiCollapsibleCard(
      title: SettingsStrings.systems,
      note: data == null || folders.isEmpty
          ? null
          : SettingsStrings.systemsNote(data.rows.length, folders),
      description: SettingsStrings.systemsHelp,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data == null)
            const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (data.rows.isEmpty)
            Text(
              SettingsStrings.noSystems,
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                // As many cards per row as still clear ~440px each: the
                // label column plus a Console dropdown wide enough for its
                // longest auto-detect label ("Auto-detect (PlayStation
                // Portable)") in full.
                const gap = 16.0;
                final columns =
                    ((constraints.maxWidth + gap) ~/ (440 + gap)).clamp(1, 99);
                final cards = [
                  for (final row in data.rows)
                    _SystemCard(
                      key: ValueKey(row.summary.systemPath),
                      row: row,
                      emulators: data.emulators,
                      connection: row.consoleId == null
                          ? null
                          : data.connections[row.consoleId],
                      core: data.cores[row.consoleId],
                      onCoreChanged: (v) => _setCore(row.consoleId!, v),
                      shared: data.sharedConsoleIds.contains(row.consoleId),
                      consoleItems: _consoleItems,
                      onConsoleChanged: (v) => _setConsole(row.folder, v),
                      onEmulatorChanged: (v) =>
                          _setEmulator(row.consoleId!, v),
                    ),
                ];
                // Rows of equal-height cards, so a card with a note does not
                // leave its neighbour short.
                return Column(
                  children: [
                    for (var i = 0; i < cards.length; i += columns) ...[
                      if (i > 0) const SizedBox(height: gap),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var j = i; j < i + columns; j++) ...[
                              if (j > i) const SizedBox(width: gap),
                              Expanded(
                                child: j < cards.length
                                    ? cards[j]
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Side by side from 1100px; the emulator list keeps a fixed column
        // and the systems take the rest.
        if (constraints.maxWidth >= 1100) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: systems),
              const SizedBox(width: 20),
              SizedBox(width: 340, child: emulators),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            emulators,
            SizedBox(height: context.hasSideMenuLayout ? 20 : 12),
            systems,
          ],
        );
      },
    );
  }
}

class _SystemCard extends StatelessWidget {
  final _SystemRow row;
  final List<Emulator> emulators;
  final EmulatorConnection? connection;

  /// The RetroArch core in use, or null where there is none to pick.
  final String? core;
  final ValueChanged<String> onCoreChanged;
  final bool shared;
  final List<MapEntry<int, String>> consoleItems;
  final ValueChanged<int?> onConsoleChanged;
  final ValueChanged<String?> onEmulatorChanged;

  const _SystemCard({
    super.key,
    required this.row,
    required this.emulators,
    required this.connection,
    required this.core,
    required this.onCoreChanged,
    required this.shared,
    required this.consoleItems,
    required this.onConsoleChanged,
    required this.onEmulatorChanged,
  });

  bool get _usesRetroArch => emulators.any(
      (e) => e.id == connection?.emulatorId && e.kindId == 'retroarch');

  String get _detectedLabel => row.detected == null
      ? SettingsStrings.consoleNotRecognised
      : ConsoleMap.nameFor(row.detected) ??
          SettingsStrings.consoleId(row.detected!);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final consoleId = row.consoleId;
    final s = row.summary;
    final note = ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);
    // Emulator connections are keyed by console, so a folder with no console
    // has nothing to connect yet; its rows show, disabled, with the reason.
    final connectable = consoleId != null && emulators.isNotEmpty;
    return UiCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _LogoTile(consoleId: consoleId),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          withPlace(row.folder, row.summary.systemPath),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                              fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                        if (consoleId != null &&
                            !ConsoleMap.isRaSupported(consoleId))
                          UiBadge(
                              label: SettingsStrings.noRetroAchievements,
                              color: ui.muted),
                      ],
                    ),
                    Text(
                      SettingsStrings.systemStats(
                        s.totalGames,
                        formatBytes(s.totalSizeBytes),
                      ),
                      style: note.copyWith(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _LabelledField(
            label: SettingsStrings.consoleLabel,
            child: _Box(
              child: UiFocusZoom(
                child: DropdownButton<int?>(
                  key: Key('console-${row.folder}'),
                  isExpanded: true,
                  value: row.override,
                  hint: Text(
                    SettingsStrings.consoleAutoDetect(_detectedLabel),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: ui.text),
                  ),
                  onChanged: onConsoleChanged,
                  items: [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: UiFocusZoom(
                        child: Text(
                          SettingsStrings.consoleAutoDetect(_detectedLabel),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    for (final e in consoleItems)
                      DropdownMenuItem<int?>(
                        value: e.key,
                        child: UiFocusZoom(
                          child: Text(
                            e.value,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _LabelledField(
            label: SettingsStrings.emulatorLabel,
            child: _Box(
              enabled: connectable,
              child: UiFocusZoom(
                child: DropdownButton<String?>(
                  key: Key('emulator-${row.folder}'),
                  isExpanded: true,
                  value: emulators.any((e) => e.id == connection?.emulatorId)
                      ? connection!.emulatorId
                      : null,
                  hint: Text(
                    emulators.isEmpty
                        ? SettingsStrings.noEmulatorsAdded
                        : SettingsStrings.emulatorNotSet,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: connectable ? ui.text : ui.muted),
                  ),
                  onChanged: connectable ? onEmulatorChanged : null,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: UiFocusZoom(
                          child: Text(SettingsStrings.emulatorNotSet)),
                    ),
                    for (final e in emulators)
                      DropdownMenuItem<String?>(
                        value: e.id,
                        child: UiFocusZoom(child: Text(e.name)),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (core != null && _usesRetroArch) ...[
            const SizedBox(height: 8),
            _LabelledField(
              label: SettingsStrings.coreLabel,
              child: _Box(
                child: UiFocusZoom(
                  child: DropdownButton<String>(
                    key: Key('core-${row.folder}'),
                    isExpanded: true,
                    value: core,
                    onChanged: (v) => onCoreChanged(v!),
                    items: [
                      for (final c
                          in EmulatorCatalog.androidCoresFor(consoleId!))
                        DropdownMenuItem<String>(
                          value: c,
                          child: UiFocusZoom(
                            child: Text(
                              EmulatorCatalog.coreName(c),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            _LabelledField(
              child: Text(SettingsStrings.coreNote, style: note),
            ),
          ],
          // Args are desktop-only; Android launches via intent.
          if (!Platform.isAndroid) ...[
            const SizedBox(height: 8),
            _LabelledField(
              label: SettingsStrings.argumentsRowLabel,
              child: connection == null || consoleId == null
                  ? const TextField(
                      enabled: false,
                      decoration: InputDecoration(
                          hintText: SettingsStrings.argumentsHint),
                    )
                  : AutoSaveTextField(
                      key: ValueKey('sysargs-$consoleId'),
                      value: connection!.args,
                      label: SettingsStrings.argumentsHint,
                      onSave: (v) => EmulatorStore.setConnection(
                        consoleId,
                        connection!.emulatorId,
                        v,
                      ),
                    ),
            ),
          ],
          // Connections are keyed by console, not by folder, so folders mapped
          // to the same console cannot differ. Say so rather than letting one
          // card silently change another.
          if (consoleId == null)
            _LabelledField(
              child: Text(SettingsStrings.pickConsoleFirst, style: note),
            )
          else if (shared)
            _LabelledField(
              child: Text(SettingsStrings.sharedConsole, style: note),
            ),
        ],
      ),
    );
  }
}

/// The console logo on the light backdrop full-colour logos need, in every
/// theme (same trick [ConsoleCard] uses).
class _LogoTile extends StatelessWidget {
  final int? consoleId;

  const _LogoTile({required this.consoleId});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      width: 64,
      height: 64,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: ui.cardSurface,
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.hairline, width: ui.borderWidth),
      ),
      child: Theme(
        data: uiTheme(UiTokens.standard),
        child: ConsoleLogo(consoleId: consoleId),
      ),
    );
  }
}

/// A grey label column at the left and its control filling the rest, so the
/// rows of a card line up as a form. With no [label] the child just sits in
/// the control column (a note under the controls). A phone puts the label over
/// its control, so long console names fit.
class _LabelledField extends StatelessWidget {
  final String? label;
  final Widget child;

  const _LabelledField({required this.child, this.label});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (!context.hasSideMenuLayout) {
      return Padding(
        padding: EdgeInsets.only(top: label == null ? 8 : 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (label != null) ...[
              Text(
                label!,
                style: ui.body.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
            ],
            child,
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(top: label == null ? 8 : 0),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: label == null
                ? null
                : Text(label!,
                    style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// The control-height box a bare [DropdownButton] sits in. Dimmed when
/// [enabled] is false.
class _Box extends StatelessWidget {
  final Widget child;
  final bool enabled;

  const _Box({required this.child, this.enabled = true});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      height: context.controlHeight,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: BoxDecoration(
        color: ui.surface,
        borderRadius: ui.roundMd,
        border: Border.all(
            color: enabled ? ui.border : ui.hairline, width: ui.borderWidth),
      ),
      child: DefaultTextStyle.merge(
        style: ui.body,
        child: DropdownButtonHideUnderline(child: child),
      ),
    );
  }
}
