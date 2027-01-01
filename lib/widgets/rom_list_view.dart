import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../models/rom_group.dart';
import '../models/rom_row.dart';
import '../models/rom_version.dart';
import '../services/app_mode.dart';
import '../services/console_image.dart';
import '../services/member_key.dart';
import '../services/playlist_store.dart';
import '../services/play_view.dart';
import '../services/scan_settings.dart';
import '../services/selection_logic.dart';
import '../theme/ui_tokens.dart';
import 'bulk_action_bar.dart';
import 'confirm_recycle_dialog.dart';
import 'folder_card.dart' show ConsoleLogoPlate;
import 'playlist_picker.dart';
import 'rom_actions.dart';
import 'rom_grid_item.dart';
import 'rom_row_tile.dart';
import 'row_display.dart';
import '../strings.dart';

/// The text block under each cover in the games grid: 8 gap, the
/// one-line name (17), 3 gap and the bar line (16), plus the file line a [touch] tile
/// keeps under it while cleaning. A grid cell is the square cover plus this.
///
/// ponytail: fixed line heights plus a 4px margin; ignores text scaling. The
/// cell-fit test in rom_grid_item_test catches an overflow if a line changes.
double gridTextBlock(bool touch) => 48 + (touch && !gamingMode ? 17 : 0);

/// The same block under a phone's cover: 7 gap, the name, 4 gap and
/// the bar line, all growing with the text size.
double phoneGridTextBlock(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  return 11 + scaler.scale(13) * 17 / 13 + scaler.scale(12) * 16 / 12;
}

/// A phone's tile target for the shared tile size setting: its default gives
/// three covers across 360px, its ends two and four.
double phoneTileTarget(double gridSize) => gridSize * 0.75;

/// How many columns fit across [width] when each tile is at most [target] px
/// wide with [spacing] between them. Matches Flutter's
/// [SliverGridDelegateWithMaxCrossAxisExtent] (ceil), so the folder grid's size
/// slider keeps its old feel; this only makes the cells square. Pulled out so a
/// caller can size cells to the real column width and so it stays unit-testable.
int gridColumns(double width, double target, double spacing) {
  if (width <= 0 || target <= 0) return 1;
  return ((width + spacing) / (target + spacing)).ceil().clamp(1, 24);
}

/// Shared list/grid widget that owns selection state, the bulk-action bar,
/// and delete-with-progress. Screens delegate rendering here and supply
/// callbacks for actions they support.
class RomListView extends StatefulWidget {
  final List<RomRow> rows;
  final List<RomGroup>? groups;
  // Optional per-row thumbnail, index-aligned to [rows], drawn in the tile's
  // own art slot in place of whatever the row would resolve. Null entries fall
  // back to the row's art. Flat lists only (storage's console/game icons).
  final List<Widget?>? leadings;
  final RowDisplay display;
  final PlaylistStore store;
  final String? Function(RomRow)? keyOf;
  final bool enableSelection;
  final bool gridView;
  final SliverGridDelegate? gridDelegate;
  final Future<bool> Function(RomRow)? onDeleteRow;
  final void Function(List<RomRow>)? onRowsRemoved;
  final void Function(List<RomRow>)? onSelectionChanged;
  // Bulk favorites/playlist run entirely in here (the store is at hand);
  // screens just opt in. Bulk exclude writes the excluded-files setting here,
  // then hands the rows to [onRowsExcluded] so the screen drops them.
  final bool bulkFavorites;
  final bool bulkPlaylist;
  final void Function(List<RomRow>)? onRowsExcluded;
  final void Function(RomRow)? onRowExcluded;
  final void Function(RomRow)? onRowFetch;
  final void Function(RomRow)? onRowDismissDuplicate;
  final VoidCallback? onPlaylistChanged;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final Widget? emptyState;
  final EdgeInsetsGeometry? padding;
  // The screen's round button sits over this list's bottom-right corner: the
  // floating selection bar stops short of it and the last row scrolls above it.
  final bool clearFab;
  @visibleForTesting
  final Set<String>? initialSelected;

