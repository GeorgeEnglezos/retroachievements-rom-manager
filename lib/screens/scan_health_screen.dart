import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/folder_stats.dart' show formatBytes, groupedCount;
import '../models/home_index.dart';
import '../services/library.dart';
import '../services/library_export.dart';
import '../services/library_folder.dart';
import '../services/library_pdf_export.dart';
import '../services/log_service.dart';
import '../services/scan_health.dart';
import '../theme/ui_tokens.dart';
import '../widgets/page_back_crumb.dart';
import '../widgets/page_header.dart';
import '../widgets/side_menu_frame.dart';
import '../widgets/ui/ui_button.dart';
import '../widgets/ui/ui_card.dart';
import '../widgets/ui/ui_chip.dart';
import '../widgets/ui/ui_dialog.dart';
import '../widgets/ui/ui_dropdown.dart';
import '../widgets/ui/ui_progress_bar.dart';
import '../widgets/ui/ui_segmented.dart';
import '../strings.dart';

/// Read-only summary of the scanned library, plus report export. Turns the raw
/// scan results ([Library]) into decision-oriented counts, and lets the user
/// export them as CSV / JSON / Markdown, or one system as CSV / Markdown / PDF.
class ScanHealthScreen extends StatefulWidget {
  // Injectable for tests; defaults to the shared instance.
  final Library? library;

  const ScanHealthScreen({super.key, this.library});

  @override
  State<ScanHealthScreen> createState() => _ScanHealthScreenState();
}

class _ScanHealthScreenState extends State<ScanHealthScreen> {
  late final Library _store = widget.library ?? Library.instance;
  ScanHealth? _health;
  List<SystemSummary> _systems = const [];
  List<SearchIndexEntry> _rows = const [];

