import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/home_content.dart';
import '../../services/home_grid.dart';
import '../../services/home_layout.dart';
import '../../strings.dart';
import '../../theme/ui_tokens.dart';
import '../page_header.dart';
import '../phone_header.dart';
import '../ui/dashed_outline.dart';
import '../ui/ui_button.dart';
import '../ui/ui_focusable.dart';
import '../ui/ui_section_title.dart';
import '../ui/ui_sheet.dart';
import 'home_dialogs.dart';
import 'home_grid_dialog.dart';
import 'home_options.dart';
import 'home_page.dart';
import 'home_row_dialog.dart';
import 'home_section.dart';

/// Home while the user arranges it. In a wide window the sections stand on
/// the grid: one is dragged to another place, and pulled by an edge or a
/// corner to another size. A phone gets a list of them instead. Every change
/// goes to [onChanged] at once.
class HomeEditor extends StatefulWidget {
  final HomeLayout layout;
  final HomeContent content;
  final HomeActions actions;
  final ValueChanged<HomeLayout> onChanged;
  final VoidCallback onStartOver;
  final VoidCallback onExport;
  final VoidCallback onImport;
  final VoidCallback onDone;

  const HomeEditor({
    super.key,
    required this.layout,
    required this.content,
    required this.actions,
    required this.onChanged,
    required this.onStartOver,
    required this.onExport,
    required this.onImport,
    required this.onDone,
  });

  /// Finds the handle on an edge or a corner of the selected section in
  /// tests: [hx] -1 is its left side and 1 its right, [hy] -1 its top and 1
  /// its bottom.
  static Key handleKey(int hx, int hy) => ValueKey('home handle $hx $hy');

  @override
  State<HomeEditor> createState() => _HomeEditorState();
}

class _HomeEditorState extends State<HomeEditor> {
  // The open options card redraws with every change made in it.
  late final _layout = ValueNotifier(widget.layout);
  final _keys = <int, GlobalKey>{};
  final _header = GlobalKey();
  final _list = GlobalKey();
  final _grid = GlobalKey();

  // The header is section 0 here; real ones start at 1.
  int? _selected;

  // While a section is dragged to another place (_dragged) or pulled to
  // another size (_pull): the layout as it was when that began, and the one
  // it would leave now. The second is always made from the first, so what was
  // pushed out of the way comes back when the pointer moves on.
  int? _dragged;
  ({int id, int hx, int hy, Offset from})? _pull;
  HomeLayout? _start;
  HomeLayout? _preview;

  // Where in the section the pointer took hold of it, and where it is now.
  Offset _grab = Offset.zero;
  Offset _pointer = Offset.zero;
  HomeGridMetrics? _metrics;
  EdgeDraggingAutoScroller? _scroller;

