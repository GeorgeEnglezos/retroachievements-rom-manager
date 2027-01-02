import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../services/game_art.dart';
import '../../services/home_content.dart';
import '../../services/home_layout.dart';
import '../../services/play_view.dart' show listingTitle;
import '../../services/scraper/scraped_store.dart';
import '../../strings.dart';
import '../../theme/ui_tokens.dart';
import '../phone_header.dart';
import '../positioned_menu.dart';
import '../ui/ui_button.dart';
import '../ui/ui_dialog.dart';
import '../ui/ui_focusable.dart';
import 'home_controls.dart';
import 'home_dialogs.dart';
import 'home_section.dart';

/// Lets the user fill the grid of games [section]: its name, its rows and
/// columns, and the game in each cell. A window on the desktop, a page on a
/// phone. [adding] words the button for a grid that is not on Home yet. Null
/// on cancel.
Future<HomeSection?> editHomeGrid(
  BuildContext context,
  HomeContent content,
  HomeSection section, {
  bool adding = false,
}) {
  final editor = _GridEditor(content: content, section: section, adding: adding);
  return context.hasSideMenuLayout
      ? showDialog<HomeSection>(context: context, builder: (_) => editor)
      : Navigator.of(context).push(MaterialPageRoute<HomeSection>(
          fullscreenDialog: true, builder: (_) => editor));
}

class _GridEditor extends StatefulWidget {
  final HomeContent content;
  final HomeSection section;
  final bool adding;

  const _GridEditor({
    required this.content,
    required this.section,
    required this.adding,
  });

  @override
  State<_GridEditor> createState() => _GridEditorState();
}

class _GridEditorState extends State<_GridEditor> {
  late HomeGameGrid _grid = widget.section.grid ?? const HomeGameGrid();
  late GamePicture? _picture = widget.section.picture;
  late final _name = TextEditingController(text: widget.section.title ?? '');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _set(HomeGameGrid grid) => setState(() => _grid = grid);

  void _save() {
    final name = _name.text.trim();
    Navigator.of(context).pop(widget.section.copyWith(
      grid: _grid,
      picture: () => _picture,
      title: () => name.isEmpty ? null : name,
    ));
  }

  /// Ticked games fill the free cells, the first in cell [i].
  Future<void> _fill(int i) async {
    final games =
        await chooseHomeGames(context, widget.content, free: _grid.free);
    if (games != null && mounted) _set(_grid.filling(games, from: i));
  }