  // Where the last export landed, shown under the card that made it.
  String? _reportSavedTo;
  String? _systemSavedTo;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final systems = await _store.summaries();
    final rows = await _store.searchIndex();
    if (!mounted) return;
    setState(() {
      _systems = systems;
      _rows = rows;
      _health = ScanHealth.fromIndex(systems, rows);
    });
  }

  Future<void> _export(String ext, String Function() build) async {
    final path = await _saveTo(
        ScanHealthStrings.reportFileName(ext), (f) => f.writeAsString(build()));
    if (path != null && mounted) setState(() => _reportSavedTo = path);
  }

  /// Prompts for a path then runs [write] against the chosen file. Returns the
  /// path written, or null when cancelled or failed (failure shows a
  /// snackbar).
  Future<String?> _saveTo(
      String fileName, Future<void> Function(File) write) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: ScanHealthStrings.exportDialogTitle,
        fileName: fileName,
      );
      if (path == null) return null; // cancelled
      await write(File(path));
      return path;
    } catch (e) {
      LogService.error('ScanHealthScreen/export', 'Failed', err: e);
      messenger.showSnackBar(
          const SnackBar(content: Text(ScanHealthStrings.exportFailed)));
      return null;
    }
  }

  Future<void> _exportSystem() async {
    final cfg = await showDialog<_SystemExportConfig>(
      context: context,
      builder: (_) => _SystemExportDialog(systems: _systems),
    );
    if (cfg == null || !mounted) return;

    final rows = _rows.where((r) => r.systemPath == cfg.systemPath).toList();
    final opts = SystemReportOptions(fields: cfg.fields, limit: cfg.limit);
    final base = ScanHealthStrings.systemReportBase(cfg.systemName);
    final path = switch (cfg.format) {
      'csv' => await _saveTo('$base.csv',
          (f) => f.writeAsString(LibraryExport.systemCsv(rows, opts))),
      'md' => await _saveTo(
          '$base.md',
          (f) => f.writeAsString(
              LibraryExport.systemMarkdown(cfg.systemName, rows, opts))),
      _ => await _saveTo(
          '$base.pdf',
          (f) async =>
              f.writeAsBytes(await buildSystemPdf(cfg.systemName, rows, opts))),
    };
    if (path != null && mounted) setState(() => _systemSavedTo = path);
  }

  @override
  Widget build(BuildContext context) {
    final h = _health;
    final body = h == null
        ? const Center(child: CircularProgressIndicator())
        : _body(h);
    if (!context.hasSideMenuLayout) {
      return Scaffold(
        appBar: AppBar(title: const Text(ScanHealthStrings.title)),
        body: body,
      );
    }
    return Scaffold(
      backgroundColor: context.ui.background,
      body: SideMenuFrame(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: ScanHealthStrings.title,
              subtitle: h == null
                  ? null
                  : ScanHealthStrings.headerSummary(
                      groupedCount(h.totalRoms), h.systems),
              leading: const PageBackCrumb(crumb: FolderStrings.crumbLibrary),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  Widget _body(ScanHealth h) {
    // Share of all ROMs, except "with progress", which is of supported games.
    double of(int n, int total) => total == 0 ? 0 : n / total;
    final folder = libraryFolderListenable.value ?? '';
    final counts = <Widget>[
      _CountCard(
        icon: Icons.videogame_asset,
        title: ScanHealthStrings.totalRoms,
        value: h.totalRoms,
        note: ScanHealthStrings.filesFoundIn(folder),
      ),
      _CountCard(
        icon: Icons.check_circle,
        color: Colors.green,
        title: ScanHealthStrings.supported,
        value: h.supported,
        note: ScanHealthStrings.supportedNote,
        share: of(h.supported, h.totalRoms),
      ),
      _CountCard(
        icon: Icons.cancel,
        color: Colors.red,
        title: ScanHealthStrings.unsupported,
        value: h.unsupported,
        note: ScanHealthStrings.unsupportedNote,
        share: of(h.unsupported, h.totalRoms),
      ),
      _CountCard(
        icon: Icons.cloud_download_outlined,
        title: ScanHealthStrings.notFetched,
        value: h.notFetched,
        note: ScanHealthStrings.notFetchedNote,
        share: of(h.notFetched, h.totalRoms),
      ),
      _CountCard(
        icon: Icons.emoji_events,
        color: Colors.amber,
        title: ScanHealthStrings.withProgress,
        value: h.withProgress,
        note: ScanHealthStrings.withProgressNote,
        share: of(h.withProgress, h.supported),
      ),
      _CountCard(
        icon: Icons.dns,
        title: LibraryStrings.systems,
        value: h.systems,
        note: ScanHealthStrings.systemsNote,
      ),
    ];
    final exports = <Widget>[
      _ExportCard(
        title: ScanHealthStrings.exportReport,
        hint: ScanHealthStrings.exportReportHint,
        savedTo: _reportSavedTo,
        buttons: [
          _ExportButton(
            label: ScanHealthStrings.csv,
            onPressed: () => _export('csv', () => LibraryExport.toCsv(_rows)),
          ),
          _ExportButton(
            label: ScanHealthStrings.json,
            onPressed: () =>
                _export('json', () => LibraryExport.toJson(_systems, _rows)),
          ),
          _ExportButton(
            label: ScanHealthStrings.markdown,
            onPressed: () => _export(
                'md', () => LibraryExport.toMarkdown(_systems, _rows)),
          ),
        ],
      ),
      _ExportCard(
        title: ScanHealthStrings.exportOneSystem,
        hint: ScanHealthStrings.exportOneSystemHint,
        savedTo: _systemSavedTo,
        buttons: [
          _ExportButton(
            label: ScanHealthStrings.exportSystemButton,
            onPressed: _systems.isEmpty ? null : _exportSystem,
          ),
        ],
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        // Three count cards a row on a desktop window, one on a phone.
        final wide = box.maxWidth >= 700;
        return ListView(
          padding: EdgeInsets.fromLTRB(wide ? 29 : 16, 20, wide ? 29 : 16, 20),
          children: [
            _SummaryCard(health: h, wide: wide),
            const SizedBox(height: 16),
            if (wide) ...[
              for (var i = 0; i < counts.length; i += 3) ...[
                SizedBox(
                  height: 212,
                  child: _gapRow([
                    for (final c in counts.skip(i).take(3)) Expanded(child: c),
                  ]),
                ),
                const SizedBox(height: 16),
              ],
              IntrinsicHeight(
                child: _gapRow([for (final e in exports) Expanded(child: e)]),
              ),
            ] else ...[
              for (final c in counts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SizedBox(height: 212, child: c),
                ),
              for (final e in exports)
                Padding(padding: const EdgeInsets.only(bottom: 12), child: e),
            ],
          ],
        );
      },
    );
  }

  Widget _gapRow(List<Widget> children) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 16),
            children[i],
          ],
        ],
      );
}

