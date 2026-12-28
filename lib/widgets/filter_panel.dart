import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/filter_panel_pref.dart';
import '../services/rom_filter.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_checkbox.dart';
import 'ui/ui_focusable.dart';
import 'filter_helpers.dart';
import '../strings.dart';

/// The filter sections: Status (checkboxes), Progress, Genre and Tags (chips)
/// and Playlists (a Show all / Only / Exclude pick each), every option with
/// its [counts] beside it. Stateless, driven by [filter] + [onChanged]. The
/// desktop side bar ([FilterSidePanel]) and the narrow toolbars' inline panel
/// both use it.
class FilterPanel extends StatelessWidget {
  final RomFilter filter;
  final List<String> availableGenres;
  final List<String> availableTags;
  final bool showProgress;
  final List<({String id, String name})> playlists;
  final FilterCounts counts;
  final ValueChanged<RomFilter> onChanged;

  /// One key per section (Status, Progress, Genre, Tags, Playlists), so the
  /// side bar can scroll a section into view. Null where nothing jumps.
  final List<GlobalKey>? sectionKeys;

  const FilterPanel({
    super.key,
    required this.filter,
    required this.availableGenres,
    this.availableTags = const [],
    required this.showProgress,
    required this.playlists,
    this.counts = noFilterCounts,
    required this.onChanged,
    this.sectionKeys,
  });

  String _playlistMode(String id) {
    if (filter.includePlaylistIds.contains(id)) return 'only';
    if (filter.excludePlaylistIds.contains(id)) return 'exclude';
    return 'all';
  }