  Future<void> _menu(BuildContext cell, int i) async {
    final slot = _grid.cells[i]!;
    final rom = widget.content.gameOf(slot.game);
    final box = cell.findRenderObject() as RenderBox;
    PopupMenuItem<Object> item(Object value, String label,
            {bool enabled = true, bool ticked = false}) =>
        PopupMenuItem(
          value: value,
          enabled: enabled,
          child: UiFocusZoom(
            child: Row(
              children: [
                Expanded(child: Text(label)),
                if (ticked) const Icon(Icons.check, size: 16),
              ],
            ),
          ),
        );
    final FoundPictures pictures = (
      found: {
        if (rom != null) ...availablePictures([rom], ScrapedStore.instance.get)
      },
      none: HomeEditStrings.noneForGame,
    );
    final choice = await showPositionedMenu<Object>(
      context,
      box.localToGlobal(box.size.centerLeft(Offset.zero)),
      [
        item('change', HomeEditStrings.cellChange),
        item('remove', HomeEditStrings.cellRemove),
        item('left', HomeEditStrings.cellLeft, enabled: i > 0),
        item('right', HomeEditStrings.cellRight, enabled: i < _grid.size - 1),
        if (rom != null) ...[
          const PopupMenuDivider(),
          // A record, so that "Same as the grid" is a choice too.
          item((picture: null), HomeEditStrings.pictureSame,
              ticked: !pictures.found.contains(slot.picture)),
          for (final type in GamePicture.values)
            item((picture: type), homePictureChoice(type, pictures),
                enabled: pictures.found.contains(type),
                ticked: slot.picture == type &&
                    pictures.found.contains(type)),
        ],
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'change':
        final game = await chooseHomeGame(context, widget.content);
        if (game != null && mounted) _set(_grid.setting(i, HomeSlot(game)));
      case 'remove':
        _set(_grid.setting(i, null));
      case 'left':
        _set(_grid.swapped(i, i - 1));
      case 'right':
        _set(_grid.swapped(i, i + 1));
      case (picture: final GamePicture? type):
        _set(_grid.setting(i, HomeSlot(slot.game, picture: type)));
    }
  }

  Widget _cells(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          const gap = 10.0;
          final columns = _grid.columns;
          final width = (c.maxWidth - gap * (columns - 1)) / columns;
          final height = math.min(width * 1.37, 150.0);
          final cells = _grid.cells;
          return Column(
            children: [
              for (var row = 0; row < _grid.rows; row++) ...[
                if (row > 0) const SizedBox(height: gap),
                Row(
                  children: [
                    for (var i = row * columns; i < (row + 1) * columns; i++) ...[
                      if (i > row * columns) const SizedBox(width: gap),
                      SizedBox(
                        width: width,
                        height: height,
                        child: _cell(context, i, cells[i], Size(width, height)),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          );
        },
      );

  Widget _cell(BuildContext context, int i, HomeSlot? slot, Size size) {
    final ui = context.ui;
    final rom = widget.content.gameOf(slot?.game);
    Widget tappable(String label, VoidCallback run, Widget child) => Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: UiFocusable(
            onPressed: run,
            borderRadius: ui.roundMd,
            flourish: FocusFlourish.none,
            showShadow: false,
            child: GestureDetector(
                behavior: HitTestBehavior.opaque, onTap: run, child: child),
          ),
        );
    final Widget child;
    if (slot == null) {
      child = tappable(
        HomeEditStrings.cellEmpty(i + 1),
        () => _fill(i),
        CustomPaint(
          painter: _Dashed(ui.border, ui.roundMd.topLeft.x),
          child: Center(child: Icon(Icons.add, size: 22, color: ui.muted)),
        ),
      );
    } else {
      final picture = rom == null
          ? _Gone(slot.game.title)
          : HomeCover(
              rom: rom,
              named: true,
              whole: true,
              picture: slot.picture ?? _picture,
            );
      final filled = Builder(
        builder: (cell) => tappable(
          HomeEditStrings.cellGame(
              i + 1,
              rom == null
                  ? slot.game.title
                  : listingTitle(rom.gameTitle, rom.fileName)),
          () => _menu(cell, i),
          picture,
        ),
      );
      final feedback = Opacity(
          opacity: 0.8, child: SizedBox.fromSize(size: size, child: picture));
      child = isTouchPlatform(context)
          ? LongPressDraggable<int>(data: i, feedback: feedback, child: filled)
          : Draggable<int>(data: i, feedback: feedback, child: filled);
    }
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => d.data != i,
      onAcceptWithDetails: (d) => _set(_grid.swapped(d.data, i)),
      builder: (context, over, _) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: ui.roundMd,
          border: over.isEmpty ? null : Border.all(color: ui.primary, width: 3),
        ),
        child: child,
      ),
    );
  }

  List<Widget> _form(BuildContext context) {
    final ui = context.ui;
    final hidden = _grid.hidden;
    return [
      Text(HomeEditStrings.rowName,
          style: ui.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      TextField(
        controller: _name,
        decoration: const InputDecoration(hintText: HomeEditStrings.gameGrid),
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 16,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          ...homeGridSteppers(_grid, _set),
          SizedBox(
            width: 220,
            child: HomePictureField(
              value: _picture,
              pictures: homeLibraryPictures(widget.content),
              onChanged: (type) => setState(() => _picture = type),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      Text(
        isTouchPlatform(context)
            ? HomeEditStrings.gridTouchHint
            : HomeEditStrings.gridHint,
        style: ui.body.copyWith(fontSize: 13, color: ui.muted),
      ),
      if (hidden > 0) ...[
        const SizedBox(height: 6),
        Text(HomeEditStrings.dontFit(hidden),
            style: ui.body.copyWith(fontWeight: FontWeight.w600)),
      ],
      const SizedBox(height: 12),
      _cells(context),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (!context.hasSideMenuLayout) {
      return Scaffold(
        backgroundColor: ui.background,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: ui.surface,
              child: PhoneHeader(
                title: HomeEditStrings.gridShort,
                onBack: () => Navigator.of(context).pop(),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: UiButton(
                      label: widget.adding
                          ? HomeEditStrings.add
                          : HomeEditStrings.save,
                      height: 36,
                      onPressed: _save,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: _form(context),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return UiDialog(
      title: HomeEditStrings.gameGrid,
      width: 860,
      actions: [
        UiButton(
          label: HomeEditStrings.cancel,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.of(context).pop(),
        ),
        UiButton(
          label:
              widget.adding ? HomeEditStrings.addToHome : HomeEditStrings.save,
          onPressed: _save,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: _form(context),
      ),
    );
  }
}

/// A game whose file is not in the library: its name and that it is gone.
class _Gone extends StatelessWidget {
  final String title;
  const _Gone(this.title);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      padding: const EdgeInsets.all(6),
      alignment: Alignment.center,
      decoration:
          BoxDecoration(color: ui.surfaceAlt, borderRadius: ui.roundMd),
      child: Text(
        '$title\n${HomeEditStrings.notInLibrary}',
        textAlign: TextAlign.center,
        overflow: TextOverflow.fade,
        style: ui.body.copyWith(fontSize: 12, color: ui.muted),
      ),
    );
  }
}

/// A dashed outline with round corners.
class _Dashed extends CustomPainter {
  final Color color;
  final double radius;
  const _Dashed(this.color, this.radius);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final outline = Path()
      ..addRRect(RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1), Radius.circular(radius)));
    for (final metric in outline.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 10) {
        canvas.drawPath(metric.extractPath(at, at + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => old.color != color || old.radius != radius;
}