/// The headline: supported share of looked-up games with its bar, and the
/// library's total size behind a hairline at the right.
class _SummaryCard extends StatelessWidget {
  final ScanHealth health;
  final bool wide;
  const _SummaryCard({required this.health, required this.wide});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final h = health;
    final pct = (h.supportedRatio * 100).round();
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            Text(ScanHealthStrings.supportedHeadline(pct),
                style: ui.body.copyWith(
                    fontSize: 20, height: 26 / 20, fontWeight: FontWeight.w700)),
            Text(
                ScanHealthStrings.supportedDetail(groupedCount(h.supported),
                    groupedCount(h.supported + h.unsupported)),
                style: ui.body.copyWith(color: ui.muted)),
          ],
        ),
        const SizedBox(height: 12),
        _ShareBar(value: h.supportedRatio, color: ui.progress),
      ],
    );
    final size = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(ScanHealthStrings.totalSize,
            style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
        Text(formatBytes(h.totalSizeBytes),
            style: ui.body.copyWith(
                fontSize: 28, height: 34 / 28, fontWeight: FontWeight.w700)),
      ],
    );
    return UiCard(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      child: wide
          ? IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(child: main),
                  const SizedBox(width: 32),
                  Container(width: 1, color: ui.hairline),
                  const SizedBox(width: 32),
                  size,
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [main, const SizedBox(height: 16), size],
            ),
    );
  }
}

/// A 25-block bar with its whole percent beside it.
class _ShareBar extends StatelessWidget {
  final double value;
  final Color color;
  const _ShareBar({required this.value, required this.color});

  @override
  Widget build(BuildContext context) => UiProgressBar(
        value: value,
        height: 12,
        segments: 25,
        color: color,
        count: ScanHealthStrings.percent((value * 100).round()),
      );
}

/// One count: the icon and title, the big number, what it counts, and (when
/// it is a share of something) the bar at the bottom.
class _CountCard extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String title;
  final int value;
  final String note;
  final double? share;

  const _CountCard({
    required this.icon,
    this.color,
    required this.title,
    required this.value,
    required this.note,
    this.share,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color ?? ui.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: ui.body
                        .copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(groupedCount(value),
              style: ui.mono.copyWith(
                  fontSize: 44,
                  height: 52 / 44,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.88)),
          Text(note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ui.body.copyWith(color: ui.muted)),
          if (share != null) ...[
            const Spacer(),
            const SizedBox(height: 12),
            _ShareBar(value: share!, color: color ?? ui.primary),
          ],
        ],
      ),
    );
  }
}

class _ExportCard extends StatelessWidget {
  final String title;
  final String hint;
  final List<Widget> buttons;
  final String? savedTo;

