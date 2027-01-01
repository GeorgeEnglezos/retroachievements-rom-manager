import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import '../models/folder_sort.dart';
import '../services/rom_filter.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_chip.dart';
import 'ui/ui_dropdown.dart';
import 'ui/ui_search_field.dart';
import 'ui/ui_segmented.dart';
import 'active_filter_chips.dart';
import 'filter_panel.dart';
import 'ui/ui_focusable.dart';
import '../strings.dart';

/// The wide row's search field: room for "Search name or title" in full.
const _wideSearchWidth = 220.0;

/// The games grid toolbar. On a wide window one row: search, sort, order,
/// Duplicates, Hot, the active filter chips, tile size, List / Grid and the
/// filter side bar toggle (the side bar itself sits beside the list, see
/// [FilterSidePanel]). On a phone, search and one row; sort, order, tile size,
/// Duplicates and the filters open in a [FilterSheet]. Owns
/// the search field; all sort/view/duplicates state lives in the parent and
/// flows in via props + callbacks.
class FolderToolbar extends StatefulWidget {
  final RomFilter filter;
  final FolderSort sort;
  final bool sortAscending;
  final bool gridView;
  // Off when play mode pins the layout, so the toggle isn't offered for a
  // choice it can't change.
  final bool showViewToggle;
  final List<String> availableGenres;
  final List<String> availableTags;
  final bool showProgress;
  final bool anyDuplicates;
  final bool hot;
  final bool showHot;
  final List<({String id, String name})> playlists;
  final FilterCounts counts;

  /// Games left by the filter and in all, for the phone sheet's footer.
  final int shown;
  final int total;
  // Grid tile size (max cross-axis extent, px) and its live/commit callbacks.
  // The slider only shows in grid view when [onGridSizeChanged] is wired.
  final double gridSize;
  final ValueChanged<double>? onGridSizeChanged;
  final ValueChanged<double>? onGridSizeChangeEnd;
  final ValueChanged<RomFilter> onFilterChanged;
  final ValueChanged<FolderSort> onSortChanged;
  final VoidCallback onDirectionToggle;
  final VoidCallback onViewToggle;
  final ValueChanged<bool> onDuplicatesToggle;
  final ValueChanged<bool> onHotToggle;

  // Smaller = more, smaller tiles. Default is well below the old fixed 300.
  static const gridSizeMin = 120.0;
  static const gridSizeMax = 300.0;
  static const gridSizeDefault = 180.0;

  const FolderToolbar({
    super.key,
    required this.filter,
    required this.sort,
    required this.sortAscending,
    required this.gridView,
    this.showViewToggle = true,
    required this.availableGenres,
    this.availableTags = const [],
    required this.showProgress,
    required this.anyDuplicates,
    this.hot = false,
    this.showHot = false,
    this.gridSize = gridSizeDefault,
    this.onGridSizeChanged,
    this.onGridSizeChangeEnd,
    required this.playlists,
    this.counts = noFilterCounts,
    required this.shown,
    required this.total,
    required this.onFilterChanged,
    required this.onSortChanged,
    required this.onDirectionToggle,
    required this.onViewToggle,
    required this.onDuplicatesToggle,
    required this.onHotToggle,
  });

  @override
  State<FolderToolbar> createState() => _FolderToolbarState();
}