  const RomListView({
    super.key,
    this.rows = const [],
    this.groups,
    this.leadings,
    required this.display,
    required this.store,
    this.keyOf,
    this.enableSelection = false,
    this.gridView = false,
    this.gridDelegate,
    this.onDeleteRow,
    this.onRowsRemoved,
    this.onSelectionChanged,
    this.bulkFavorites = false,
    this.bulkPlaylist = false,
    this.onRowsExcluded,
    this.onRowExcluded,
    this.onRowFetch,
    this.onRowDismissDuplicate,
    this.onPlaylistChanged,
    this.shrinkWrap = false,
    this.physics,
    this.emptyState,
    this.padding,
    this.clearFab = false,
    this.initialSelected,
  });

  @override
  State<RomListView> createState() => _RomListViewState();
}

class _RomListViewState extends State<RomListView> {
  final Set<String> _selected = {};
  // A mode can have multi-select (and with it the bulk bar and the Delete
  // shortcut) off, whatever the caller asked for.
  bool get _selectionEnabled => widget.enableSelection && playView.select;
  // Group labels the user folded away. Labels are unique per grouping, and the
  // set is view-only state, so it isn't persisted.
  final Set<String> _collapsed = {};
  String? _lastSelected;
  bool _deleting = false;
  int _deleteDone = 0;
  int _deleteTotal = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialSelected != null) {
      _selected.addAll(widget.initialSelected!);
    }
  }

  @override
  void didUpdateWidget(RomListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Rows can change in place (without a new widget key). Drop selection keys
    // whose row is gone so the internal set and the mirrored parent selection
    // don't hold stale paths.
    if (_selected.isEmpty) return;
    final present = _sortedKeys.toSet();
    final before = _selected.length;
    _selected.retainWhere(present.contains);
    if (_lastSelected != null && !present.contains(_lastSelected)) {
      _lastSelected = null;
    }
    if (_selected.length != before) {
      // Notifying the parent synchronously here would setState mid-build; defer.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _emitSelection();
      });
    }
  }

  String? _key(RomRow r) => (widget.keyOf ?? (x) => x.filePath)(r);

  List<RomRow> get _flatRows {
    final g = widget.groups;
    if (g != null) return [for (final grp in g) ...grp.rows];
    return widget.rows;
  }

  List<String> get _sortedKeys =>
      _flatRows.map(_key).whereType<String>().toList();

  // Esc / Delete are shortcuts on this node, so they only fire while focus is
  // inside the list. A mouse click on a tile never moves focus, so a
  // selection made with the mouse pulls focus in here.
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _toggle(String key, bool isShift) {
    if (!_focus.hasFocus) _focus.requestFocus();
    final result = resolveSelection(
      current: _selected,
      sortedPaths: _sortedKeys,
      tapped: key,
      lastSelected: _lastSelected,
      isShift: isShift,
    );
    setState(() {
      _selected
        ..clear()
        ..addAll(result.selected);
      _lastSelected = result.lastSelected;
    });
    _emitSelection();
  }

  void _clearSelection() {
    setState(() {
      _selected.clear();
      _lastSelected = null;
    });
    _emitSelection();
  }

  void _emitSelection() {
    widget.onSelectionChanged?.call(
      _flatRows.where((r) => _selected.contains(_key(r))).toList(),
    );
  }

  List<RomRow> get _selectedRows =>
      _flatRows.where((r) => _selected.contains(_key(r))).toList();

  String _memberKey(RomRow r) =>
      memberKeyFor(gameId: r.rom?.gameId, version: r.rom?.version ?? RomVersion.supported, filePath: r.filePath!);

  // Adds only: a selection that mixes favorites with the rest must not drop
  // the ones already in.
  Future<void> _bulkFavorites() async {
    final targets = _selectedRows;
    if (targets.isEmpty) return;
    var added = 0;
    for (final r in targets) {
      if (await widget.store.addMember(favoritesId, _memberKey(r))) added++;
    }
    if (!mounted) return;
    widget.onPlaylistChanged?.call();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(favoritesSnack(added, 0))));
  }

  Future<void> _bulkPlaylist() async {
    final keys = _selectedRows.map(_memberKey).toList();
    if (keys.isEmpty) return;
    await PlaylistPicker.showBulk(context, widget.store, keys);
    if (!mounted) return;
    widget.onPlaylistChanged?.call();
  }

  Future<void> _bulkExclude() async {
    final targets = _selectedRows;
    if (targets.isEmpty) return;
    await ScanSettings.addExcludedFiles([
      for (final r in targets) ...(r.groupPaths ?? [r.filePath!]),
    ]);
    if (!mounted) return;
    widget.onRowsExcluded!(targets);
  }

  Future<void> _runDelete() async {
    if (widget.onDeleteRow == null || !playView.delete) return;
    final targets = _selectedRows;
    final ok = await confirmRecycleFiles(context, [
      for (final r in targets)
        (name: r.rom?.fileName ?? r.title, size: r.sizeBytes),
    ]);
    if (!ok || !mounted) return;
    setState(() {
      _deleting = true;
      _deleteDone = 0;
      _deleteTotal = targets.length;
      _selected.clear();
      _lastSelected = null;
    });
    _emitSelection();
    final removed = <RomRow>[];
    for (final row in targets) {
      final gone = await widget.onDeleteRow!(row);
      if (!mounted) return;
      setState(() {
        _deleteDone++;
        if (gone) removed.add(row);
      });
    }
    if (!mounted) return;
    setState(() => _deleting = false);
    widget.onRowsRemoved?.call(removed);
  }

  // tile wiring helpers

  bool _isSelected(RomRow r) {
    final k = _key(r);
    return k != null && _selected.contains(k);
  }

  void Function({required bool isShift})? _selectToggle(RomRow r) {
    if (!_selectionEnabled) return null;
    final k = _key(r);
    if (k == null) return null;
    return ({required bool isShift}) => _toggle(k, isShift);
  }

  VoidCallback? _excludedCb(RomRow r) =>
      widget.onRowExcluded == null ? null : () => widget.onRowExcluded!(r);

  VoidCallback? _fetchCb(RomRow r) =>
      widget.onRowFetch == null ? null : () => widget.onRowFetch!(r);

  VoidCallback? _dismissDupCb(RomRow r) => widget.onRowDismissDuplicate == null
      ? null
      : () => widget.onRowDismissDuplicate!(r);

  // build

  @override
  Widget build(BuildContext context) {
    final showBar = _selectionEnabled && (_selected.isNotEmpty || _deleting);

    Widget list;
    if (_flatRows.isEmpty) {
      list = widget.emptyState ?? const SizedBox.shrink();
    } else if (widget.gridView) {
      list = _buildGrid();
    } else if (widget.groups != null) {
      list = _buildGrouped();
    } else {
      list = _buildFlat();
    }

    final single = _selected.length == 1 ? _selectedRows.firstOrNull : null;
    final barBody = BulkActionBar(
      selectedCount: _selected.length,
      deleting: _deleting,
      deleteDone: _deleteDone,
      deleteTotal: _deleteTotal,
      onFavorites: widget.bulkFavorites ? _bulkFavorites : null,
      onPlaylist: widget.bulkPlaylist ? _bulkPlaylist : null,
      onDelete: playView.delete ? _runDelete : null,
      onExclude: widget.onRowsExcluded == null || !playView.delete ? null : _bulkExclude,
      onClose: _clearSelection,
      onMore: single?.rom == null
          ? null
          : (pos) => _actionsFor(single!).showContextMenu(context, pos),
    );
    Widget bar(Widget body) => AnimatedSwitcher(
      duration: UiMotion.medium,
      child: showBar ? body : const SizedBox.shrink(),
    );
    // On a desktop window the selection bar floats over the list's foot, as
    // drawn, on a strip of the page ground so no row shows under it. Narrow
    // layouts keep it on top, clear of the fetch button.
    final column = _floatingBar
        ? Stack(
            children: [
              Positioned.fill(child: list),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: bar(
                  ColoredBox(
                    color: context.ui.background,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                          20, 0, widget.clearFab ? 88 : 20, 14),
                      child: barBody,
                    ),
                  ),
                ),
              ),
            ],
          )
        : Column(
            children: [
              bar(barBody),
              Expanded(child: list),
            ],
          );

    if (!_selectionEnabled) return column;
    final body = CallbackShortcuts(
      bindings: {
        // Esc clears the selection; Delete sends it to the Recycle Bin (which
        // still asks for confirmation). Both no-op when nothing is selected.
        const SingleActivator(LogicalKeyboardKey.escape): _clearSelection,
        const SingleActivator(LogicalKeyboardKey.delete): () {
          if (_selected.isNotEmpty) _runDelete();
        },
      },
      child: Focus(focusNode: _focus, child: column),
    );
    // On a phone Back clears the selection before it leaves a pushed page. A
    // list in a shell tab stays out of it: hidden tabs share the shell's route,
    // which has its own Back handling.
    if (ModalRoute.of(context)?.isFirst ?? true) return body;
    final held = !_floatingBar && _selected.isNotEmpty;
    return PopScope(
      canPop: !held,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && held) _clearSelection();
      },
      child: body,
    );
  }

  bool get _floatingBar => context.hasSideMenuLayout;

  /// Room under the list for the floating selection bar or the corner button,
  /// so neither covers the last row.
  EdgeInsetsGeometry? get _padding {
    final barShown = _floatingBar &&
        _selectionEnabled &&
        (_selected.isNotEmpty || _deleting);
    if (!barShown && !widget.clearFab) return widget.padding;
    return (widget.padding ?? EdgeInsets.zero).add(
      EdgeInsets.only(bottom: _floatingBar ? 76 : 88),
    );
  }

  Widget _buildFlat() {
    final rows = widget.rows;
    if (widget.display.isStorage) {
      return ListView.builder(
        shrinkWrap: widget.shrinkWrap,
        physics: widget.physics,
        padding: _padding,
        itemCount: rows.length,
        itemBuilder: (_, i) => _tile(rows[i], leading: _leading(i)),
      );
    }
    return _framed(
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (_, i) => _ruled(
          _tile(rows[i], leading: _leading(i)),
          last: i == rows.length - 1,
        ),
      ),
    );
  }

  /// Game rows sit in one bordered box, as drawn: [sliver] behind a hairline
  /// with rounded corners. On a phone they run edge to edge without it.
  Widget _framed(Widget sliver) {
    final ui = context.ui;
    if (!_floatingBar) {
      return CustomScrollView(
        shrinkWrap: widget.shrinkWrap,
        physics: widget.physics,
        slivers: [
          SliverPadding(padding: _padding ?? EdgeInsets.zero, sliver: sliver),
        ],
      );
    }
    return CustomScrollView(
      shrinkWrap: widget.shrinkWrap,
      physics: widget.physics,
      slivers: [
        SliverPadding(
          padding: _padding ?? EdgeInsets.zero,
          sliver: DecoratedSliver(
            decoration: BoxDecoration(
              color: ui.surface,
              borderRadius: ui.roundLg,
              border: Border.all(color: ui.hairline, width: ui.borderWidth),
            ),
            sliver: SliverPadding(
              padding: EdgeInsets.all(ui.borderWidth),
              sliver: sliver,
            ),
          ),
        ),
      ],
    );
  }

  /// A row with the light rule under it, except the box's last one (a phone
  /// has no box to close).
  Widget _ruled(Widget row, {required bool last}) {
    if (last && _floatingBar) return row;
    final ui = context.ui;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: ui.hairline)),
      ),
      child: row,
    );
  }

  Widget? _leading(int i) {
    final l = widget.leadings;
    if (l == null || i >= l.length) return null;
    return l[i];
  }

  Widget _buildGrouped() {
    final children = <Widget>[];
    final groups = widget.groups!;
    for (final grp in groups) {
      final collapsed = _collapsed.contains(grp.label);
      final lastGroup = grp == groups.last;
      children.add(
        _GroupHeader(
          group: grp,
          showLogo: widget.display == RowDisplay.roms,
          collapsed: collapsed,
          first: grp == groups.first,
          onTap: () => setState(
            () => collapsed
                ? _collapsed.remove(grp.label)
                : _collapsed.add(grp.label),
          ),
        ),
      );
      if (collapsed) continue;
      for (var i = 0; i < grp.rows.length; i++) {
        final r = grp.rows[i];
        children.add(
          _ruled(
            RomRowTile(
              row: r,
              display: widget.display,
              store: widget.store,
              isSelected: _isSelected(r),
              isSelectMode: _selected.isNotEmpty,
              onSelectToggle: _selectToggle(r),
              onDeleted: () => widget.onRowsRemoved?.call([r]),
              onExcluded: _excludedCb(r),
              onFetch: _fetchCb(r),
              onDismissDuplicate: _dismissDupCb(r),
              onPlaylistChanged: widget.onPlaylistChanged,
              groupColor: grp.color,
            ),
            last: lastGroup && i == grp.rows.length - 1,
          ),
        );
      }
    }
    return _framed(SliverList.list(children: children));
  }

  Widget _buildGrid() => GridView.builder(
    shrinkWrap: widget.shrinkWrap,
    physics: widget.physics,
    padding: _padding,
    // Default (hardEdge) clip: an interior tile still pops over its neighbours
    // (siblings aren't individually clipped), but the viewport's own edge
    // clips a popped top-row tile instead of painting over whatever sits
    // above the grid (e.g. the search & filters toolbar).
    gridDelegate: widget.gridDelegate!,
    itemCount: _flatRows.length,
    itemBuilder: (_, i) {
      final r = _flatRows[i];
      return RomGridItem(
        rom: r.rom!,
        store: widget.store,
        listingExtras: true,
        isSelected: _isSelected(r),
        isSelectMode: _selected.isNotEmpty,
        onSelectToggle: _selectToggle(r),
        onDeleted: () => widget.onRowsRemoved?.call([r]),
        onExcluded: _excludedCb(r),
        onFetch: _fetchCb(r),
        onPlaylistChanged: widget.onPlaylistChanged,
        onOpen: r.onTap,
        discCount: r.discCount,
        groupPaths: r.groupPaths,
      );
    },
  );

  /// The game menu for the bulk bar's "...", the way into it for a cover on a
  /// phone, where a long press selects.
  RomActions _actionsFor(RomRow r) => RomActions(
    rom: r.rom!,
    store: widget.store,
    onDeleted: () => widget.onRowsRemoved?.call([r]),
    onExcluded: _excludedCb(r),
    onFetch: _fetchCb(r),
    onDismissDuplicate: _dismissDupCb(r),
    onPlaylistChanged: widget.onPlaylistChanged,
    groupPaths: r.groupPaths,
    onDetail: r.groupPaths == null ? null : r.onTap,
  );

  Widget _tile(RomRow r, {Widget? leading}) => RomRowTile(
    row: r,
    leading: leading,
    display: widget.display,
    store: widget.store,
    isSelected: _isSelected(r),
    isSelectMode: _selected.isNotEmpty,
    onSelectToggle: _selectToggle(r),
    onDeleted: () => widget.onRowsRemoved?.call([r]),
    onExcluded: _excludedCb(r),
    onFetch: _fetchCb(r),
    onDismissDuplicate: _dismissDupCb(r),
    onPlaylistChanged: widget.onPlaylistChanged,
  );
}

