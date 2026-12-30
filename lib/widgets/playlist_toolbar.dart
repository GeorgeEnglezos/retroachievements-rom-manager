import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import '../services/rom_filter.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_search_field.dart';
import 'ui/ui_segmented.dart';
import 'active_filter_chips.dart';
import 'filter_panel.dart';
import '../strings.dart';

/// The playlist toolbar: search, the List / By system toggle and the active
/// filter chips. On a wide window one row ending in [note] and the filter side
/// bar toggle; on a phone, search and one row whose button opens the
/// [FilterSheet]. No sort / actions / duplicates / grid.
class PlaylistToolbar extends StatefulWidget {
  final RomFilter filter;
  final List<String> availableGenres;
  final List<String> availableTags;
  final bool showProgress;
  final List<({String id, String name})> playlists;
  final FilterCounts counts;

  /// Games left by the filter and in all, for the phone sheet's footer.
  final int shown;
  final int total;
  final bool grouped;

  /// A grey line at the right of the wide row (the Trash playlist's).
  final String? note;
  final ValueChanged<RomFilter> onFilterChanged;
  final VoidCallback onGroupedToggle;

  const PlaylistToolbar({
    super.key,
    required this.filter,
    required this.availableGenres,
    this.availableTags = const [],
    required this.showProgress,
    required this.playlists,
    this.counts = noFilterCounts,
    required this.shown,
    required this.total,
    required this.grouped,
    this.note,
    required this.onFilterChanged,
    required this.onGroupedToggle,
  });

  @override
  State<PlaylistToolbar> createState() => _PlaylistToolbarState();
}

class _PlaylistToolbarState extends State<PlaylistToolbar>
    with FilterSheetHost<PlaylistToolbar> {
  final _textController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _textController.text = widget.filter.text;
  }

  @override
  void didUpdateWidget(PlaylistToolbar oldWidget) {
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

  Widget get _search => UiSearchField(
        controller: _textController,
        hintText: FolderStrings.searchHint,
        onChanged: (v) =>
            widget.onFilterChanged(widget.filter.copyWith(text: v)),
      );

  Widget _layoutToggle({bool expand = false}) => UiSegmented<bool>(
        expand: expand,
        value: widget.grouped,
        segments: const [
          (value: false, label: PlaylistStrings.listLayout, icon: null),
          (value: true, label: PlaylistStrings.bySystemLayout, icon: null),
        ],
        onChanged: (v) {
          if (v != widget.grouped) widget.onGroupedToggle();
        },
      );

  /// The desktop toolbar, one 60px row as drawn. Only Expanded children share
  /// the free width, so nothing leaves a gap before the panel toggle at the
  /// right end.
  Widget _wideRow(UiTokens ui) => Container(
        height: 60,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: ui.hairline)),
        ),
        child: LayoutBuilder(
          builder: (context, c) => Row(
          children: [
            // 300px as drawn, less on a narrow window so the rest still fits.
            SizedBox(width: math.min(300, c.maxWidth * 0.3), child: _search),
            const SizedBox(width: 8),
            _layoutToggle(),
            const SizedBox(width: 8),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final w in activeFilterChips(
                      filter: widget.filter,
                      playlists: widget.playlists,
                      onChanged: widget.onFilterChanged,
                    ))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: SizedBox(height: 36, child: w),
                      ),
                  ],
                ),
              ),
            ),
            if (widget.note != null)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 20),
                  child: Text(widget.note!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
                ),
              ),
            FilterPanelToggle(activeCount: widget.filter.activeCount),
          ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (context.hasSideMenuLayout) return _wideRow(ui);
    final sheetButton = FilterSheetButton(
      label: FolderStrings.filtersButton,
      activeCount: widget.filter.activeCount,
      onPressed: openFilterSheet,
    );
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
                  const SizedBox(width: 8),
                  _layoutToggle(),
                ],
              )
            else ...[
              _search,
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: sheetButton),
                  const SizedBox(width: 8),
                  // As wide as its labels, but large text can't push the
                  // button out.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.62),
                    child: IntrinsicWidth(child: _layoutToggle(expand: true)),
                  ),
                ],
              ),
            ],
            PhoneFilterChips(
              activeFilterChips(
                filter: widget.filter,
                playlists: widget.playlists,
                onChanged: widget.onFilterChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget buildFilterSheet(BuildContext context) => FilterSheet(
    title: FilterStrings.panelTitle,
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
}
