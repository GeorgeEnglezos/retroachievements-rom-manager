import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/filter_panel_pref.dart';
import '../services/rom_filter.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_checkbox.dart';
import 'ui/ui_chip.dart';
import 'ui/ui_button.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_segmented.dart';
import 'ui/ui_sheet.dart';
import 'filter_helpers.dart';
import '../strings.dart';

/// The filter sections: Status (checkboxes), Progress, Genre and Tags (chips)
/// and Playlists (a Show all / Only / Exclude pick each), every option with
/// its [counts] beside it. Stateless, driven by [filter] + [onChanged]. The
/// desktop side bar ([FilterSidePanel]) and the phone's [FilterSheet] both use
/// it; off the desktop layout every option is thumb sized.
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
    final phone = !context.hasSideMenuLayout;
    final gap = phone ? 8.0 : 6.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(
          key: key(0),
          title: FilterStrings.statusSection,
          icon: _statusIcon,
          first: true,
          child: Column(
            children: [
              for (final c in StatusChoice.values)
                FilterCheckRow(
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
            icon: Icons.emoji_events,
            child: LayoutBuilder(
              builder: (context, c) {
                final w = (c.maxWidth - gap) / 2;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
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
            icon: _genreIcon,
            child: _chips(gap, [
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
            icon: _tagsIcon,
            child: _chips(gap, [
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
            icon: Icons.view_list,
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

  Widget _chips(double gap, List<Widget> chips) =>
      Wrap(spacing: gap, runSpacing: gap, children: chips);
}

const _statusIcon = Icons.check_circle_outline;
const _genreIcon = Icons.category_outlined;
const _tagsIcon = Icons.sell_outlined;

/// A titled section, a light rule above all but the first. The phone sheet
/// adds the section's [icon].
class _Section extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final bool first;

  const _Section({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.first = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (!context.hasSideMenuLayout) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetHeading(icon, title, rule: !first),
          child,
          if (!first) const SizedBox(height: 14),
        ],
      );
    }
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

/// A checkbox row: box, label, the [count] at the right. 24px in the side
/// bar, 44 in the phone sheet.
class FilterCheckRow extends StatelessWidget {
  final String label;
  final int? count;
  final bool checked;
  final VoidCallback onTap;

  const FilterCheckRow({
    super.key,
    required this.label,
    this.count,
    required this.checked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final phone = !context.hasSideMenuLayout;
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
            height: phone ? 44 : 24,
            child: Row(
              children: [
                SizedBox.square(
                  dimension: phone ? 18 : 16,
                  child: FittedBox(child: UiCheckbox(checked: checked)),
                ),
                SizedBox(width: phone ? 12 : 9),
                Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body),
                ),
                if (count != null)
                  Text(
                    '$count',
                    style: _countStyle(ui).copyWith(fontSize: phone ? 14 : 13),
                  ),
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
    final phone = !context.hasSideMenuLayout;
    final text = Text(label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ui.body.copyWith(fontSize: phone ? 14 : 13, color: fg));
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
            height: phone ? 40 : height,
            padding: EdgeInsets.symmetric(horizontal: phone ? 12 : 8),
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
                SizedBox(width: phone ? 8 : 6),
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
/// pick (a drop-down in the side bar, a full-width switch in the phone sheet).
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
    if (!context.hasSideMenuLayout) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Column(
          children: [
            SizedBox(
              height: 32,
              child: Row(
                children: [
                  Expanded(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.body),
                  ),
                  Text('$count',
                      style: _countStyle(ui).copyWith(fontSize: 14)),
                ],
              ),
            ),
            UiSegmented<String>(
              expand: true,
              value: mode,
              segments: [
                for (final m in _modes) (value: m.$1, label: m.$2, icon: null),
              ],
              onChanged: onChanged,
            ),
          ],
        ),
      );
    }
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

/// A phone sheet section's title: a rule across, the icon and the name.
class _SheetHeading extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool rule;

  const _SheetHeading(this.icon, this.title, {required this.rule});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      decoration: rule
          ? BoxDecoration(border: Border(top: BorderSide(color: ui.hairline)))
          : null,
      child: Row(
        children: [
          Icon(icon, size: 18, color: ui.text),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: ui.body.copyWith(
                fontSize: 15,
                height: 20 / 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The phone's filter sheet: [sortView] (the System page's sort, order and
/// tile size) over the filter sections, "N of M games shown" and Done.
class FilterSheet extends StatelessWidget {
  final String title;
  final Widget? sortView;
  final RomFilter filter;
  final List<String> availableGenres;
  final List<String> availableTags;
  final bool showProgress;
  final List<({String id, String name})> playlists;
  final FilterCounts counts;
  final int shown;
  final int total;
  final ValueChanged<RomFilter> onChanged;

  const FilterSheet({
    super.key,
    required this.title,
    this.sortView,
    required this.filter,
    required this.availableGenres,
    required this.availableTags,
    required this.showProgress,
    required this.playlists,
    required this.counts,
    required this.shown,
    required this.total,
    required this.onChanged,
  });

  /// How much of the page stays in sight above the sheet.
  static const _peek = 52.0;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final active = filter.activeCount > 0 || filter.onlyDuplicates;
    return LayoutBuilder(
      builder: (context, box) => ConstrainedBox(
        constraints: BoxConstraints(
          // A phone on its side has no height to give away.
          maxHeight: box.maxHeight - (context.isLandscapePhone ? 8 : _peek),
        ),
        child: UiSheet(
          title: title,
          action: UiFocusZoom(
            child: InkWell(
              onTap: active
                  ? () => onChanged(RomFilter(text: filter.text))
                  : null,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  FilterStrings.clearAll,
                  style: ui.body.copyWith(
                    fontSize: 13,
                    color: active ? ui.text : ui.muted,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
          ),
          footer: Row(
            children: [
              Expanded(
                child: Text(
                  FilterStrings.gamesShown(shown, total),
                  style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                ),
              ),
              const SizedBox(width: 8),
              UiButton(
                label: PlaylistStrings.done,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sortView != null) ...[
                  const _SheetHeading(
                    Icons.swap_vert,
                    FolderStrings.sortAndView,
                    rule: false,
                  ),
                  sortView!,
                  const SizedBox(height: 14),
                  ColoredBox(
                    color: ui.hairline,
                    child: const SizedBox(height: 1),
                  ),
                ],
                FilterPanel(
                  filter: filter,
                  availableGenres: availableGenres,
                  availableTags: availableTags,
                  showProgress: showProgress,
                  playlists: playlists,
                  counts: counts,
                  onChanged: onChanged,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// For a toolbar that opens a [FilterSheet]. The sheet is its own route, so
/// the page's setState never reaches it: this redraws it from the toolbar's
/// latest props after every change.
mixin FilterSheetHost<T extends StatefulWidget> on State<T> {
  final _changed = ValueNotifier(0);

  Widget buildFilterSheet(BuildContext context);

  void openFilterSheet() => showUiSheet<void>(
    context,
    (_) => ValueListenableBuilder(
      valueListenable: _changed,
      builder: (context, _, _) =>
          mounted ? buildFilterSheet(context) : const SizedBox.shrink(),
    ),
  );

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Mid-build here, and the sheet is not below this widget: wait a frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _changed.value++;
    });
  }

  @override
  void dispose() {
    _changed.dispose();
    super.dispose();
  }
}

/// The width from which a phone toolbar fits on one line.
const kPhoneOneRowToolbar = 560.0;

/// The phone toolbars' button that opens the sheet; the active filter count
/// takes the icon's place.
class FilterSheetButton extends StatelessWidget {
  final String label;
  final int activeCount;
  final VoidCallback onPressed;

  const FilterSheetButton({
    super.key,
    required this.label,
    required this.activeCount,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => UiButton(
    variant: UiButtonVariant.secondary,
    leading: activeCount > 0
        ? CountBadge(activeCount)
        : Icon(Icons.tune, size: 18, color: context.ui.text),
    label: label,
    onPressed: onPressed,
  );
}

/// The active filters as one sliding line of removable chips under a phone
/// toolbar, so a long pick never pushes the games down. Nothing when none are
/// set. Tapping anywhere on a chip removes it.
class PhoneFilterChips extends StatelessWidget {
  final List<UiChip> chips;
  const PhoneFilterChips(this.chips, {super.key});

  @override
  Widget build(BuildContext context) {
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final c in chips)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: c.onRemove,
                  child: SizedBox(height: 36, child: c),
                ),
              ),
          ],
        ),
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
    (FilterStrings.statusSection, _statusIcon),
    (FilterStrings.progressSection, Icons.bar_chart),
    (FilterStrings.genreSection, _genreIcon),
    (FilterStrings.tagsSection, _tagsIcon),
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