  const _ExportCard({
    required this.title,
    required this.hint,
    required this.buttons,
    this.savedTo,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiCard(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: ui.body.copyWith(
                  fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(hint, style: ui.body.copyWith(color: ui.muted)),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: buttons),
          if (savedTo != null) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Icon(Icons.check, size: 14, color: ui.text),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(ScanHealthStrings.savedTo(savedTo!),
                      style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ExportButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const _ExportButton({required this.label, this.onPressed});

  @override
  Widget build(BuildContext context) => UiButton(
        label: label,
        icon: Icons.file_download_outlined,
        variant: UiButtonVariant.secondary,
        onPressed: onPressed,
      );
}

/// The user's choices from [_SystemExportDialog].
class _SystemExportConfig {
  final String systemPath;
  final String systemName;
  final Set<GameField> fields;
  final int? limit;
  final String format; // 'csv' | 'md' | 'pdf'

  _SystemExportConfig({
    required this.systemPath,
    required this.systemName,
    required this.fields,
    required this.limit,
    required this.format,
  });
}

/// Picks a system, the fields and how many games, then a format. Pops a
/// [_SystemExportConfig] (the format is chosen by which format button is
/// tapped) or null on cancel.
class _SystemExportDialog extends StatefulWidget {
  const _SystemExportDialog({required this.systems});

  final List<SystemSummary> systems;

  @override
  State<_SystemExportDialog> createState() => _SystemExportDialogState();
}

class _SystemExportDialogState extends State<_SystemExportDialog> {
  late SystemSummary _system = widget.systems.first;
  final _fields = <GameField>{
    GameField.hasAchievements,
    GameField.progress,
    GameField.size,
  };
  int? _limit; // null = All

  static const _fieldLabels = {
    GameField.hasAchievements: ScanHealthStrings.hasAchievements,
    GameField.progress: ScanHealthStrings.progress,
    GameField.size: ScanHealthStrings.size,
  };

  _SystemExportConfig _config(String format) => _SystemExportConfig(
        systemPath: _system.systemPath,
        systemName: _system.name,
        fields: _fields,
        limit: _limit,
        format: format,
      );

  Widget _format(String label, String format) => UiButton(
        label: label,
        variant: UiButtonVariant.secondary,
        onPressed: () => Navigator.pop(context, _config(format)),
      );

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    Widget label(String text) => SizedBox(
          width: 76,
          child: Text(text, style: ui.body.copyWith(fontWeight: FontWeight.w600)),
        );
    Widget row(String text, Widget control) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            children: [
              label(text),
              const SizedBox(width: 10),
              Flexible(child: control),
            ],
          ),
        );
    return UiDialog(
      title: ScanHealthStrings.exportOneSystem,
      actions: [
        // Cancel at the left, the formats at the right. Wrap hands each child
        // the full width, so the Spacer has room to push.
        SizedBox(
          width: double.infinity,
          child: Row(
            children: [
              UiButton(
                label: LibraryStrings.cancelButton,
                variant: UiButtonVariant.secondary,
                onPressed: () => Navigator.pop(context),
              ),
              const Spacer(),
              _format(ScanHealthStrings.csv, 'csv'),
              const SizedBox(width: 8),
              _format(ScanHealthStrings.markdown, 'md'),
              const SizedBox(width: 8),
              _format(ScanHealthStrings.pdf, 'pdf'),
            ],
          ),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row(
            ScanHealthStrings.systemLabel,
            UiDropdown<SystemSummary>(
              value: _system,
              items: [
                for (final s in widget.systems) (value: s, label: s.name),
              ],
              onChanged: (s) => setState(() => _system = s),
            ),
          ),
          row(
            ScanHealthStrings.fieldsLabel,
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final f in GameField.values)
                  UiChip(
                    label: _fieldLabels[f]!,
                    selected: _fields.contains(f),
                    icon: _fields.contains(f) ? Icons.check : null,
                    onTap: () => setState(() =>
                        _fields.contains(f) ? _fields.remove(f) : _fields.add(f)),
                  ),
              ],
            ),
          ),
          row(
            ScanHealthStrings.howMany,
            UiSegmented<int?>(
              value: _limit,
              segments: const [
                (value: 10, label: '10', icon: null),
                (value: 50, label: '50', icon: null),
                (value: null, label: ScanHealthStrings.all, icon: null),
              ],
              onChanged: (v) => setState(() => _limit = v),
            ),
          ),
        ],
      ),
    );
  }
}