/// Tappable section header for a grouped listing, as drawn: a 40px band with
/// the chevron, the accent stripe, the console logo, the name and "3 games,
/// 21.0 MB". Tapping folds the section away. A phone draws it 48px high with
/// the chevron at the end.
class _GroupHeader extends StatelessWidget {
  final RomGroup group;
  final bool showLogo;
  final bool collapsed;
  final VoidCallback onTap;

  /// Opens the box, so it follows the box's rounded corners.
  final bool first;

  const _GroupHeader({
    required this.group,
    required this.showLogo,
    required this.collapsed,
    required this.onTap,
    required this.first,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final consoleId = group.rows.firstOrNull?.rom?.consoleId;
    final logo = showLogo ? ConsoleImage.assetFor(consoleId) : null;
    final size = group.rows.fold(0, (sum, r) => sum + (r.sizeBytes ?? 0));
    final summary =
        group.summary ??
        FolderStrings.groupSummary(group.rows.length, shownSize(size));
    if (!context.hasSideMenuLayout) {
      return _phone(ui, logo == null ? null : consoleId, summary);
    }
    // No zoom: the band spans the list's card and would spill past it, so
    // hover and focus tint it, as on the rows.
    return Material(
      color: ui.background,
      borderRadius:
          first ? BorderRadius.vertical(top: ui.roundLg.topLeft) : null,
      child: InkWell(
        onTap: onTap,
        hoverColor: ui.surfaceAlt,
        focusColor: ui.surfaceAlt,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: ui.hairline)),
          ),
          child: Row(
            children: [
              Icon(
                collapsed ? Icons.chevron_right : Icons.expand_more,
                size: 18,
                color: ui.muted,
              ),
              const SizedBox(width: 6),
              if (group.color != null)
                Container(
                  width: 4,
                  height: 18,
                  color: group.color,
                  margin: const EdgeInsets.only(right: 10),
                ),
              if (logo != null)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  // Dark-ink logos vanish on a dark theme: the Library's plate.
                  child: ui.brightness == Brightness.dark
                      ? ConsoleLogoPlate(
                          consoleId: consoleId,
                          width: 64,
                          height: 30,
                        )
                      : ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxHeight: 18,
                            maxWidth: 60,
                          ),
                          child: Image.asset(
                            logo,
                            color: ConsoleImage.tintedLogos.contains(consoleId)
                                ? ui.text
                                : null,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                ),
              Flexible(
                child: Text(
                  group.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.body.copyWith(
                    fontSize: 15,
                    height: 20 / 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                summary,
                style: ui.body.copyWith(color: ui.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _phone(UiTokens ui, int? consoleId, String summary) => Semantics(
    expanded: !collapsed,
    child: Material(
      color: ui.surface,
      child: InkWell(
        onTap: onTap,
        focusColor: ui.surfaceAlt,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            border: Border(
              // The row above already rules the line between them.
              top: first ? BorderSide(color: ui.hairline) : BorderSide.none,
              bottom: BorderSide(color: ui.hairline),
            ),
          ),
          child: Row(
            children: [
              if (group.color != null)
                Container(
                  width: 4,
                  height: 18,
                  color: group.color,
                  margin: const EdgeInsets.only(right: 10),
                ),
              if (consoleId != null) ...[
                ConsoleLogoPlate(consoleId: consoleId, width: 48, height: 28),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => Row(
                  children: [
                    Flexible(
                      child: Text(
                        group.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: box.maxWidth * 0.55,
                      ),
                      child: Text(
                        summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                      ),
                    ),
                  ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                collapsed ? Icons.chevron_right : Icons.expand_more,
                size: 18,
                color: ui.muted,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