  @override
  void didUpdateWidget(HomeEditor old) {
    super.didUpdateWidget(old);
    if (!identical(widget.layout, _layout.value)) {
      // Not while this builds: an open options card listens to it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _layout.value = widget.layout;
      });
    }
  }

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    _layout.dispose();
    super.dispose();
  }

  GlobalKey _keyOf(int id) => _keys[id] ??= GlobalKey();

  void _change(HomeLayout layout) {
    final before = _layout.value;
    // A section moved or resized on the grid: a phone shows them in the
    // grid's order from now on.
    if (context.hasSideMenuLayout &&
        layout.sections.any((s) => switch (before.rects[s.id]) {
              null => false,
              final was => was != s.rect,
            })) {
      layout = layout.byPlace();
    }
    if (identical(layout, before)) return;
    _layout.value = layout;
    widget.onChanged(layout);
  }

  /// Moves the selected section by these steps, or resizes it, from the
  /// keyboard.
  void _nudge(int dx, int dy, {required bool resize}) {
    final r = _layout.value.rects[_selected];
    if (r == null || !context.hasSideMenuLayout) return;
    _change(_layout.value.placing(
        _selected!,
        resize
            ? HomeRect(r.x, r.y, r.w + dx, r.h + dy)
            : r.at(r.x + dx, r.y + dy)));
  }

  void _remove(HomeSection s) {
    final before = _layout.value;
    if (_selected == s.id) setState(() => _selected = null);
    _change(before.removing(s.id));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(HomeEditStrings.removed(homeTitle(s, widget.content))),
        persist: false,
        action: SnackBarAction(
          label: HomeEditStrings.undo,
          onPressed: () => widget.onChanged(before),
        ),
      ));
  }

  Future<void> _add() async {
    final s = await chooseHomeSection(
        context, widget.content, widget.actions, _layout.value.nextId);
    if (s == null || !mounted) return;
    _change(_layout.value.adding(s));
    setState(() => _selected = s.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = _keyOf(s.id).currentContext;
      if (at != null) {
        Scrollable.ensureVisible(at,
            duration: UiMotion.slow, curve: UiMotion.curve, alignment: 0.9);
      }
    });
  }

  Future<void> _changeGames(HomeSection s) async {
    final HomeSection? next;
    if (s.kind == HomeKind.ownRow) {
      next = await editHomeRow(context, widget.content, widget.actions, s);
    } else if (s.kind == HomeKind.gameGrid) {
      next = await editHomeGrid(context, widget.content, s);
    } else if (s.kind == HomeKind.text) {
      next = await editHomeText(context, s);
    } else if (s.kind == HomeKind.picture) {
      // The copy it replaces goes when the edit is done.
      final image = await widget.actions.choosePicture?.call();
      next = image == null ? null : s.copyWith(image: image);
    } else if (s.surprise) {
      next = s.copyWith(
          rules: await chooseHomeSystems(
              context, widget.content, s.rules ?? const HomeRules()));
    } else {
      final game = await chooseHomeGame(context, widget.content);
      next = game == null ? null : s.copyWith(game: game);
    }
    // The section may have been moved while the window was open.
    final now = _layout.value.sections.where((o) => o.id == s.id).firstOrNull;
    if (next != null && now != null) {
      _change(_layout.value.replacing(next.copyWith(rect: now.rect)));
    }
  }

  Future<void> _options(int id) async {
    final box = (id == 0 ? _header : _keyOf(id)).currentContext
        ?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final overlay = Navigator.of(context, rootNavigator: true)
        .overlay!
        .context
        .findRenderObject();
    setState(() => _selected = id);
    await showHomePopover(
      context,
      box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
      (card) => ValueListenableBuilder(
        valueListenable: _layout,
        builder: (context, layout, _) {
          if (id == 0) {
            return HomeHeaderOptions(
                content: widget.content, layout: layout, onChanged: _change);
          }
          final s = layout.sections.where((s) => s.id == id).firstOrNull;
          if (s == null) return const SizedBox.shrink();
          return HomeSectionOptions(
            section: s,
            content: widget.content,
            layout: layout,
            onChanged: _change,
            onChangeGames: () => _changeGames(s),
            onRemove: () {
              Navigator.of(card).pop();
              _remove(s);
            },
          );
        },
      ),
    );
    if (mounted && id == 0) setState(() => _selected = null);
  }

  // -- Moving and resizing

  void _begin() {
    _scroller = EdgeDraggingAutoScroller(
      Scrollable.of(_list.currentContext!),
      velocityScalar: 30,
      onScrollViewScrolled: _aim,
    );
    _start = _preview = _layout.value;
  }

  void _startDrag(HomeSection s) {
    _begin();
    setState(() {
      _dragged = s.id;
      _selected = s.id;
    });
  }

  void _startPull(HomeSection s, int hx, int hy, Offset pointer) {
    final box = _grid.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    _begin();
    _pointer = pointer;
    setState(() => _pull =
        (id: s.id, hx: hx, hy: hy, from: box.globalToLocal(pointer) - _origin));
  }

  void _pointerAt(Offset pointer) {
    _pointer = pointer;
    _aim();
  }

  /// Works out what the layout would be with the pointer where it is. The
  /// page may have scrolled under it, so everything is measured on the grid.
  void _aim() {
    final start = _start, grid = _metrics;
    final box = _grid.currentContext?.findRenderObject() as RenderBox?;
    if (start == null || grid == null || box == null || !mounted) return;
    _scroller?.startAutoScrollIfNecessary(
        Rect.fromCenter(center: _pointer, width: 20, height: 120));
    final at = box.globalToLocal(_pointer) - _origin;
    final HomeLayout next;
    if (_pull case final pull?) {
      final s = start.sections.firstWhere((s) => s.id == pull.id);
      final by = at - pull.from;
      next = start.placing(
        s.id,
        pulledRect(
          s.rect,
          hx: pull.hx,
          hy: pull.hy,
          dx: (by.dx / grid.pitch).round(),
          dy: (by.dy / grid.row).round(),
          min: s.min,
        ),
      );
    } else if (start.rects[_dragged] case final rect?) {
      final corner = at - _grab;
      next = start.placing(
        _dragged!,
        rect.at((corner.dx / grid.pitch).round(),
            (corner.dy / grid.row).round()),
      );
    } else {
      return;
    }
    if (!mapEquals(next.rects, _preview?.rects)) {
      setState(() => _preview = next);
    }
  }

  void _end({bool keep = true}) {
    _scroller?.stopAutoScroll();
    final next = _preview;
    setState(() {
      _dragged = null;
      _pull = null;
      _start = null;
      _preview = null;
    });
    if (keep && next != null) _change(next);
  }

  // -- Building

  List<Widget> get _fileButtons => [
        UiButton(
          label: HomeEditStrings.import,
          tooltip: HomeEditStrings.importTip,
          variant: UiButtonVariant.secondary,
          onPressed: widget.onImport,
        ),
        UiButton(
          label: HomeEditStrings.export,
          tooltip: HomeEditStrings.exportTip,
          variant: UiButtonVariant.secondary,
          onPressed: widget.onExport,
        ),
      ];

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): widget.onDone,
          for (final (key, dx, dy) in const [
            (LogicalKeyboardKey.arrowLeft, -1, 0),
            (LogicalKeyboardKey.arrowRight, 1, 0),
            (LogicalKeyboardKey.arrowUp, 0, -1),
            (LogicalKeyboardKey.arrowDown, 0, 1),
          ]) ...{
            SingleActivator(key, alt: true): () =>
                _nudge(dx, dy, resize: false),
            SingleActivator(key, alt: true, shift: true): () =>
                _nudge(dx, dy, resize: true),
          },
        },
        child: Focus(
          autofocus: true,
          skipTraversal: true,
          child: context.hasSideMenuLayout ? _page(context) : _phone(context),
        ),
      );

  Widget _page(BuildContext context) {
    final ui = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: ui.surface,
          child: PageHeader(
            title: HomeEditStrings.editing,
            subtitle: HomeEditStrings.hint,
            actions: [
              ..._fileButtons,
              UiButton(
                label: HomeEditStrings.startOver,
                variant: UiButtonVariant.secondary,
                onPressed: widget.onStartOver,
              ),
              UiButton(
                label: HomeEditStrings.addSection,
                icon: Icons.add,
                variant: UiButtonVariant.secondary,
                onPressed: _add,
              ),
              UiButton(label: HomeEditStrings.done, onPressed: widget.onDone),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(
                29 - _around, 12, 29 - _around, 24),
            child: Column(
              key: _list,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  // Its outline in line with the sections' own.
                  padding: const EdgeInsets.symmetric(
                      horizontal: _around - _Frame.outset),
                  child: KeyedSubtree(
                    key: _header,
                    child: _HeaderFrame(
                      selected: _selected == 0,
                      onOptions: () => _options(0),
                      child: _headerPreview(context),
                    ),
                  ),
                ),
                _gridOf(_preview ?? widget.layout),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _headerPreview(BuildContext context) {
    final ui = context.ui;
    final header = widget.layout.header;
    if (header.style == HomeHeaderStyle.picture) {
      return ClipRRect(
        borderRadius: ui.roundLg,
        child: HomeBanner(header: header, content: widget.content),
      );
    }
    return Text(
      header.style == HomeHeaderStyle.none
          ? HomeEditStrings.headerNone
          : header.title ?? HomeStrings.title,
      style: header.style == HomeHeaderStyle.none
          ? ui.body.copyWith(color: ui.muted)
          : ui.display,
    );
  }

  // The grid's own box reaches this far around the grid, so that the outlines
  // and the handles, which stand outside the sections, take the pointer too.
  static const double _around = 24;
  static const _origin = Offset(_around, _around);

  Widget _gridOf(HomeLayout layout) => LayoutBuilder(
        builder: (context, c) {
          final ui = context.ui;
          final grid =
              _metrics = HomeGridMetrics(context, c.maxWidth - _around * 2);
          Rect rectOf(HomeSection s) => grid.rectOf(s.rect).shift(_origin);
          // The handles are on the selected section, not while it is moved.
          final chosen = layout.sections
              .where((s) =>
                  s.id == (_pull?.id ?? (_dragged == null ? _selected : null)))
              .firstOrNull;
          final outline = chosen == null
              ? Rect.zero
              : rectOf(chosen).inflate(_Frame.outset - 1.5);
          return SizedBox(
            // Room under the last section to move one to.
            height: grid.heightOf(bottomOf(layout.rects.values) + 12) +
                _around * 2,
            child: Stack(
              key: _grid,
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: _around - 8,
                  top: _around - 8,
                  right: _around - 8,
                  bottom: 0,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selected = null),
                    child: CustomPaint(
                      painter: _GridDots(grid.pitch, grid.row, ui.border),
                    ),
                  ),
                ),
                for (final s in layout.sections)
                  Positioned.fromRect(
                    key: ValueKey(s.id),
                    rect: rectOf(s),
                    child: _draggable(context, s, layout, rectOf(s).size),
                  ),
                if (chosen != null)
                  for (final hx in const [-1, 0, 1])
                    for (final hy in const [-1, 0, 1])
                      if (hx != 0 || hy != 0)
                        Positioned(
                          key: HomeEditor.handleKey(hx, hy),
                          left: outline.center.dx +
                              hx * outline.width / 2 -
                              _Handle.reach / 2,
                          top: outline.center.dy +
                              hy * outline.height / 2 -
                              _Handle.reach / 2,
                          width: _Handle.reach,
                          height: _Handle.reach,
                          child: _Handle(
                            hx: hx,
                            hy: hy,
                            onDown: (at) => _startPull(chosen, hx, hy, at),
                            onMove: _pointerAt,
                            onUp: _end,
                            onCancel: () => _end(keep: false),
                          ),
                        ),
                if (_pull != null && chosen != null)
                  Positioned(
                    right: c.maxWidth - outline.right,
                    top: outline.bottom + 12,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                            color: kScrim, borderRadius: ui.roundMd),
                        child: Text(
                          HomeEditStrings.size(chosen.rect.w, chosen.rect.h),
                          style: ui.body.copyWith(
                              fontWeight: FontWeight.w600, color: kOnScrim),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      );

  Widget _draggable(
      BuildContext context, HomeSection s, HomeLayout layout, Size size) {
    final ui = context.ui;
    final body = widget.content.isEmpty(s, layout)
        ? HomeNote(switch (s.kind) {
            // Nothing was started from the app yet.
            HomeKind.mostPlayed || HomeKind.sessions =>
              HomeEditStrings.startFirst,
            HomeKind.jumpBackIn
                when !widget.content.dashboard.hasContent =>
              HomeEditStrings.startFirst,
            HomeKind.recentlyAdded => HomeEditStrings.scanFirst,
            _ => HomeEditStrings.about(
                switch (s.kind) {
                  HomeKind.ownRow => HomeEditStrings.noMatch,
                  HomeKind.gameGrid => HomeEditStrings.gridEmpty,
                  _ => s.single
                      ? homeSingleAbout(s.kind)
                      : homeKindAbout(s.kind),
                },
                HomeEditStrings.emptyNow),
          })
        : HomeSectionBody(
            section: s,
            content: widget.content,
            layout: layout,
            actions: widget.actions,
            editing: true,
          );
    final title = homeTitle(s, widget.content);
    final frame = _Frame(
      title: title,
      shown: homeShowsTitle(s),
      selected: _selected == s.id,
      onSelect: () => setState(() => _selected = s.id),
      onOptions: () => _options(s.id),
      child: body,
    );
    final place = Container(
      decoration: BoxDecoration(
        color:
            Color.alphaBlend(ui.primary.withValues(alpha: 0.12), ui.background),
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.primary, width: 3),
      ),
    );
    final floating = Transform.rotate(
      angle: -0.02,
      child: Material(
        color: ui.background,
        elevation: 16,
        borderRadius: ui.roundMd,
        child: SizedBox.fromSize(
          size: size,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: HomeGridSection(title: UiSectionTitle(title), body: body),
          ),
        ),
      ),
    );
    // A finger scrolls the page, so there it takes a long press.
    return Listener(
      onPointerDown: (e) => _grab = e.localPosition,
      child: isTouchPlatform(context)
          ? LongPressDraggable<int>(
              key: _keyOf(s.id),
              data: s.id,
              feedback: floating,
              childWhenDragging: place,
              onDragStarted: () => _startDrag(s),
              onDragUpdate: (d) => _pointerAt(d.globalPosition),
              onDragEnd: (_) => _end(),
              child: frame,
            )
          : Draggable<int>(
              key: _keyOf(s.id),
              data: s.id,
              feedback: floating,
              childWhenDragging: place,
              onDragStarted: () => _startDrag(s),
              onDragUpdate: (d) => _pointerAt(d.globalPosition),
              onDragEnd: (_) => _end(),
              child: frame,
            ),
    );
  }

  // -- Phone

  Widget _phone(BuildContext context) {
    final ui = context.ui;
    final layout = widget.layout;
    final header = layout.header;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: ui.surface,
          child: PhoneHeader(
            title: HomeEditStrings.editing,
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: UiButton(
                    label: HomeEditStrings.done,
                    height: 36,
                    onPressed: widget.onDone),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) => _change(layout.moved(from, to)),
            proxyDecorator: (child, _, _) =>
                Material(color: Colors.transparent, child: child),
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(HomeEditStrings.phoneHint,
                    style: ui.body.copyWith(color: ui.muted)),
                const SizedBox(height: 10),
                _PhoneCard(
                  title: HomeEditStrings.header,
                  detail: header.style == HomeHeaderStyle.none
                      ? HomeEditStrings.headerNone
                      : header.title ?? HomeStrings.title,
                  onOptions: () => showUiSheet<void>(
                    context,
                    (_) => UiSheet(
                      title: HomeEditStrings.header,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                        child: ValueListenableBuilder(
                          valueListenable: _layout,
                          builder: (context, layout, _) => HomeHeaderOptions(
                              content: widget.content,
                              layout: layout,
                              onChanged: _change),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                UiFocusable(
                  onPressed: _add,
                  borderRadius: ui.roundMd,
                  flourish: FocusFlourish.none,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _add,
                    child: CustomPaint(
                      painter:
                          DashedOutline(ui.border, ui.roundMd, width: 2),
                      child: SizedBox(
                        height: 60,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add, size: 18, color: ui.primary),
                            const SizedBox(width: 10),
                            Text(HomeEditStrings.addSection,
                                style: ui.body.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: ui.primary)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                UiButton(
                  label: HomeEditStrings.startOver,
                  variant: UiButtonVariant.secondary,
                  onPressed: widget.onStartOver,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final (i, button) in _fileButtons.indexed) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: button),
                    ],
                  ],
                ),
              ],
            ),
            children: [
              for (final (i, s) in layout.sections.indexed)
                _PhoneCard(
                  key: ValueKey(s.id),
                  index: i,
                  title: homeTitle(s, widget.content),
                  detail: homeDesignName(s.design),
                  onOptions: () => showHomeSectionSheet(
                    context,
                    section: s,
                    content: widget.content,
                    layout: layout,
                    onChanged: _change,
                    onChangeGames: () => _changeGames(s),
                    onRemove: () => _remove(s),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Faint dots where the grid's columns and rows meet.
class _GridDots extends CustomPainter {
  final double pitch, row;
  final Color color;
  const _GridDots(this.pitch, this.row, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    // The canvas starts 8 left of and above the grid: a dot at each column's
    // left edge, in the middle of the gap between two rows.
    for (var y = 0.0; y <= size.height; y += row) {
      for (var x = 8.0; x <= size.width; x += pitch) {
        canvas.drawCircle(Offset(x, y), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GridDots old) =>
      old.pitch != pitch || old.row != row || old.color != color;
}

/// One of the eight squares a section is resized by. What takes the pointer
/// is larger than the square, and wins it from the page's scrolling, so a
/// finger can pull it too.
class _Handle extends StatelessWidget {
  final int hx, hy;
  final ValueChanged<Offset> onDown;
  final ValueChanged<Offset> onMove;
  final VoidCallback onUp;
  final VoidCallback onCancel;

  const _Handle({
    required this.hx,
    required this.hy,
    required this.onDown,
    required this.onMove,
    required this.onUp,
    required this.onCancel,
  });

  /// The side of the square that takes the pointer.
  static const double reach = 32;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return MouseRegion(
      cursor: hy == 0
          ? SystemMouseCursors.resizeLeftRight
          : hx == 0
              ? SystemMouseCursors.resizeUpDown
              : hx == hy
                  ? SystemMouseCursors.resizeUpLeftDownRight
                  : SystemMouseCursors.resizeUpRightDownLeft,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          EagerGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  EagerGestureRecognizer.new, (_) {}),
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => onDown(e.position),
          onPointerMove: (e) => onMove(e.position),
          onPointerUp: (_) => onUp(),
          onPointerCancel: (_) => onCancel(),
          child: Semantics(
            label: HomeEditStrings.resizeTooltip,
            child: Center(
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: ui.surface,
                  borderRadius: ui.roundSm,
                  border: Border.all(color: ui.primary, width: 3),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line on top of a section being arranged: the grip, the title and the
/// dots.
class _TitleRow extends StatelessWidget {
  final String title;

  /// Whether Home draws the title. One it leaves out is faint here.
  final bool shown;
  final bool grip;
  final VoidCallback onOptions;
  const _TitleRow(
      {required this.title,
      this.shown = true,
      required this.grip,
      required this.onOptions});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return SizedBox(
      // As tall as the title on Home, so the content stands where it will.
      height: 24,
      child: Row(
        children: [
          if (grip) ...[
            Tooltip(
              message: HomeEditStrings.dragTooltip,
              child: Icon(Icons.drag_indicator, size: 18, color: ui.text),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Opacity(
                opacity: shown ? 1 : 0.45, child: UiSectionTitle(title)),
          ),
          const SizedBox(width: 6),
          _Dots(onPressed: onOptions),
        ],
      ),
    );
  }
}

/// The header being arranged: a dashed outline (a solid one while its options
/// are open) around its title line and a look at it.
class _HeaderFrame extends StatelessWidget {
  final bool selected;
  final VoidCallback onOptions;
  final Widget child;

  const _HeaderFrame({
    required this.selected,
    required this.onOptions,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOptions,
        child: CustomPaint(
          painter:
              selected ? null : DashedOutline(ui.border, ui.roundMd, width: 2),
          child: Container(
            foregroundDecoration: selected
                ? BoxDecoration(
                    borderRadius: ui.roundMd,
                    border: Border.all(color: ui.primary, width: 3),
                  )
                : null,
            padding: const EdgeInsets.all(7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TitleRow(
                    title: HomeEditStrings.header,
                    grip: false,
                    onOptions: onOptions),
                const SizedBox(height: 10),
                ExcludeFocus(
                  child: ExcludeSemantics(child: IgnorePointer(child: child)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A section being arranged on the grid. It keeps the size and place it has on
/// Home: the outline (dashed, solid while it is selected) stands around it in
/// the gap. Its content is only looked at.
class _Frame extends StatelessWidget {
  final String title;
  final bool shown;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOptions;
  final Widget child;

  const _Frame({
    required this.title,
    required this.shown,
    required this.selected,
    required this.onSelect,
    required this.onOptions,
    required this.child,
  });

  /// How far outside the section its outline reaches.
  static const double outset = 7;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    // Reaching it with the keyboard selects it, so Alt and the arrows move
    // and resize it.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused) onSelect();
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onSelect,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              // Over the grid's dots, so that they show only in free places.
              Positioned(
                left: -outset,
                top: -outset,
                right: -outset,
                bottom: -outset,
                child: CustomPaint(
                  foregroundPainter: selected
                      ? null
                      : DashedOutline(ui.border, ui.roundSm, width: 2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: ui.background,
                      borderRadius: ui.roundSm,
                    ),
                    position: DecorationPosition.background,
                    child: selected
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: ui.roundSm,
                              border: Border.all(color: ui.primary, width: 3),
                            ),
                          )
                        : null,
                  ),
                ),
              ),
              HomeGridSection(
                title: _TitleRow(
                    title: title,
                    shown: shown,
                    grip: true,
                    onOptions: onOptions),
                body: ExcludeFocus(
                  child: ExcludeSemantics(child: IgnorePointer(child: child)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  final VoidCallback onPressed;
  const _Dots({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final wide = context.hasSideMenuLayout;
    return Tooltip(
      message: HomeEditStrings.options,
      child: UiFocusable(
        onPressed: onPressed,
        borderRadius: ui.roundMd,
        flourish: FocusFlourish.none,
        focusScale: 1.15,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: SizedBox(
            width: wide ? 28 : 44,
            height: wide ? 24 : 44,
            child: Icon(Icons.more_horiz, size: 20, color: ui.text),
          ),
        ),
      ),
    );
  }
}

/// A section in the phone's list. The header has no [index]: it stays first.
class _PhoneCard extends StatelessWidget {
  final int? index;
  final String title;
  final String detail;
  final VoidCallback onOptions;

  const _PhoneCard({
    super.key,
    this.index,
    required this.title,
    required this.detail,
    required this.onOptions,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final grip = SizedBox(
      width: 44,
      height: 62,
      child: index == null
          ? null
          : Icon(Icons.drag_indicator, size: 20, color: ui.muted),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: ui.surface,
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.border),
      ),
      child: Row(
        children: [
          index == null
              ? grip
              : ReorderableDragStartListener(index: index!, child: grip),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                  Text(detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body
                          .copyWith(fontSize: 13, color: ui.muted)),
                ],
              ),
            ),
          ),
          _Dots(onPressed: onOptions),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
