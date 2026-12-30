import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../services/log_service.dart';
import '../theme/ui_tokens.dart';
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/ui/ui_button.dart';
import '../widgets/ui/ui_focusable.dart';
import '../widgets/ui/ui_sheet.dart';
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
            leading: const _LiveDot(),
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
      );
    } else {
      final content = _selectedLogContent;
      detail = content == null || content.isEmpty
          ? null
          : LogsStrings.lineCount(content.trimRight().split('\n').length);
      body = _loadingFile
          ? const Center(child: CircularProgressIndicator())
          : _FileView(content: content ?? '');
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

  // A phone or narrow window: the session picker under the header, then the
  // open session's lines over the full width.
  Widget _narrow(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PhoneHeader(
            title: LogsStrings.title,
            actions: [
              if (_selectedLogFile == null)
                const PhoneIconButton(
                  icon: Icons.delete_outline,
                  size: 20,
                  tooltip: LogsStrings.clearSessionTooltip,
                  onPressed: LogService.clear,
                ),
              if (_selectedLogContent != null)
                PhoneIconButton(
                  icon: Icons.copy,
                  size: 20,
                  tooltip: LogsStrings.copyTooltip,
                  onPressed: _copy,
                ),
              PhoneIconButton(
                icon: Icons.refresh,
                size: 20,
                tooltip: LogsStrings.refreshTooltip,
                onPressed: _refreshFileList,
              ),
            ],
          ),
          Expanded(
            // Rebuild whenever LogService notifies (new entries / cleared).
            child: ListenableBuilder(
              listenable: LogService.instance,
              builder: (context, _) =>
                  _phoneSession(context.ui, LogService.entries),
            ),
          ),
        ],
      );

  Widget _phoneSession(UiTokens ui, List<LogEntry> entries) {
    final live = _selectedLogFile == null;
    final content = _selectedLogContent;
    int count(LogLevel level) => entries.where((e) => e.level == level).length;
    final String? lines;
    if (live) {
      lines = entries.isEmpty
          ? null
          : LogsStrings.dayLines(
              GameStrings.shortDate(entries.first.timestamp), entries.length);
    } else {
      lines = content == null || content.isEmpty
          ? null
          : LogsStrings.lineCount(content.trimRight().split('\n').length);
    }
    final muted = ui.body.copyWith(fontSize: 13, color: ui.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: ui.hairline)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SessionPicker(
                label: live
                    ? LogsStrings.currentSession
                    : _friendlyName(_selectedLogFile!),
                live: live,
                onTap: _pickSession,
              ),
              if (lines != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text(lines, style: muted)),
                    if (live)
                      Text(
                        [
                          LogsStrings.errors(count(LogLevel.error)),
                          LogsStrings.warnings(count(LogLevel.warning)),
                        ].join(CommonStrings.listSep),
                        style: muted,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: ColoredBox(
            color: ui.surface,
            child: live
                ? _LiveView(entries: entries, phone: true)
                : _loadingFile
                    ? const Center(child: CircularProgressIndicator())
                    : _FileView(content: content ?? '', phone: true),
          ),
        ),
      ],
    );
  }

  void _pickSession() => showUiSheet<void>(context, (context) {
        void pick(VoidCallback open) {
          Navigator.of(context).pop();
          open();
        }

        final muted = context.ui.body.copyWith(color: context.ui.muted);
        return UiSheet(
          title: LogsStrings.sessions,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiActionRow(
                icon: Icons.sensors,
                label: LogsStrings.currentSession,
                selected: _selectedLogFile == null,
                onTap: () => pick(_selectLive),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(LogsStrings.savedSessions,
                    style: muted.copyWith(fontSize: 13)),
              ),
              if (_logFiles.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text(LogsStrings.noSavedLogs, style: muted),
                ),
              for (final file in _logFiles)
                UiActionRow(
                  icon: Icons.description_outlined,
                  label: _friendlyName(file.path),
                  selected: _selectedLogFile == file.path,
                  onTap: () => pick(() => _selectFile(file)),
                ),
            ],
          ),
        );
      });
}