class _FolderToolbarState extends State<FolderToolbar>
    with FilterSheetHost<FolderToolbar> {
  final _textController = TextEditingController();

  bool get _dupActive => widget.filter.onlyDuplicates;

  @override
  void initState() {
    super.initState();
    _textController.text = widget.filter.text;
  }

  @override
  void didUpdateWidget(FolderToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filter.text != widget.filter.text &&
        _textController.text != widget.filter.text) {
      _textController.text = widget.filter.text;
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  List<FolderSort> get _sortOptions => [
    FolderSort.alphabetical,
    FolderSort.achievementCount,
    FolderSort.progress,
    FolderSort.lastPlayed,
    FolderSort.leastPlayed,
  ];

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (context.hasSideMenuLayout) return _wideRow(ui);
    return _phoneBar(ui);
  }

  bool get _sortLocked => _dupActive || widget.hot;

  FolderSort get _sort => _sortOptions.contains(widget.sort)
      ? widget.sort
      : FolderSort.alphabetical;

  Widget get _search => UiSearchField(
    controller: _textController,
    hintText: FolderStrings.searchHint,
    onChanged: (v) => widget.onFilterChanged(widget.filter.copyWith(text: v)),
  );

  /// The phone toolbar: the search field over one row with the sheet button,
  /// Hot and the list/covers switch. All on one line where the width allows
  /// (a phone on its side, a small window).
  Widget _phoneBar(UiTokens ui) {
    final sheetButton = FilterSheetButton(
      label: FolderStrings.sortAndFilter,
      activeCount: widget.filter.activeCount + (_dupActive ? 1 : 0),
      onPressed: openFilterSheet,
    );
    final rest = [
      if (widget.showHot) ...[
        const SizedBox(width: 8),
        Semantics(
          selected: widget.hot,
          child: UiButton(
            variant: widget.hot
                ? UiButtonVariant.primary
                : UiButtonVariant.secondary,
            leading: Icon(
              Icons.local_fire_department,
              size: 18,
              color: widget.hot ? ui.onPrimary : ui.text,
            ),
            label: FolderStrings.hotToggle,
            tooltip: FolderStrings.hotHelp,
            onPressed: () => widget.onHotToggle(!widget.hot),
          ),
        ),
      ],
      if (widget.showViewToggle) ...[
        const SizedBox(width: 8),
        UiSegmented<bool>(
          value: widget.gridView,
          segments: const [
            (value: false, label: '', icon: Icons.view_list),
            (value: true, label: '', icon: Icons.grid_view),
          ],
          onChanged: (v) {
            if (v != widget.gridView) widget.onViewToggle();
          },
        ),
      ],
    ];
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: ui.hairline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (box.maxWidth >= kPhoneOneRowToolbar)
              Row(
                children: [
                  Expanded(child: _search),
                  const SizedBox(width: 8),
                  sheetButton,
                  ...rest,
                ],
              )
            else ...[
              _search,
              const SizedBox(height: 8),
              Row(children: [Expanded(child: sheetButton), ...rest]),
            ],
            PhoneFilterChips([
              if (_dupActive)
                UiChip(
                  label: FolderStrings.duplicatesToggle,
                  selected: true,
                  onRemove: () => widget.onDuplicatesToggle(false),
                ),
              ...activeFilterChips(
                filter: widget.filter,
                playlists: widget.playlists,
                onChanged: widget.onFilterChanged,
              ),
            ]),
          ],
        ),
      ),
    );
  }

  @override
  Widget buildFilterSheet(BuildContext context) => FilterSheet(
    title: FolderStrings.sortAndFilter,
    sortView: _sortView(context),
    filter: widget.filter,
    availableGenres: widget.availableGenres,
    availableTags: widget.availableTags,
    showProgress: widget.showProgress,
    playlists: widget.playlists,
    counts: widget.counts,
    shown: widget.shown,
    total: widget.total,
    onChanged: widget.onFilterChanged,
  );

  /// The sheet's sort, order, tile size (covers only) and Duplicates.
  Widget _sortView(BuildContext context) {
    final byName = _sort == FolderSort.alphabetical;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              Expanded(
                child: UiDropdown<FolderSort>(
                  expand: true,
                  value: _sort,
                  enabled: !_sortLocked,
                  items: [
                    for (final s in _sortOptions)
                      (value: s, label: folderSortLabel(s)),
                  ],
                  onChanged: widget.onSortChanged,
                ),
              ),
              const SizedBox(width: 8),
              // As wide as its labels, but never more than large text leaves
              // the sort field.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * 0.62),
                child: IntrinsicWidth(
                  child: UiSegmented<bool>(
                    expand: true,
                    value: widget.sortAscending,
                    enabled: !_sortLocked,
                    segments: [
                      (
                        value: true,
                        label: byName
                            ? FolderStrings.aToZ
                            : FolderStrings.lowFirst,
                        icon: null,
                      ),
                      (
                        value: false,
                        label: byName
                            ? FolderStrings.zToA
                            : FolderStrings.highFirst,
                        icon: null,
                      ),
                    ],
                    onChanged: (v) {
                      if (v != widget.sortAscending) widget.onDirectionToggle();
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        if (widget.gridView && widget.onGridSizeChanged != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SizedBox(
              height: 44,
              child: Row(
                children: [
                  Expanded(
                    child: Text(FolderStrings.tileSize, style: context.ui.body),
                  ),
                  SizedBox(
                    width: 170,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        // The track runs to the sheet's margin, as drawn.
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 10,
                        ),
                      ),
                      child: _slider(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (widget.anyDuplicates)
          FilterCheckRow(
            label: FolderStrings.duplicatesToggle,
            checked: _dupActive,
            onTap: () => widget.onDuplicatesToggle(!_dupActive),
          ),
      ],
    );
  }

  /// The desktop toolbar, one 60px row as drawn. Sort, order, the toggles and
  /// the chips in the middle take all the free width (so the panel toggle
  /// sits flush right) and scroll sideways when a narrow window can't fit
  /// them. The search field shows its whole hint, giving up width only on a
  /// narrow window.
  Widget _wideRow(UiTokens ui) {
    final locked = _sortLocked;
    final middle = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final w in [
            UiDropdown<FolderSort>(
              value: _sort,
              enabled: !locked,
              items: [
                for (final s in _sortOptions)
                  (value: s, label: folderSortLabel(s)),
              ],
              onChanged: widget.onSortChanged,
            ),
            UiSegmented<bool>(
              value: widget.sortAscending,
              enabled: !locked,
              segments: const [
                (value: false, label: FolderStrings.highFirst, icon: null),
                (value: true, label: FolderStrings.lowFirst, icon: null),
              ],
              onChanged: (v) {
                if (v != widget.sortAscending) widget.onDirectionToggle();
              },
            ),
            if (widget.anyDuplicates)
              UiChip(
                label: FolderStrings.duplicatesToggle,
                tooltip: FolderStrings.duplicatesHelp,
                selected: _dupActive,
                onTap: () => widget.onDuplicatesToggle(!_dupActive),
              ),
            if (widget.showHot)
              UiChip(
                label: FolderStrings.hotToggle,
                tooltip: FolderStrings.hotHelp,
                selected: widget.hot,
                onTap: () => widget.onHotToggle(!widget.hot),
              ),
            ...activeFilterChips(
              filter: widget.filter,
              playlists: widget.playlists,
              onChanged: widget.onFilterChanged,
            ),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              // Chips stand as tall as the other 36px controls.
              child: SizedBox(height: 36, child: w),
            ),
        ],
      ),
    );
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: ui.hairline)),
      ),
      child: Row(
        children: [
          // Only Expanded children share the free width: a loose Flexible
          // search used to keep its unused share as a gap at the row's end.
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) => Row(
                children: [
                  SizedBox(
                    // At most half of what the right-hand controls leave, so
                    // a narrow window still has room for sort and order.
                    width: math.min(_wideSearchWidth, c.maxWidth / 2),
                    child: _search,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: middle),
                ],
              ),
            ),
          ),
          if (widget.gridView && widget.onGridSizeChanged != null)
            Tooltip(message: FolderStrings.tileSize, child: _gridSizeSlider()),
          if (widget.showViewToggle) ...[
            const SizedBox(width: 8),
            UiSegmented<bool>(
              value: widget.gridView,
              segments: const [
                (value: false, label: FolderStrings.listLayout, icon: null),
                (value: true, label: FolderStrings.gridLayout, icon: null),
              ],
              onChanged: (v) {
                if (v != widget.gridView) widget.onViewToggle();
              },
            ),
          ],
          const SizedBox(width: 8),
          FilterPanelToggle(activeCount: widget.filter.activeCount),
        ],
      ),
    );
  }

  // Top-right control to scale the grid tiles. Larger value = larger cells.
  Widget _gridSizeSlider() {
    final ui = context.ui;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.crop_square, size: 16, color: ui.muted),
          SizedBox(
            width: 120,
            child: _slider(),
          ),
        ],
      ),
    );
  }

  Widget _slider() => UiFocusZoom(
    child: Slider(
      value: widget.gridSize.clamp(
        FolderToolbar.gridSizeMin,
        FolderToolbar.gridSizeMax,
      ),
      min: FolderToolbar.gridSizeMin,
      max: FolderToolbar.gridSizeMax,
      onChanged: widget.onGridSizeChanged,
      onChangeEnd: widget.onGridSizeChangeEnd,
    ),
  );
}
