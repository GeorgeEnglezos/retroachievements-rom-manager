import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../services/log_service.dart';
import '../theme/ui_tokens.dart';
import '../widgets/page_header.dart';
import '../widgets/ui/ui_button.dart';
import '../widgets/ui/ui_focusable.dart';
import '../strings.dart';

class LogsScreen extends StatefulWidget {
  const LogsScreen({super.key});

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  // null = live session view
  String? _selectedLogFile;
  String? _selectedLogContent;
  List<File> _logFiles = [];
  bool _loadingFile = false;

  @override
  void initState() {
    super.initState();
    _refreshFileList();
  }

  Future<void> _refreshFileList() async {
    final dir = LogService.logFolderPath;
    if (dir == null) return;
    final d = Directory(dir);
    if (!await d.exists()) return;

    final files = await d
        .list()
        .where((e) => e is File && p.basename(e.path).startsWith('session_'))
        .cast<File>()
        .toList();

    files.sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));

    if (mounted) setState(() => _logFiles = files);
  }

  Future<void> _selectFile(File file) async {
    setState(() {
      _selectedLogFile = file.path;
      _loadingFile = true;
      _selectedLogContent = null;
    });
    final content = await file.readAsString();
    if (mounted) {
      setState(() {
        _selectedLogContent = content;
        _loadingFile = false;
      });
    }
  }

  void _selectLive() {
    setState(() {
      _selectedLogFile = null;
      _selectedLogContent = null;
    });
  }

  String _friendlyName(String path) {
    final base = p.basenameWithoutExtension(path);
    // session_2026-03-22_14-05-30 → 2026-03-22 14:05:30
    return base
        .replaceFirst('session_', '')
        .replaceFirst('_', ' ')
        .replaceAllMapped(
          RegExp(r'(\d{2})-(\d{2})-(\d{2})$'),
          (m) => LogsStrings.sessionTime(m[1], m[2], m[3]),
        );
  }

  Color _levelColor(LogLevel level, BuildContext context) {
    switch (level) {
      case LogLevel.debug:
        return context.ui.muted;
      case LogLevel.info:
        return Theme.of(context).colorScheme.onSurfaceVariant;
      case LogLevel.warning:
        return context.ui.warning;
      case LogLevel.error:
        return Theme.of(context).colorScheme.error;
    }
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: _selectedLogContent!));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(LogsStrings.copiedToClipboard)),
    );
  }

  @override
  Widget build(BuildContext context) =>
      context.hasSideMenuLayout ? _wide(context) : _narrow(context);

  // A desktop window: the page header, the session list on the left and the
  // open session's lines in a panel on the right.
  Widget _wide(BuildContext context) {
    final ui = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: LogsStrings.title,
          subtitle: LogsStrings.subtitle,
          actions: [
            UiButton(
              label: LogsStrings.refresh,
              icon: Icons.refresh,
              variant: UiButtonVariant.secondary,
              onPressed: _refreshFileList,
            ),
            if (_selectedLogFile == null)
              const _DangerOutlineButton(
                label: LogsStrings.clearSession,
                icon: Icons.delete_outline,
                onPressed: LogService.clear,
              ),
            if (_selectedLogContent != null)
              UiButton(
                label: LogsStrings.copy,
                icon: Icons.copy,
                variant: UiButtonVariant.secondary,
                onPressed: _copy,
              ),
          ],
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 232,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: ui.hairline)),
                ),
                child: _sessionList(ui),
              ),
              Expanded(
                child: ColoredBox(
                  color: ui.surface,
                  child: ListenableBuilder(
                    listenable: LogService.instance,
                    builder: (context, _) => _panel(ui, LogService.entries),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sessionList(UiTokens ui) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _NavItem(
            height: 44,
            selected: _selectedLogFile == null,
            onTap: _selectLive,
            leading: Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                  color: Colors.green, shape: BoxShape.circle),
            ),
            label: LogsStrings.currentSession,
            trailing: Text(LogsStrings.live,
                style: ui.body.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: ui.accent)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 20, 10, 8),
            child: Text(LogsStrings.savedSessions,
                style: ui.body.copyWith(fontSize: 12, color: ui.muted)),
          ),
          if (_logFiles.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(LogsStrings.noSavedLogs,
                  style: ui.body.copyWith(color: ui.muted)),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _logFiles.length,
                itemBuilder: (context, i) {
                  final file = _logFiles[i];
                  return _NavItem(
                    height: 36,
                    selected: _selectedLogFile == file.path,
                    onTap: () => _selectFile(file),
                    label: _friendlyName(file.path),
                  );
                },
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 24, 10, 0),
            child: Text(LogsStrings.openSavedHint,
                style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
          ),
        ],
      );

  // The right panel: a bar naming the session with its counts, then its lines.
  Widget _panel(UiTokens ui, List<LogEntry> entries) {
    final live = _selectedLogFile == null;
    final muted = ui.body.copyWith(color: ui.muted);
    final String? detail;
    final trailing = <String>[];
    final Widget body;
    if (live) {
      // ponytail: the live buffer keeps the last 500 lines, so after that
      // "Started" is the oldest kept line, not the session start. Read the
      // session file's name if that matters.
      final first = entries.isEmpty ? null : entries.first.timestamp;
      detail = first == null
          ? null
          : LogsStrings.started(GameStrings.shortDate(first),
              _stamp(first).substring(0, 8), entries.length);
      trailing.addAll([
        LogsStrings.errors(
            entries.where((e) => e.level == LogLevel.error).length),
        LogsStrings.warnings(
            entries.where((e) => e.level == LogLevel.warning).length),
        LogsStrings.following,
      ]);
      body = _LiveView(
        entries: entries,
        levelColor: (level) => _levelColor(level, context),
        secondary: ui.muted,
        wide: true,
      );
    } else {
      final content = _selectedLogContent;
      detail = content == null || content.isEmpty
          ? null
          : LogsStrings.lineCount(content.trimRight().split('\n').length);
      body = _loadingFile
          ? const Center(child: CircularProgressIndicator())
          : _FileView(content: content ?? '', secondary: ui.muted, wide: true);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: ui.hairline)),
          ),
          child: Row(
            children: [
              Text(live ? LogsStrings.currentSession : _friendlyName(_selectedLogFile!),
                  style: ui.body.copyWith(
                      fontSize: 16, fontWeight: FontWeight.w600)),
              if (detail != null) ...[
                const SizedBox(width: 14),
                Expanded(
                  child: Text(detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted),
                ),
              ] else
                const Spacer(),
              for (final t in trailing) ...[
                const SizedBox(width: 16),
                Text(t, style: muted),
              ],
            ],
          ),
        ),
        Expanded(child: body),
      ],
    );
  }

  // A phone or narrow window: today's layout, the shell's tab bar above it.
  Widget _narrow(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    // The shell already shows the tab title on mobile; avoid a doubled header.
    final wide = MediaQuery.sizeOf(context).width >= kBreakWide;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: wide ? const Text(LogsStrings.title) : null,
        actions: [
          if (_selectedLogFile == null)
            UiFocusZoom(
              child: IconButton(
                onPressed: LogService.clear,
                icon: const Icon(Icons.delete_outline),
                tooltip: LogsStrings.clearSessionTooltip,
              ),
            ),
          if (_selectedLogContent != null)
            UiFocusZoom(
              child: IconButton(
                onPressed: _copy,
                icon: const Icon(Icons.copy),
                tooltip: LogsStrings.copyTooltip,
              ),
            ),
          UiFocusZoom(
            child: IconButton(
              onPressed: _refreshFileList,
              icon: const Icon(Icons.refresh),
              tooltip: LogsStrings.refreshTooltip,
            ),
          ),
        ],
      ),
      // Rebuild whenever LogService notifies (new entries / cleared).
      body: ListenableBuilder(
        listenable: LogService.instance,
        builder: (context, _) {
          final liveEntries = LogService.entries;
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left: file list
                SizedBox(
                  // Narrower sidebar on phones so the detail pane isn't squeezed.
                  width: MediaQuery.sizeOf(context).width < kBreakCompact ? 120 : 200,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Live session entry
                      _FileListTile(
                        label: LogsStrings.currentSession,
                        icon: Icons.circle,
                        iconColor: Colors.greenAccent,
                        selected: _selectedLogFile == null,
                        onTap: _selectLive,
                      ),
                      const SizedBox(height: 4),
                      const Divider(),
                      const SizedBox(height: 4),
                      if (_logFiles.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            LogsStrings.noSavedLogs,
                            style: TextStyle(color: secondary, fontSize: 12),
                          ),
                        )
                      else
                        Expanded(
                          child: ListView.builder(
                            itemCount: _logFiles.length,
                            itemBuilder: (context, i) {
                              final file = _logFiles[i];
                              return _FileListTile(
                                label: _friendlyName(file.path),
                                icon: Icons.description_outlined,
                                selected: _selectedLogFile == file.path,
                                onTap: () => _selectFile(file),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),

                const SizedBox(width: 16),
                const VerticalDivider(),
                const SizedBox(width: 16),

                // Right: content
                Expanded(
                  child: _selectedLogFile == null
                      ? _LiveView(
                          entries: liveEntries,
                          levelColor: (level) => _levelColor(level, context),
                          secondary: secondary,
                        )
                      : _loadingFile
                          ? const Center(child: CircularProgressIndicator())
                          : _FileView(
                              content: _selectedLogContent ?? '',
                              secondary: secondary,
                            ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// Sub-widgets

class _FileListTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color? iconColor;
  final bool selected;
  final VoidCallback onTap;

  const _FileListTile({
    required this.label,
    required this.icon,
    this.iconColor,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textColor = scheme.onSurfaceVariant;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: UiFocusZoom(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.15)
                  : Colors.transparent,
              borderRadius: context.ui.roundSm,
            ),
            child: Row(
              children: [
                Icon(icon, size: 14, color: iconColor ?? textColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      color: selected ? scheme.primary : textColor,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// HH:MM:SS.mmm with the date dropped, the time column of a wide log row.
String _stamp(DateTime t) => t.toIso8601String().substring(11, 23);

class _LiveView extends StatefulWidget {
  final List<LogEntry> entries;
  final Color Function(LogLevel) levelColor;
  final Color secondary;
  // Wide: one row per line in columns (time, level, source: message).
  final bool wide;

  const _LiveView({
    required this.entries,
    required this.levelColor,
    required this.secondary,
    this.wide = false,
  });

  @override
  State<_LiveView> createState() => _LiveViewState();
}

class _LiveViewState extends State<_LiveView> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_LiveView old) {
    super.didUpdateWidget(old);
    if (widget.entries.length != old.entries.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: UiMotion.medium,
            curve: UiMotion.curve,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty) {
      return Center(
        child: Text(
          LogsStrings.noLogsYet,
          style: TextStyle(color: widget.secondary),
        ),
      );
    }

    if (widget.wide) {
      return SelectionArea(
        child: ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.symmetric(vertical: 12),
          itemCount: widget.entries.length,
          itemBuilder: (context, index) =>
              _WideLogRow(entry: widget.entries[index]),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      itemCount: widget.entries.length,
      itemBuilder: (context, index) {
        final e = widget.entries[index];
        final ts = e.timestamp
            .toIso8601String()
            .replaceRange(10, 11, ' ')
            .substring(0, 23);
        final color = widget.levelColor(e.level);

        // One rich line that wraps instead of a horizontal Row of fixed-width
        // fields, which overflowed on narrow/phone widths.
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: SelectableText.rich(
            TextSpan(
              style: context.ui.mono.copyWith(fontSize: 11),
              children: [
                TextSpan(text: LogsStrings.entryTime(ts), style: TextStyle(color: widget.secondary)),
                TextSpan(
                  text: LogsStrings.entryLevel(e.level.name.toUpperCase().padRight(5)),
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
                TextSpan(
                  text: LogsStrings.entrySource(e.source),
                  style: TextStyle(color: color, fontWeight: FontWeight.w600),
                ),
                TextSpan(text: e.message, style: TextStyle(color: color)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FileView extends StatelessWidget {
  final String content;
  final Color secondary;
  final bool wide;

  const _FileView({
    required this.content,
    required this.secondary,
    this.wide = false,
  });

  @override
  Widget build(BuildContext context) {
    if (content.isEmpty) {
      return Center(
        child: Text(
          LogsStrings.emptyLogFile,
          style: TextStyle(color: secondary),
        ),
      );
    }

    if (wide) {
      final ui = context.ui;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SelectableText(
          content,
          style: ui.mono.copyWith(fontSize: 13, height: 21 / 13, color: ui.text),
        ),
      );
    }
    return SingleChildScrollView(
      child: SelectableText(
        content,
        style: context.ui.mono.copyWith(fontSize: 11, color: secondary),
      ),
    );
  }
}

/// One live line on a desktop window: time, a level column, then
/// "source: message". Debug lines are muted; warnings and errors get a
/// tinted row in their own colour, the level in bold.
class _WideLogRow extends StatelessWidget {
  final LogEntry entry;
  const _WideLogRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final level = entry.level;
    final flagged = level == LogLevel.warning || level == LogLevel.error;
    final color = switch (level) {
      LogLevel.debug => ui.muted,
      LogLevel.info => ui.text,
      LogLevel.warning => ui.accent,
      LogLevel.error => ui.danger,
    };
    final style = ui.mono.copyWith(fontSize: 13, height: 21 / 13, color: color);
    return Container(
      color: flagged ? ui.surfaceAlt : null,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_stamp(entry.timestamp), style: style),
          const SizedBox(width: 16),
          SizedBox(
            width: 48,
            child: Text(
              level == LogLevel.warning
                  ? LogsStrings.warn
                  : level.name.toUpperCase(),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
              style: flagged
                  ? style.copyWith(fontWeight: FontWeight.w700)
                  : style,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              LogsStrings.entrySource(entry.source) + entry.message,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

/// A session in the left list: tinted with the accent label when open.
class _NavItem extends StatelessWidget {
  final double height;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;
  final String label;
  final Widget? trailing;

  const _NavItem({
    required this.height,
    required this.selected,
    required this.onTap,
    this.leading,
    required this.label,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiFocusable(
      onPressed: onTap,
      borderRadius: ui.roundMd,
      flourish: FocusFlourish.none,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: ui.roundMd,
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: selected ? ui.surfaceAlt : null,
              borderRadius: ui.roundMd,
            ),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 10)],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(
                      color: selected ? ui.accent : ui.text,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The header's Clear button: [UiButton]'s secondary shape with a red
/// outline and label, since it throws away the live lines.
class _DangerOutlineButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  const _DangerOutlineButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return UiFocusable(
      onPressed: onPressed,
      borderRadius: ui.roundMd,
      flourish: FocusFlourish.none,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPressed,
          borderRadius: ui.roundMd,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: ui.surface,
              borderRadius: ui.roundMd,
              border: Border.all(color: ui.danger, width: ui.borderWidth),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: ui.danger),
                const SizedBox(width: 8),
                Text(label,
                    style: ui.body.copyWith(
                        fontWeight: FontWeight.w600, color: ui.danger)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