// Sub-widgets

/// The phone's session field; a tap opens the list of sessions.
class _SessionPicker extends StatelessWidget {
  final String label;
  final bool live;
  final VoidCallback onTap;
  const _SessionPicker(
      {required this.label, required this.live, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Semantics(
      button: true,
      child: UiFocusZoom(
        child: Material(
          color: ui.surface,
          shape: RoundedRectangleBorder(
            borderRadius: ui.roundMd,
            side: BorderSide(color: ui.border, width: ui.borderWidth),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 44,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    if (live) ...[
                      const _LiveDot(),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ui.body
                                    .copyWith(fontWeight: FontWeight.w600)),
                          ),
                          if (live) ...[
                            const SizedBox(width: 10),
                            Text(LogsStrings.live,
                                style: ui.body.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: ui.accent)),
                          ],
                        ],
                      ),
                    ),
                    Icon(Icons.expand_more, size: 20, color: ui.muted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveDot extends StatelessWidget {
  const _LiveDot();

  @override
  Widget build(BuildContext context) => Container(
        width: 8,
        height: 8,
        decoration:
            const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
      );
}

// HH:MM:SS.mmm with the date dropped, the time column of a wide log row.
String _stamp(DateTime t) => t.toIso8601String().substring(11, 23);

class _LiveView extends StatefulWidget {
  final List<LogEntry> entries;
  // Stacks each line's message under its time, level and source.
  final bool phone;

  const _LiveView({required this.entries, this.phone = false});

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
          style: context.ui.body.copyWith(color: context.ui.muted),
        ),
      );
    }

    final entries = widget.entries;
    return SelectionArea(
      child: ListView.builder(
        controller: _scroll,
        padding: EdgeInsets.symmetric(vertical: widget.phone ? 0 : 12),
        itemCount: entries.length + (widget.phone ? 1 : 0),
        itemBuilder: (context, i) {
          if (!widget.phone) return _WideLogRow(entry: entries[i]);
          if (i < entries.length) return _PhoneLogRow(entry: entries[i]);
          final ui = context.ui;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(LogsStrings.following,
                style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
          );
        },
      ),
    );
  }
}

class _FileView extends StatelessWidget {
  final String content;
  final bool phone;

  const _FileView({required this.content, this.phone = false});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (content.isEmpty) {
      return Center(
        child: Text(
          LogsStrings.emptyLogFile,
          style: ui.body.copyWith(color: ui.muted),
        ),
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.all(phone ? 16 : 24),
      child: SelectableText(
        content,
        style: ui.mono.copyWith(fontSize: 13, height: 21 / 13, color: ui.text),
      ),
    );
  }
}

String _levelName(LogLevel level) => level == LogLevel.warning
    ? LogsStrings.warn
    : level.name.toUpperCase();

Color _levelColor(UiTokens ui, LogLevel level) => switch (level) {
      LogLevel.debug => ui.muted,
      LogLevel.info => ui.accent,
      LogLevel.warning => ui.accent,
      LogLevel.error => ui.danger,
    };

/// One live line on a phone: time, level and source in small print, the
/// message under them over the full width.
class _PhoneLogRow extends StatelessWidget {
  final LogEntry entry;
  const _PhoneLogRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final level = entry.level;
    final small =
        ui.mono.copyWith(fontSize: 12, height: 16 / 12, color: ui.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: level == LogLevel.warning || level == LogLevel.error
            ? ui.surfaceAlt
            : null,
        border: Border(bottom: BorderSide(color: ui.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(_stamp(entry.timestamp).substring(0, 8), style: small),
              const SizedBox(width: 8),
              Text(_levelName(level),
                  style: small.copyWith(
                      color: _levelColor(ui, level),
                      fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(entry.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(entry.message,
              style: ui.body.copyWith(fontSize: 13, height: 18 / 13)),
        ],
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
    final color =
        level == LogLevel.info ? ui.text : _levelColor(ui, level);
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
              _levelName(level),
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