  @override
  Widget build(BuildContext context) {
    final f = filter;
    Key? key(int i) => sectionKeys?[i];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(
          key: key(0),
          title: FilterStrings.statusSection,
          first: true,
          child: Column(
            children: [
              for (final c in StatusChoice.values)
                _CheckRow(
                  label: statusChoiceLabel(c),
                  count: counts.statuses[c] ?? 0,
                  checked: f.statuses.contains(c),
                  onTap: () =>
                      onChanged(f.copyWith(statuses: toggleSet(f.statuses, c))),
                ),
            ],
          ),
        ),
        if (showProgress)
          _Section(
            key: key(1),
            title: FilterStrings.progressSection,
            child: LayoutBuilder(
              builder: (context, c) {
                final w = (c.maxWidth - 6) / 2;
                return Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final ps in ProgressState.values)
                      SizedBox(
                        width: w,
                        child: _CountChip(
                          label: progressLabel(ps),
                          count: counts.progress[ps] ?? 0,
                          selected: f.progressStates.contains(ps),
                          height: 30,
                          spread: true,
                          onTap: () => onChanged(f.copyWith(
                              progressStates: toggleSet(f.progressStates, ps))),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        if (availableGenres.isNotEmpty)
          _Section(
            key: key(2),
            title: FilterStrings.genreSection,
            child: _chips([
              for (final g in availableGenres)
                _CountChip(
                  label: g,
                  count: counts.genres[g] ?? 0,
                  selected: f.genres.contains(g),
                  onTap: () =>
                      onChanged(f.copyWith(genres: toggleSet(f.genres, g))),
                ),
            ]),
          ),
        if (availableTags.isNotEmpty)
          _Section(
            key: key(3),
            title: FilterStrings.tagsSection,
            child: _chips([
              for (final t in availableTags)
                _CountChip(
                  label: t,
                  count: counts.tags[t] ?? 0,
                  selected: f.tags.contains(t),
                  onTap: () => onChanged(f.copyWith(tags: toggleSet(f.tags, t))),
                ),
            ]),
          ),
        if (playlists.isNotEmpty)
          _Section(
            key: key(4),
            title: FilterStrings.playlistsSection,
            child: Column(
              children: [
                for (final pl in playlists)
                  _PlaylistRow(
                    name: pl.name,
                    count: counts.playlists[pl.id] ?? 0,
                    mode: _playlistMode(pl.id),
                    onChanged: (mode) {
                      final inc = {...f.includePlaylistIds}..remove(pl.id);
                      final exc = {...f.excludePlaylistIds}..remove(pl.id);
                      if (mode == 'only') inc.add(pl.id);
                      if (mode == 'exclude') exc.add(pl.id);
                      onChanged(f.copyWith(
                          includePlaylistIds: inc, excludePlaylistIds: exc));
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _chips(List<Widget> chips) =>
      Wrap(spacing: 6, runSpacing: 6, children: chips);
}

/// A titled section, a light rule above all but the first.
class _Section extends StatelessWidget {
  final String title;
  final Widget child;
  final bool first;

  const _Section({
    super.key,
    required this.title,
    required this.child,
    this.first = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      margin: EdgeInsets.only(top: first ? 12 : 6),
      padding: EdgeInsets.only(top: first ? 0 : 6),
      decoration: first
          ? null
          : BoxDecoration(border: Border(top: BorderSide(color: ui.hairline))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(title,
                style: ui.labelCaps.copyWith(height: 20 / 13)),
          ),
          child,
        ],
      ),
    );
  }
}

TextStyle _countStyle(UiTokens ui, {Color? color}) =>
    ui.body.copyWith(fontSize: 13, color: color ?? ui.muted);

/// A 24px checkbox row: box, label, the count at the right.
class _CheckRow extends StatelessWidget {
  final String label;
  final int count;
  final bool checked;
  final VoidCallback onTap;

  const _CheckRow({
    required this.label,
    required this.count,
    required this.checked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Semantics(
      checked: checked,
      child: UiFocusable(
        onPressed: onTap,
        borderRadius: ui.roundSm,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            height: 24,
            child: Row(
              children: [
                UiCheckbox(checked: checked),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body),
                ),
                Text('$count', style: _countStyle(ui)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A filter chip with its count: the label, then the count in grey (on the
/// primary fill once picked). [spread] pushes the count to the right edge.
class _CountChip extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final double height;
  final bool spread;

  const _CountChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.height = 26,
    this.spread = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final fg = selected ? ui.onPrimary : ui.text;
    final text = Text(label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ui.body.copyWith(fontSize: 13, color: fg));
    return Semantics(
      selected: selected,
      button: true,
      child: UiFocusable(
        onPressed: onTap,
        borderRadius: ui.roundMd,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: selected ? ui.primary : ui.surface,
              borderRadius: ui.roundMd,
              border: Border.all(
                  color: selected ? ui.primary : ui.border,
                  width: ui.borderWidth),
            ),
            child: Row(
              mainAxisSize: spread ? MainAxisSize.max : MainAxisSize.min,
              children: [
                if (spread) Expanded(child: text) else Flexible(child: text),
                const SizedBox(width: 6),
                Text('$count',
                    style: _countStyle(ui,
                        color: selected ? ui.onPrimary : null)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A playlist: its name and member count, then the Show all / Only / Exclude
/// pick.
class _PlaylistRow extends StatelessWidget {
  final String name;
  final int count;
  final String mode;
  final ValueChanged<String> onChanged;

  const _PlaylistRow({
    required this.name,
    required this.count,
    required this.mode,
    required this.onChanged,
  });

  static const _modes = [
    ('all', FilterStrings.showAll),
    ('only', FilterStrings.only),
    ('exclude', FilterStrings.exclude),
  ];

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final label = _modes.firstWhere((m) => m.$1 == mode).$2;
    return SizedBox(
      height: 26,
      child: Row(
        children: [
          Expanded(
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.body.copyWith(fontSize: 13)),
          ),
          Text('$count', style: _countStyle(ui)),
          const SizedBox(width: 12),
          SizedBox(
            width: 96,
            child: UiFocusZoom(
              child: PopupMenuButton<String>(
                tooltip: name,
                position: PopupMenuPosition.under,
                onSelected: onChanged,
                itemBuilder: (_) => [
                  for (final m in _modes)
                    PopupMenuItem(
                      value: m.$1,
                      child: Text(m.$2, style: ui.body),
                    ),
                ],
                child: Container(
                  height: 26,
                  padding: const EdgeInsets.only(left: 6, right: 2),
                  decoration: BoxDecoration(
                    color: mode == 'all' ? ui.surface : ui.surfaceAlt,
                    borderRadius: ui.roundMd,
                    border: Border.all(color: ui.border, width: ui.borderWidth),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(label,
                            maxLines: 1,
                            style: ui.body.copyWith(fontSize: 13)),
                      ),
                      Icon(Icons.keyboard_arrow_down, size: 16, color: ui.text),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The desktop filter side bar: a 272px panel ("Filters", Clear all, the
/// sections) and, at the far right, a 48px rail with one icon per section.
/// Alt+1 to Alt+5 (or a rail icon) scroll a section into view.
class FilterSidePanel extends StatefulWidget {
  final RomFilter filter;
  final List<String> availableGenres;
  final List<String> availableTags;
  final bool showProgress;
  final List<({String id, String name})> playlists;
  final FilterCounts counts;
  final ValueChanged<RomFilter> onChanged;

  const FilterSidePanel({
    super.key,
    required this.filter,
    required this.availableGenres,
    required this.availableTags,
    required this.showProgress,
    required this.playlists,
    required this.counts,
    required this.onChanged,
  });

  static const panelWidth = 272.0;
  static const railWidth = 48.0;

  @override
  State<FilterSidePanel> createState() => _FilterSidePanelState();
}

class _FilterSidePanelState extends State<FilterSidePanel> {
  final _keys = List.generate(5, (_) => GlobalKey());

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
  ];

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  // Alt+1..5, exactly Alt. A keyboard handler like the shell's Ctrl+B, so it
  // works with nothing focused; only while this route is on top.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final i = _digits.indexOf(e.logicalKey);
    final k = HardwareKeyboard.instance;
    if (i < 0 ||
        !k.isAltPressed ||
        k.isControlPressed ||
        k.isShiftPressed ||
        k.isMetaPressed ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent == false) {
      return false;
    }
    _jump(i);
    return true;
  }

  void _jump(int i) {
    final ctx = _keys[i].currentContext;
    if (ctx == null) return; // section absent (no genres, say)
    Scrollable.ensureVisible(ctx,
        duration: UiMotion.medium, curve: UiMotion.curve);
  }

  int _sectionCount(int i) {
    final f = widget.filter;
    return switch (i) {
      0 => f.statuses.length,
      1 => f.progressStates.length,
      2 => f.genres.length,
      3 => f.tags.length,
      _ => f.includePlaylistIds.length + f.excludePlaylistIds.length,
    };
  }

  static const _sections = [
    (FilterStrings.statusSection, Icons.check_circle_outline),
    (FilterStrings.progressSection, Icons.bar_chart),
    (FilterStrings.genreSection, Icons.category_outlined),
    (FilterStrings.tagsSection, Icons.sell_outlined),
    (FilterStrings.playlistsSection, Icons.playlist_add),
  ];

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final f = widget.filter;
    // Stretched: a Row centres its children by default, which left the panel
    // only as tall as its content, floating mid-height beside the full-height
    // rail.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: FilterSidePanel.panelWidth,
          decoration: BoxDecoration(
            color: ui.surface,
            border: Border(left: BorderSide(color: ui.hairline)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(FilterStrings.panelTitle,
                          style: ui.body.copyWith(
                              fontSize: 16,
                              height: 22 / 16,
                              fontWeight: FontWeight.w600)),
                    ),
                    UiFocusZoom(
                      child: InkWell(
                        onTap: f.activeCount == 0
                            ? null
                            : () => widget.onChanged(RomFilter(
                                text: f.text,
                                onlyDuplicates: f.onlyDuplicates)),
                        child: Text(FilterStrings.clearAll,
                            style: ui.labelCaps.copyWith(
                                color:
                                    f.activeCount == 0 ? ui.muted : ui.text,
                                decoration: TextDecoration.underline)),
                      ),
                    ),
                  ],
                ),
                Text(FilterStrings.allMustMatch,
                    style: ui.body.copyWith(
                        fontSize: 12, height: 16 / 12, color: ui.muted)),
                FilterPanel(
                  filter: f,
                  availableGenres: widget.availableGenres,
                  availableTags: widget.availableTags,
                  showProgress: widget.showProgress,
                  playlists: widget.playlists,
                  counts: widget.counts,
                  onChanged: widget.onChanged,
                  sectionKeys: _keys,
                ),
              ],
            ),
          ),
        ),
        Container(
          width: FilterSidePanel.railWidth,
          padding: const EdgeInsets.only(top: 10),
          decoration: BoxDecoration(
            color: ui.background,
            border: Border(left: BorderSide(color: ui.hairline)),
          ),
          child: Column(
            children: [
              for (var i = 0; i < _sections.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _RailButton(
                    icon: _sections[i].$2,
                    tooltip: FilterStrings.sectionJump(_sections[i].$1, i + 1),
                    badge: _sectionCount(i),
                    onTap: () => _jump(i),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RailButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final int badge;
  final VoidCallback onTap;

  const _RailButton({
    required this.icon,
    required this.tooltip,
    required this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: tooltip,
      child: UiFocusable(
        onPressed: onTap,
        borderRadius: ui.roundMd,
        flourish: FocusFlourish.none,
        child: InkWell(
          onTap: onTap,
          borderRadius: ui.roundMd,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Stack(
              children: [
                Center(child: Icon(icon, size: 18, color: ui.text)),
                if (badge > 0)
                  Positioned(right: 2, bottom: 3, child: CountBadge(badge)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The small round count on the rail icons and the panel toggle.
class CountBadge extends StatelessWidget {
  final int count;
  const CountBadge(this.count, {super.key});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      constraints: const BoxConstraints(minWidth: 15),
      height: 15,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
          color: ui.primary, borderRadius: BorderRadius.circular(8)),
      child: Text('$count',
          style: ui.body.copyWith(
              fontSize: 10,
              height: 1,
              fontWeight: FontWeight.w700,
              color: ui.onPrimary)),
    );
  }
}

/// The toolbar's filter side bar toggle: a panel icon and the Ctrl+Alt+B key.
/// It owns the shortcut too, so the key works wherever the toggle shows. Filled
/// while the panel shows; outlined, with [activeCount] in a badge, while it is
/// hidden.
class FilterPanelToggle extends StatefulWidget {
  final int activeCount;
  const FilterPanelToggle({super.key, required this.activeCount});

  @override
  State<FilterPanelToggle> createState() => _FilterPanelToggleState();
}

class _FilterPanelToggleState extends State<FilterPanelToggle> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  // Ctrl+Alt+B, exactly: plain Ctrl+B is the shell's side menu toggle, which
  // in turn ignores Ctrl+Alt+B.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.keyB) {
      return false;
    }
    final k = HardwareKeyboard.instance;
    if (!k.isControlPressed ||
        !k.isAltPressed ||
        k.isShiftPressed ||
        k.isMetaPressed ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent == false) {
      return false;
    }
    toggleFilterPanel();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return ValueListenableBuilder<bool>(
      valueListenable: filterPanelHiddenListenable,
      builder: (context, hidden, _) => Tooltip(
        message: hidden ? FilterStrings.showPanel : FilterStrings.hidePanel,
        child: UiFocusable(
          onPressed: toggleFilterPanel,
          borderRadius: ui.roundMd,
          flourish: FocusFlourish.none,
          child: GestureDetector(
            onTap: toggleFilterPanel,
            child: Container(
              height: 36,
              padding: const EdgeInsets.fromLTRB(10, 0, 8, 0),
              decoration: BoxDecoration(
                color: hidden ? ui.surface : ui.surfaceAlt,
                borderRadius: ui.roundMd,
                border: hidden
                    ? Border.all(color: ui.border, width: ui.borderWidth)
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.flip(
                    flipX: true,
                    child: Icon(Icons.view_sidebar_outlined,
                        size: 18, color: ui.text),
                  ),
                  const SizedBox(width: 8),
                  _Kbd(FilterStrings.panelShortcut),
                  if (hidden && widget.activeCount > 0) ...[
                    const SizedBox(width: 6),
                    CountBadge(widget.activeCount),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A keyboard key cap, like the side menu's Ctrl+B.
class _Kbd extends StatelessWidget {
  final String label;
  const _Kbd(this.label);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: ui.surface,
        borderRadius: BorderRadius.circular(4),
        border: Border(
          top: BorderSide(color: ui.border),
          left: BorderSide(color: ui.border),
          right: BorderSide(color: ui.border),
          bottom: BorderSide(color: ui.border, width: 2),
        ),
      ),
      child: Text(label,
          style: ui.body.copyWith(
              fontSize: 12,
              height: 18 / 12,
              fontWeight: FontWeight.w600,
              color: ui.muted)),
    );
  }
}
